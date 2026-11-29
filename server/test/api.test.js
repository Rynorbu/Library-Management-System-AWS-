/**
 * API tests: run the real Express app against a real PostgreSQL database.
 *
 *   DATABASE_URL=postgres://library:library@localhost:5433/library npm test
 *
 * In CI (GitHub Actions) PostgreSQL runs as a service container and the deploy job
 * only runs when these tests pass.
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';

process.env.NODE_ENV = 'test';
process.env.AUTH_RATE_LIMIT ||= '10000';
process.env.INTERNAL_API_TOKEN ||= 'test-internal-token';

const { initDb, closeDb, query } = await import('../src/db/index.js');
const { migrate } = await import('../src/db/migrate.js');
const { seedIfEmpty, DEMO_PASSWORD } = await import('../src/db/seed.js');
const { initCache } = await import('../src/services/cache.js');
const { createApp } = await import('../src/app.js');
const { retryPending } = await import('../src/services/notificationService.js');

const run = Date.now();
let server;
let base;
let librarian;

async function api(path, { token, method = 'GET', body, headers = {} } = {}) {
  const res = await fetch(base + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}), ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null };
}

let userCount = 0;
async function newStudent(name = 'Test Student') {
  userCount += 1;
  const r = await api('/api/auth/register', {
    method: 'POST',
    body: { name, email: `t${run}-${userCount}@test.local`, password: 'Password@123' },
  });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return { token: r.body.token, user: r.body.user };
}

async function newBook(copies = 1) {
  const r = await api('/api/books', {
    method: 'POST',
    token: librarian,
    body: { title: `Test Book ${run}-${Math.random().toString(36).slice(2, 8)}`, author: 'Test Author', category: 'Test', total_copies: copies },
  });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body.book;
}

before(async () => {
  await initDb();
  await migrate();
  await seedIfEmpty();
  await initCache();
  server = createApp().listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  base = `http://127.0.0.1:${server.address().port}`;
  const login = await api('/api/auth/login', { method: 'POST', body: { email: 'librarian@cst.edu.bt', password: DEMO_PASSWORD } });
  assert.equal(login.status, 200, JSON.stringify(login.body));
  librarian = login.body.token;
});

after(async () => {
  await new Promise((resolve) => server.close(resolve));
  await closeDb();
});

test('health check reports the database as up', async () => {
  const r = await api('/api/health');
  assert.equal(r.status, 200);
  assert.equal(r.body.status, 'ok');
  assert.equal(r.body.db, 'up');
});

test('register, log in, and reject a wrong password', async () => {
  const email = `login-${run}@test.local`;
  const reg = await api('/api/auth/register', { method: 'POST', body: { name: 'Login Test', email, password: 'Password@123' } });
  assert.equal(reg.status, 201);
  assert.equal(reg.body.user.role, 'student');
  assert.ok(reg.body.token);

  const ok = await api('/api/auth/login', { method: 'POST', body: { email, password: 'Password@123' } });
  assert.equal(ok.status, 200);

  const bad = await api('/api/auth/login', { method: 'POST', body: { email, password: 'wrong-password' } });
  assert.equal(bad.status, 401);
});

test('sign-up cannot create a librarian account', async () => {
  const r = await api('/api/auth/register', {
    method: 'POST',
    body: { name: 'Sneaky', email: `sneaky-${run}@test.local`, password: 'Password@123', role: 'librarian' },
  });
  assert.equal(r.status, 400);
});

test('protected routes need the right role', async () => {
  const anonymous = await api('/api/reservations', { method: 'POST', body: { bookId: 1 } });
  assert.equal(anonymous.status, 401);

  const { token } = await newStudent();
  const studentAddsBook = await api('/api/books', { method: 'POST', token, body: { title: 'Nope', author: 'Nope', total_copies: 1 } });
  assert.equal(studentAddsBook.status, 403);
});

test('internal API rejects requests without the token', async () => {
  const none = await api('/api/internal/jobs/daily', { method: 'POST' });
  assert.equal(none.status, 401);

  const ok = await api('/api/internal/jobs/daily', { method: 'POST', headers: { 'X-Internal-Token': process.env.INTERNAL_API_TOKEN } });
  assert.equal(ok.status, 200);
});

test('reserve -> waitlist -> check out -> renew blocked -> return promotes the next student', async () => {
  const book = await newBook(1);
  const tashi = await newStudent('Tashi');
  const karma = await newStudent('Karma');

  // Tashi gets the only copy
  const r1 = await api('/api/reservations', { method: 'POST', token: tashi.token, body: { bookId: book.id } });
  assert.equal(r1.status, 201);
  assert.equal(r1.body.outcome, 'reserved');

  // Karma is first on the waitlist
  const r2 = await api('/api/reservations', { method: 'POST', token: karma.token, body: { bookId: book.id } });
  assert.equal(r2.status, 201);
  assert.equal(r2.body.outcome, 'waitlisted');
  assert.equal(r2.body.position, 1);

  // An email was queued for Tashi in the same transaction (outbox)
  const { rows: mails } = await query('SELECT type FROM notifications WHERE user_id=$1', [tashi.user.id]);
  assert.ok(mails.length >= 1, 'a notification row exists for the reservation');

  // Librarian checks the held copy out to Tashi
  const out = await api('/api/loans/checkout', { method: 'POST', token: librarian, body: { reservationId: r1.body.reservation.id } });
  assert.equal(out.status, 201, JSON.stringify(out.body));
  const loanId = out.body.loan.id;

  // Tashi cannot renew while Karma is waiting
  const renew = await api(`/api/loans/${loanId}/renew`, { method: 'POST', token: tashi.token });
  assert.ok(renew.status >= 400 && renew.status < 500, `renew should be refused, got ${renew.status}`);

  // Return: Karma is promoted automatically
  const back = await api(`/api/loans/${loanId}/return`, { method: 'POST', token: librarian });
  assert.equal(back.status, 200, JSON.stringify(back.body));
  assert.equal(back.body.promoted.length, 1);

  const mine = await api('/api/reservations/me', { token: karma.token });
  const held = mine.body.reservations.find((r) => r.book_id === book.id);
  assert.equal(held.status, 'reserved');
});

test('cancelling a hold puts the copy back on the shelf', async () => {
  const book = await newBook(1);
  const s = await newStudent();
  const r = await api('/api/reservations', { method: 'POST', token: s.token, body: { bookId: book.id } });
  assert.equal(r.body.outcome, 'reserved');

  const cancel = await api(`/api/reservations/${r.body.reservation.id}`, { method: 'DELETE', token: s.token });
  assert.equal(cancel.status, 200);

  const after = await api(`/api/books/${book.id}`);
  assert.equal(after.body.book.available_copies, 1);
});

test('20 students reserve the last copy at the same moment: exactly one gets it', async () => {
  const book = await newBook(1);
  const students = await Promise.all(Array.from({ length: 20 }, () => newStudent('Race')));

  const results = await Promise.all(
    students.map((s) => api('/api/reservations', { method: 'POST', token: s.token, body: { bookId: book.id } })),
  );

  assert.ok(results.every((r) => r.status === 201), 'no request failed');
  const reserved = results.filter((r) => r.body.outcome === 'reserved');
  const positions = results.filter((r) => r.body.outcome === 'waitlisted').map((r) => r.body.position).sort((a, b) => a - b);
  assert.equal(reserved.length, 1);
  assert.deepEqual(positions, Array.from({ length: 19 }, (_, i) => i + 1));

  const after = await api(`/api/books/${book.id}`);
  assert.equal(after.body.book.available_copies, 0);
});

test('outbox retry on two servers at once sends each email exactly once', async () => {
  const s = await newStudent();
  const { rows } = await query(
    `INSERT INTO notifications (user_id, type, recipient, subject, body, created_at)
     SELECT $1, 'test', $2, 'Retry test', 'body', now() - interval '5 minutes' FROM generate_series(1, 30)
     RETURNING id`,
    [s.user.id, s.user.email],
  );
  const ids = rows.map((r) => r.id);

  // Two "instances" sweep the outbox simultaneously
  const [a, b] = await Promise.all([retryPending(), retryPending()]);
  const { rows: after } = await query('SELECT status, attempts FROM notifications WHERE id = ANY($1)', [ids]);

  assert.ok(a + b >= 30, `all 30 rows were picked up (got ${a} + ${b})`);
  assert.ok(after.every((n) => n.status === 'sent'), 'every row was sent');
  assert.ok(after.every((n) => n.attempts === 1), 'no row was sent twice');
});

test('RDS connections verify the server certificate with the AWS CA bundle', async () => {
  const { rdsSsl } = await import('../src/db/index.js');
  const ssl = rdsSsl();
  assert.equal(ssl.rejectUnauthorized, true);
  assert.match(ssl.ca, /BEGIN CERTIFICATE/);
});
