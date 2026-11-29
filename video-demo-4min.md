# Video demo: the 4 minute version

The same flow as the long video (**app → AWS → app**), with only the best moments.
Every scene is short, so the words to say are short too. Speak at a normal speed.

| Time | Scene | 🟦 App | 🟧 AWS |
|---|---|---|---|
| 0:00 – 0:15 | 1 Welcome | home page | CloudFront |
| 0:15 – 0:40 | 2 Find a book | search, book page | RDS, Secrets Manager |
| 0:40 – 1:35 | 3 Reserve → email ⭐ | **Reserve a copy** → **Emails: Sent** → inbox | SQS → Lambda → SES |
| 1:35 – 2:25 | 4 Waitlist ⭐ | Karma waits, gets the book | Lambda log |
| 2:25 – 2:50 | 5 New book | **Add book** + cover | S3 |
| 2:50 – 3:25 | 6 Safe and always on ⭐ | site still 200, internal API 403 | terminate EC2, WAF |
| 3:25 – 4:00 | 7 Finale | home page | EventBridge, CloudWatch dashboard |

---

## Before recording (the day before / 1 hour before)

Do **Part 1 Steps 1–6 of `video-demo.md`** (OBS, check the system, demo users, reset data, `cover.jpg`). Then add these changes:

**B.1 Create Tashi beforehand** (no live sign-up in this video).
App → **Join** → `Tashi Dema` · `02230297.cst+studenta@rub.edu.bt` (or `+studenta2` if `+studenta` is already used, verified in SES) · Student · Information Technology → **Create account**.

**B.2 Make the graphs have data.** About **30–60 minutes before** you record Scene 7, use the app for a few minutes (browse, reserve, cancel). Then the CloudWatch dashboard has lines to show.
Reset Clean Code afterwards: `https://d2cv9uchj7nxsw.cloudfront.net/books/1` must show **1 of 1 available**.

**B.3 Open the windows:**

| Window | What | Signed in as | Start on |
|---|---|---|---|
| **W1** | Chrome | **Tashi** | the home page, plus a 2nd tab with **Outlook** (`outlook.office.com`) |
| **W2** | Chrome Incognito (**Ctrl + Shift + N**) | **Librarian** | **Emails** |
| **W3** | Edge | **Karma** | `…/books/1` (Clean Code) |
| **W4** | AWS console, Mumbai | – | the 10 tabs below |
| **W5** | Git Bash | – | in the project folder |

Zoom every window to **110 %** (**Ctrl** and **+**).

**B.4 The 10 AWS tabs in W4, in this order** (top search bar → service → clicks):

| Tab | Service | Clicks |
|---|---|---|
| **A1** | CloudFront | **Distributions** → the one with `d2cv9uchj7nxsw.cloudfront.net` |
| **A2** | Secrets Manager | **library/db** (⚠️ never click *Retrieve secret value*) |
| **A3** | RDS | **Databases** → **library-db** → **Connectivity & security** tab |
| **A4** | SQS | **library-notifications** → **Lambda triggers** tab |
| **A5** | CloudWatch | **Logs → Log groups** → `/aws/lambda/library-notifier` |
| **A6** | S3 | `library-covers-…` bucket → **covers/** folder |
| **A7** | EC2 | **Instances** |
| **A8** | WAF & Shield | **Web ACLs** → region **Global (CloudFront)** → **library-cdn** → **Rules** tab |
| **A9** | EventBridge | **Scheduler → Schedules** → **library-daily** |
| **A10** | CloudWatch | **Dashboards** → **cst-library** → time **1h** |

Go to the next tab with **Ctrl + Tab**, and change window with **Alt + Tab**.
⚠️ Never click the account name at the top right (it shows the account ID).

**B.5 Practise each scene once** without recording, then reset Clean Code to **1 of 1 available** again.

---

## Scene 1: Welcome (0:00 – 0:15)

1. 📍 **W1** (home page). ▶️ Start recording.
2. 🎙️ *"This is the CST Library Reservation System, running on AWS. Students reserve books and get emails; librarians run the desk."*
3. 🖱️ Scroll down a little, then back up.
4. 📍 **Alt + Tab → W4, tab A1 CloudFront**. Point at the domain name.
5. 🎙️ *"It's delivered over HTTPS by Amazon CloudFront."*
6. ⏹️ Stop.

## Scene 2: Find a book (0:15 – 0:40)

1. 📍 **W1**. ▶️ Start.
2. 🖱️ **Catalogue** → type `Clean Code` → click the book.
3. 👀 **Shelf SE-A1**, **1 of 1 available**, **Reserve a copy**.
4. 🎙️ *"Tashi searches the catalogue. One copy is left, on shelf SE-A1."*
5. 📍 **W4, Ctrl + Tab → A2 Secrets Manager**. Point at **library/db**.
6. 🎙️ *"The servers get the database password from Secrets Manager. It's never in the code."*
7. **Ctrl + Tab → A3 RDS**. Point at **Publicly accessible: No**.
8. 🎙️ *"The books live in Amazon RDS PostgreSQL, in a private subnet."*
9. ⏹️ Stop.

## Scene 3: Reserve, and the email arrives ⭐ (0:40 – 1:35)

Do it without stopping: the logs are live.

1. 📍 **W1** (Clean Code page). ▶️ Start.
2. 🖱️ **Reserve a copy**. 👀 The green message, **"A copy is held for you."**
3. 🎙️ *"Tashi reserves it. The database locks the row so nobody else gets this copy, and an email message goes onto a queue."*
4. 📍 **W4 → A4 SQS**. 👀 `library-notifier` **Enabled**.
5. 🎙️ *"Amazon SQS holds the message, and triggers a Lambda function."*
6. **Ctrl + Tab → A5**. 🖱️ **Log streams** → the first (newest) stream → **Filter events** type `email_sent` → **Enter**.
7. 👀 The `email_sent` line with the `sesMessageId`.
8. 🎙️ *"Lambda sent it through Amazon SES, seconds ago."*
9. 📍 **W2** (Librarian, **Emails**) → **F5**. 👀 The newest row: Tashi, **Sent**.
10. 🎙️ *"The librarian's email log shows it as sent…"*
11. 📍 **W1 → Outlook tab** → **F5** → open the new email.
12. 🎙️ *"…and here it is in Tashi's inbox."*
13. ⏹️ Stop.

## Scene 4: One copy, two students ⭐ (1:35 – 2:25)

1. 📍 **W3** (Karma, Clean Code page) → **F5**. ▶️ Start.
2. 👀 **0 of 1 available**. 🖱️ **Join the waitlist**. 👀 **#1**.
3. 🎙️ *"Karma wants it too, so Karma joins the waitlist."*
4. 📍 **W2** (Librarian) → **Circulation** → **Ready for pickup** → Tashi's row → **Check out**.
5. Tab **Active loans** → the same row → **Check in**.
6. 👀 The message that it's **now held for Karma Tenzin**.
7. 🎙️ *"Tashi borrows the book and brings it back. Watch Karma."*
8. 📍 **W3** → **F5** → 🔔 bell → **Now available: Clean Code**.
9. 🎙️ *"Karma is moved up automatically and emailed. Nobody had to do anything."*
10. 📍 **W4 → A5** → **Refresh** → the new `email_sent` line.
11. ⏹️ Stop.

## Scene 5: A new book (2:25 – 2:50)

1. 📍 **W2** → **Books** → **Add book**. ▶️ Start.
2. 🖱️ **ISBN** `9781491950357` → **Auto-fill** → **Shelf location** `CL-B2` → **Upload cover** → `cover.jpg` → **Add book**.
3. 🎙️ *"The librarian adds a book. The details fill in from the ISBN, and the cover photo…"*
4. 📍 **W4 → A6 S3** → 🔄 refresh. 👀 The new file, **Last modified** just now.
5. 🎙️ *"…goes into a private S3 bucket. The app shows it with a temporary signed link."*
6. ⏹️ Stop.

## Scene 6: Safe and always on ⭐ (2:50 – 3:25)

Before you record: put **W5 Git Bash** on the left half (**Win + ←**) and **W4 tab A7 EC2** on the right half (**Win + →**). In Git Bash, paste and press Enter:
```bash
while true; do echo "$(date +%T) $(curl -s -o /dev/null -w '%{http_code}' https://d2cv9uchj7nxsw.cloudfront.net/api/health)"; sleep 1; done
```

1. ▶️ Start.
2. 🎙️ *"Two servers in two Availability Zones. On the left, a check every second. Now I switch one server off."*
3. 🖱️ Tick **one** instance → **Instance state** → **Terminate (delete) instance** → **Terminate (delete)**.
4. 👀 Git Bash keeps printing **200** (let it run about 10 seconds).
5. 🎙️ *"Still 200. The load balancer moves everyone to the healthy server, and Auto Scaling starts a new one by itself."*
6. 🖱️ Click Git Bash → **Ctrl + C** → paste and **Enter**:
   ```bash
   curl -s -o /dev/null -w "internal API without token: %{http_code}\n" -X POST https://d2cv9uchj7nxsw.cloudfront.net/api/internal/jobs/daily
   ```
   👀 `internal API without token: 403`
7. 📍 **W4 → Ctrl + Tab → A8 WAF**. Point at the 4 rules.
8. 🎙️ *"And AWS WAF protects the front door: it blocks common attacks, SQL injection, floods of requests, and the internal API, like that 403."*
9. ⏹️ Stop.

## Scene 7: Finale (3:25 – 4:00)

1. 📍 **W4 → A9 EventBridge**. ▶️ Start.
2. 🎙️ *"Every morning at 8, EventBridge Scheduler runs a Lambda that sends due-date reminders."*
3. **Ctrl + Tab → A10 Dashboard** → 🔄 refresh → scroll slowly.
4. 🎙️ *"And CloudWatch watches everything: requests, the database, the queue and emails, with alarms that email me through SNS."*
5. 📍 **Alt + Tab → W1** (home page).
6. 🎙️ *"CloudFront and WAF at the front, Elastic Beanstalk with Auto Scaling across two zones, RDS, Secrets Manager and S3 for data, and SQS, Lambda and SES for emails, all built with Terraform. Thank you."*
7. ⏹️ Stop.

---

## Edit it to 4:00 (Clipchamp)

1. Import the 7 clips → put them in order on the timeline.
2. **Cut** every pause, page load and wait (select → **Split** → **Delete**). This is what makes it fit 4:00.
3. **Speed up** anything slow you can't cut (typing the ISBN, waiting for the log): **Speed 2x–4x**.
4. Add a small top-left label on each part: `In the app` / `In AWS: Amazon SQS` (the right service name).
5. **Zoom** to about 150 % on the important lines: the `email_sent` log, **Sent** in the Emails page, the email in the inbox, Karma's bell, the S3 file, the **200**s and the **403**.
6. A 3-second title at the start (*CST Library Reservation System on AWS*, name, student ID) and a 3-second end card with the list of services.
7. Check the length at the bottom of Clipchamp: aim for **3:50 – 4:00**. Too long? Make Scenes 2 and 5 shorter first.
8. **Export → 1080p**.

## After recording

- Reset Clean Code (librarian → **Circulation** → **Check in** / 🗑️ **Cancel reservation**) so it shows **1 of 1 available**.
- Delete the added book (**Books** → 🗑️), unless you want to keep it.
- Run `.\pause.ps1` in the `infra` folder if you're done for the day.
