# AWS Services and Architecture: CST Library Reservation System

This file explains **the architecture in detail** and **every AWS service** in the project:
- what the service is
- its **function** here
- **why** we chose it, and the alternatives
- how it is **configured**
- what it **costs**

| | |
|---|---|
| **Region** | ap-south-1 (Mumbai): the closest AWS region to Bhutan, with every service we need |
| **Availability Zones** | ap-south-1a (AZ-A) and ap-south-1b (AZ-B) |
| **Live URL** | `https://d2cv9uchj7nxsw.cloudfront.net` |
| **Built with** | Terraform (`infra/`), application code uses the AWS SDK for JavaScript v3 |
| **Costs** | Approximate on-demand prices for ap-south-1 (USD) |

---

## Contents

**Part A: Architecture**
1. [The big picture](#1-the-big-picture)
2. [Architecture diagram](#2-architecture-diagram)
3. [The layers, top to bottom](#3-the-layers-top-to-bottom)
4. [Network design](#4-network-design)
5. [How a request flows (step by step)](#5-how-a-request-flows-step-by-step)
6. [How email and reminders flow](#6-how-email-and-reminders-flow)
7. [High availability and what happens when something fails](#7-high-availability-and-what-happens-when-something-fails)
8. [Security in layers](#8-security-in-layers)
9. [Deployment flow (CI/CD)](#9-deployment-flow-cicd)

**Part B: Services**

10. [Summary table of all services](#10-summary-table-of-all-services)
11. [Networking services](#11-networking-services)
12. [Compute services](#12-compute-services)
13. [Data services](#13-data-services)
14. [Messaging and scheduling services](#14-messaging-and-scheduling-services)
15. [Edge and protection services](#15-edge-and-protection-services)
16. [Monitoring and cost services](#16-monitoring-and-cost-services)
17. [Security and identity services](#17-security-and-identity-services)
18. [Delivery tools](#18-delivery-tools)
19. [Services considered but not used](#19-services-considered-but-not-used)

**Part C: Cost**

20. [Cost summary](#20-cost-summary)

---

# Part A: Architecture

## 1. The big picture

The CST Library system is a **three-tier web application** running on AWS:

| Tier | What it is | AWS services |
|---|---|---|
| **Presentation (edge)** | Where users connect | CloudFront, WAF |
| **Application** | The Node.js/Express API and the React website | Application Load Balancer, Elastic Beanstalk, EC2, Auto Scaling |
| **Data** | Where information is stored | RDS PostgreSQL, ElastiCache, S3, Secrets Manager |

Next to the request path there is an **asynchronous email path**: SQS → Lambda → SES, triggered by EventBridge Scheduler for daily reminders. Students never wait for an email to be sent.

Around everything there are **supporting services**:
- **Monitoring:** CloudWatch, SNS, Budgets
- **Identity:** IAM, STS, KMS
- **Delivery:** Terraform, GitHub Actions

**Five design goals shaped every choice:**
1. **Available:** survive the loss of one server or one whole data centre (AZ).
2. **Correct:** the last copy of a book goes to exactly one student, even under heavy load.
3. **Secure:** only CloudFront is public; servers and database are private; no stored AWS keys.
4. **Automated:** the infrastructure is code, and every change is tested and deployed automatically.
5. **Cheap:** under USD 50 a month, with expensive parts switched on only when needed.

---

## 2. Architecture diagram

```
                              Students / Librarians (browser)
                                          │ HTTPS 443
                                          ▼
                    ┌────────────────────────────────────────────┐
                    │  Amazon CloudFront  +  AWS WAF (library-cdn) │   ← the ONLY public entry point
                    │  HTTPS, edge cache for /assets/*             │
                    └──────────────────────┬─────────────────────┘
                                           │ HTTP 80 (CloudFront prefix list only)
 ┌──────────────────────── VPC 10.0.0.0/16 (ap-south-1) ────────────────────────┐
 │        AZ-A (ap-south-1a)                       AZ-B (ap-south-1b)            │
 │ ┌─ Public subnet 10.0.0.0/19 ───────┐   ┌─ Public subnet 10.0.32.0/19 ──────┐ │
 │ │  NAT-A        ┌───────────────────┴───┴──────────┐        NAT-B           │ │
 │ │               │   Application Load Balancer      │                         │ │
 │ └───────────────┴───────┬──────────────────┬───────┴─────────────────────────┘ │
 │          TCP 8080       │                  │      TCP 8080      (Internet GW)  │
 │ ┌─ Private app 10.0.64.0/19 ─┐   ┌─ Private app 10.0.96.0/19 ─┐                │
 │ │  EC2 (Elastic Beanstalk)   │   │  EC2 (Elastic Beanstalk)   │  Auto Scaling  │
 │ │  ElastiCache (Valkey)      │   │                            │  min 2 / max 4 │
 │ │  VPC interface endpoints   │   │  VPC interface endpoints   │                │
 │ └──────────────┬─────────────┘   └──────────────┬─────────────┘                │
 │       TCP 5432 │ (TLS)                           │                             │
 │ ┌─ Private DB 10.0.128.0/19 ─┐   ┌─ Private DB 10.0.160.0/19 ─┐                │
 │ │  RDS PostgreSQL PRIMARY    │──▶│  RDS STANDBY (sync copy)   │  Multi-AZ      │
 │ └────────────────────────────┘   └────────────────────────────┘  no internet   │
 └───────────────────────────────────────────────────────────────────────────────┘
        │ (through VPC endpoints)
        ├──▶ Secrets Manager (DB password)      ├──▶ S3 (covers, logs, bundles)
        ├──▶ CloudWatch Logs / Metrics          └──▶ SQS library-notifications ──▶ DLQ
                                                              │
                                                              ▼
                                              Lambda library-notifier ──▶ Amazon SES ──▶ student inbox

 EventBridge Scheduler (08:00 Asia/Thimphu) ──▶ Lambda library-daily-reminders ──▶ app /api/internal/jobs/daily
 CloudWatch (7 alarms, dashboard) ──▶ SNS library-alerts ──▶ team email        AWS Budgets ($50/month)
 GitHub Actions ──(OIDC, temporary credentials)──▶ S3 bundle ──▶ Elastic Beanstalk rolling deploy
```

The full drawn diagram is in the report (Figure 1). The Cloud Architecture Lab file is `docs/architecture/library-architecture.json`.

---

## 3. The layers, top to bottom

### Layer 1: Edge (CloudFront + WAF)
- Users connect to **CloudFront** over HTTPS, so we get HTTPS without owning a domain.
- **WAF** inspects every request at the edge location and blocks attacks before they reach Mumbai.
- Static files (`/assets/*`, the React build) are served from the **edge cache**. Pages and `/api/*` are forwarded to the load balancer with caching off.

### Layer 2: Load balancing (ALB)
- The **Application Load Balancer** sits in the two public subnets, one in each AZ.
- Its security group accepts traffic **only from CloudFront's IP list** (`com.amazonaws.global.cloudfront.origin-facing`), so nobody can bypass WAF.
- It health-checks `/api/health` every few seconds and only sends traffic to healthy servers.

### Layer 3: Application (Elastic Beanstalk on EC2)
- **2 to 4 EC2 instances** (t3.micro, Node.js 22 on Amazon Linux 2023) in the **private app subnets**, at least one per AZ.
- Each runs the same Express app, which serves the API and the React website.
- Servers are **stateless**: sessions are signed JWTs and data lives in RDS, so any server can answer any request and a server can be replaced at any time.
- **Auto Scaling** adds a server above 70% CPU and removes one below 25%.

### Layer 4: Data (RDS, ElastiCache, S3, Secrets Manager)
- **RDS PostgreSQL** is the source of truth: books, users, reservations, loans and notifications. It runs **Multi-AZ**: a primary in AZ-A and a synchronous standby in AZ-B.
- **ElastiCache (Valkey)** caches catalogue and availability reads to take load off the database.
- **S3** stores book covers (private; served with 1-hour presigned links), ALB logs, deploy bundles and Terraform state.
- **Secrets Manager** holds the database password; the app reads it at start-up.

### Layer 5: Asynchronous work (SQS, Lambda, SES, EventBridge)
- Emails are **queued** in SQS and sent by a **Lambda** through **SES**, so the web request never waits for email.
- **EventBridge Scheduler** starts a daily Lambda at 08:00 Bhutan time for reminders and hold expiry.

### Layer 6: Operations (CloudWatch, SNS, Budgets, IAM, Terraform, GitHub Actions)
- **CloudWatch** collects logs and metrics; **7 alarms** email the team through **SNS**.
- **Budgets** warns before USD 50 a month.
- **IAM** gives every component its own least-privilege role.
- **Terraform** builds everything; **GitHub Actions** tests and deploys every change.

---

## 4. Network design

### 4.1 The VPC and subnets

One VPC, `10.0.0.0/16`, split into **6 subnets (/19 each, 8,187 usable IPs)**, three tiers × two AZs:

| Tier | AZ-A | AZ-B | What lives there | Route to the internet |
|---|---|---|---|---|
| **Public** | 10.0.0.0/19 | 10.0.32.0/19 | ALB, NAT Gateways | Internet Gateway (two-way) |
| **Private app** | 10.0.64.0/19 | 10.0.96.0/19 | EC2 instances, ElastiCache, interface endpoints | NAT Gateway in the same AZ (outbound only) |
| **Private DB** | 10.0.128.0/19 | 10.0.160.0/19 | RDS primary and standby | **None**: local routes only |

### 4.2 Route tables

| Route table | Routes | Why |
|---|---|---|
| `public-rt` | `0.0.0.0/0 → Internet Gateway` | The ALB receives traffic; NAT reaches the internet |
| `private-app-a-rt` | `0.0.0.0/0 → NAT-A`, S3 → gateway endpoint | AZ-A servers go out through their own NAT |
| `private-app-b-rt` | `0.0.0.0/0 → NAT-B`, S3 → gateway endpoint | AZ-B servers have their own NAT, so there is no cross-AZ single point of failure |
| `db-rt` | local only | The database can never reach or be reached from the internet |

### 4.3 Why each network piece exists

| Piece | Function | Why |
|---|---|---|
| **Two AZs** | Two physically separate data centres | Lose one, keep running |
| **Public subnets** | Only for things that must face the internet | Smallest possible public surface (ALB + NAT) |
| **Private app subnets** | Servers with no public IP | Cannot be attacked directly from the internet |
| **Private DB subnets** | Database with no internet route | Even a mistake in a security group can't expose it to the internet |
| **NAT Gateway per AZ** | Outbound-only internet for servers (npm, Beanstalk agent, SES) | One NAT would be a single point of failure for both AZs |
| **S3 gateway endpoint** | Private, free path to S3 | Covers and bundles never touch the internet or NAT |
| **Interface endpoints** | Private path to Secrets Manager, SQS, CloudWatch Logs and Monitoring | AWS API traffic stays on AWS's network; lower NAT data cost |

### 4.4 Security group chain

Each tier only accepts traffic from the tier directly in front of it. Rules point at other **security groups**, not IP addresses, so they stay correct when Auto Scaling replaces servers.

```
Internet ──443──▶ CloudFront+WAF ──80 (prefix list)──▶ sg-alb ──8080──▶ sg-app ──5432──▶ sg-db
                                                                            ├──6379──▶ sg-cache
                                                                            └──443───▶ sg-endpoints
```

| Security group | Inbound rule | Attached to |
|---|---|---|
| `library-alb` | TCP 80 from the CloudFront managed prefix list only | Load balancer |
| `library-app` | TCP 8080 from `library-alb` | EC2 instances |
| `library-db` | TCP 5432 from `library-app` | RDS |
| `library-cache` | TCP 6379 from `library-app` | ElastiCache |
| `library-endpoints` | TCP 443 from `library-app` | Interface endpoints |

---

## 5. How a request flows (step by step)

Example: **a student reserves a book.**

| Step | What happens | Services |
|---|---|---|
| 1 | The browser opens `https://d2cv9uchj7nxsw.cloudfront.net` and sends `POST /api/reservations` with the JWT | CloudFront |
| 2 | WAF checks the request: common attacks, SQL injection, rate limit, internal-path rule | WAF |
| 3 | CloudFront forwards the API call to the ALB (static files would come from the edge cache) | CloudFront → Internet Gateway → ALB |
| 4 | The ALB picks a healthy server in AZ-A or AZ-B | ALB, EC2, Auto Scaling |
| 5 | The app checks the JWT and the student's role | EC2 (Express) |
| 6 | The app opens a transaction on the **RDS primary** over verified TLS: `SELECT … FOR UPDATE` locks the book row | RDS |
| 7 | If a copy is free: insert a `reserved` row (48-hour pickup) and reduce available copies. If not: insert a `waitlisted` row | RDS |
| 8 | In the **same transaction** it inserts an email row into the `notifications` table (the **outbox**), then `COMMIT` | RDS |
| 9 | The app answers the student immediately, then publishes the email to SQS through the VPC endpoint | SQS |
| 10 | The cached catalogue version is bumped so the next read shows the new availability | ElastiCache |

**Why the lock matters:** if 20 students press "Reserve" on the last copy at the same instant, the database queues them on the row lock. The first gets the copy; the rest see zero copies and join the waitlist in order. Our automated test proves exactly one wins.

---

## 6. How email and reminders flow

### 6.1 Reservation and "book available" emails

```
App (outbox row committed) ──▶ SQS library-notifications ──▶ Lambda library-notifier ──▶ SES ──▶ inbox
                                   │ fails 3 times                     │
                                   ▼                                   └─▶ reports "sent"/"failed" to app
                           SQS DLQ (14 days) ──▶ CloudWatch alarm ──▶ SNS ──▶ team email
```

1. The email row is saved **with** the reservation, so an email is never lost and is never sent for a failed reservation.
2. The app publishes it to SQS after commit. If SQS is unavailable, a retry job republishes pending rows every minute. `FOR UPDATE SKIP LOCKED` stops two servers sending the same email.
3. SQS triggers the **notifier Lambda** with up to 10 messages. It sends each email with SES and reports only the failed ones back (**partial batch failures**).
4. A failed message is retried; after **3 attempts** it moves to the **dead-letter queue**, the `library-email-dlq` alarm fires, and the team gets an email.
5. The Lambda tells the app the result, so the librarian's **Email log** shows *In SQS → Sent* (or *Failed*).

### 6.2 Daily reminders

```
EventBridge Scheduler (cron 0 8 * * ? *, Asia/Thimphu) ──▶ Lambda library-daily-reminders
     ──▶ HTTPS POST /api/internal/jobs/daily (with X-Internal-Token) ──▶ app
     ──▶ expires uncollected 48-hour holds, promotes the waitlist, queues pickup/due/overdue reminders
     ──▶ the emails follow the same SQS → Lambda → SES path
```

---

## 7. High availability and what happens when something fails

| Failure | What the system does | What the student sees |
|---|---|---|
| **One EC2 server crashes** | The ALB health check marks it unhealthy and stops routing to it; Auto Scaling launches a replacement | Nothing: the other server answers |
| **A whole AZ goes down** | The ALB sends all traffic to the other AZ; RDS fails over to the standby; NAT in the other AZ still works | A few seconds of errors, then normal |
| **RDS primary fails** | Multi-AZ promotes the standby in AZ-B (about 60–120 s), same endpoint name, no data loss (synchronous copy) | A short pause, then normal |
| **ElastiCache fails** | The app falls back to an in-memory cache and reads from RDS | Slightly slower pages |
| **SQS, Lambda or SES fails** | Reservations still succeed; emails wait in the outbox or the queue and are retried | The email arrives later |
| **Email keeps failing** | After 3 tries it goes to the DLQ, and the alarm emails the team | Team investigates |
| **A bad deployment** | New instances fail health checks; Elastic Beanstalk rolls back; GitHub Actions fails the job | Nothing: the old version keeps running |
| **Whole region fails** | Not covered (backups are in the same region) | Site down: acceptable for a college library; future work is cross-region backups |

**Tested on the live system:**
- An EC2 instance was terminated: the site stayed up and Auto Scaling replaced it.
- Emails to unverified addresses went to the DLQ and raised the alarm.

---

## 8. Security in layers

| Layer | Controls |
|---|---|
| **Edge** | HTTPS only (HTTP redirected); WAF: AWS common rules, SQL-injection rules, 3,000 requests / 5 min per IP, `/api/internal/` blocked without the token |
| **Network** | Private subnets; no public IPs on servers; DB subnets with no internet route; security group chain; ALB only accepts CloudFront |
| **Identity** | One least-privilege IAM role per component; IMDSv2 required on EC2; GitHub deploys with OIDC (temporary credentials, no stored keys); IAM user with MFA, never root |
| **Data** | RDS, S3, ElastiCache, SQS and Secrets Manager encrypted at rest (KMS / SSE); TLS to RDS with **certificate verification** (AWS CA bundle) and to ElastiCache; S3 Block Public Access; covers only via 1-hour presigned URLs |
| **Secrets** | DB password only in Secrets Manager; `terraform.tfvars`, `backend.hcl` and state files never committed |
| **Application** | bcrypt password hashes; signed JWTs; role checks (student/librarian); zod input validation; helmet security headers; login rate limit; sign-up cannot create a librarian; `trust proxy 2` so limits use the real client IP |

---

## 9. Deployment flow (CI/CD)

```
git push main ──▶ TEST ──pass──▶ BUILD ──pass──▶ DEPLOY ──▶ health OK? ──yes──▶ smoke test, update Lambdas ──▶ LIVE
                   │ fail                                    │ no
                   ▼                                         ▼
             nothing deploys                     Elastic Beanstalk rolls back, job fails
```

| Stage | What it does |
|---|---|
| **Test** | Starts a PostgreSQL 16 container and runs **10 API tests**: login, roles, the full reserve → waitlist → checkout → return flow, a 20-student race, no duplicate emails, verified TLS |
| **Build** | Builds the React app and creates three zip bundles (app, notifier Lambda, reminders Lambda) |
| **Deploy** | Signs in to AWS with **OIDC** (`github-actions-library-deploy`) in the `production` environment, uploads the bundle to S3, creates a new Beanstalk version and starts a **rolling deploy with an additional batch** (always 2 healthy servers) |
| **Verify** | Waits until the environment is Ready and checks the running version; fails if Beanstalk rolled back. Smoke-tests `/api/health` and updates both Lambdas |

**Infrastructure** changes go through Terraform: `terraform plan` → review → `terraform apply`. `demo.tfvars` switches on the demo extras, and `pause.ps1` / `resume.ps1` stop and restart the stack.

---

# Part B: Services

## 10. Summary table of all services

| # | Service | Category | Function in this project | When on |
|---|---|---|---|---|
| 1 | **Amazon VPC** | Networking | Private network over 2 AZs with public, app and DB tiers | Always |
| 2 | **Internet Gateway** | Networking | Lets the public ALB receive traffic and the NAT reach the internet | Always |
| 3 | **NAT Gateway** | Networking | Outbound-only internet for private servers | 1 always, 2nd in demo period |
| 4 | **VPC endpoints** | Networking | Private access to S3, Secrets Manager, SQS, CloudWatch | S3 always, interface in demo period |
| 5 | **Security groups** | Networking/security | Firewall per tier | Always |
| 6 | **Elastic Beanstalk** | Compute | Runs, scales and deploys the Node.js app | Always |
| 7 | **Amazon EC2** | Compute | The 2–4 servers running Express | Always |
| 8 | **EC2 Auto Scaling** | Compute | Keeps 2–4 instances, replaces failed ones | Always |
| 9 | **Application Load Balancer** | Networking | Spreads requests over healthy servers in both AZs | Always |
| 10 | **AWS Lambda** | Serverless compute | Email sender and daily-job trigger | Always |
| 11 | **Amazon RDS for PostgreSQL** | Database | Main database with row locking | Always (Multi-AZ in demo period) |
| 12 | **Amazon ElastiCache (Valkey)** | Cache | Catalogue/availability cache | Demo period |
| 13 | **Amazon S3** | Storage | Covers, ALB logs, deploy bundles, Terraform state | Always |
| 14 | **AWS Secrets Manager** | Security | Database credentials | Always |
| 15 | **Amazon SQS** | Messaging | Email queue + dead-letter queue | Always |
| 16 | **Amazon SES** | Messaging | Sends emails | Always |
| 17 | **Amazon EventBridge Scheduler** | Scheduling | Daily 08:00 reminders job | Always |
| 18 | **Amazon CloudFront** | Content delivery | HTTPS entry point, edge cache | Always |
| 19 | **AWS WAF** | Security | Blocks attacks, floods and the internal API | Always |
| 20 | **Amazon CloudWatch** | Monitoring | Logs, metrics, 7 alarms, dashboard | Always |
| 21 | **Amazon SNS** | Messaging | Emails alarms to the team | Always |
| 22 | **AWS IAM + STS** | Identity | Least-privilege roles, GitHub OIDC | Always |
| 23 | **AWS KMS** (implicit) | Security | Encryption keys for RDS, Secrets Manager, ElastiCache | Always |
| 24 | **AWS Budgets / Cost Explorer** | Cost | Monthly alert and cost reports | Always |
| 25 | **Resource Groups & Tag Editor** | Management | Find all `Project = cst-library` resources | Always |

**More than 20 AWS services** (the proposal promised "more than 15").

---

## 11. Networking services

### 11.1 Amazon VPC
- **What it is:** a private, isolated network in AWS where we choose the IP range, subnets and routing.
- **Function:** holds all our servers, database and cache in three tiers across two AZs (see section 4).
- **Why:** the default VPC only has public subnets. A custom VPC lets us keep everything except the ALB private, and two AZs give availability.
- **Config:** `10.0.0.0/16`, 6 × /19 subnets, 4 route tables, DNS hostnames and resolution on. Code: `infra/network.tf`.
- **Cost:** free.

### 11.2 Internet Gateway
- **What it is:** the VPC's two-way door to the internet.
- **Function:** lets the public ALB receive CloudFront's traffic and lets the NAT Gateways reach the internet.
- **Why:** without it nothing in the VPC could talk to the internet. Only the public subnets route to it.
- **Cost:** free.

### 11.3 NAT Gateway (+ Elastic IP)
- **What it is:** a managed device that allows **outbound** connections from private subnets and blocks all **inbound** ones.
- **Function:** private servers download npm packages, talk to the Beanstalk service and call SES.
- **Why:** servers stay private but still have internet access. In the demo period there is **one per AZ** (`library-nat-a`, `library-nat-b`), so losing one AZ doesn't cut the other off.
- **Alternatives:** a NAT instance (cheaper, but we would have to patch and scale it); public IPs on servers (rejected: exposes them).
- **Cost:** **~$1.30/day per NAT** plus ~$0.056 per GB processed. This is the largest fixed cost, which is why the second NAT is demo-only and `pause.ps1` removes the NATs overnight.

### 11.4 VPC endpoints (gateway + interface / PrivateLink)
- **What they are:** private connections from the VPC to AWS services, without the internet.
- **Function:**

| Endpoint | Type | Used for |
|---|---|---|
| S3 | Gateway (free) | Cover uploads/downloads, bundle downloads |
| Secrets Manager | Interface | Reading the DB password at start-up |
| SQS | Interface | Publishing email messages |
| CloudWatch Logs | Interface | Streaming logs |
| CloudWatch Monitoring | Interface | Sending metrics |

- **Why:** better security (traffic stays on AWS's network), lower latency, and less NAT data cost. Private DNS is on, so the SDK uses them automatically.
- **Cost:** S3 gateway endpoint free. Interface endpoints **~$0.25/day each per AZ** (4 × 2 AZs ≈ $2/day), demo period only.

### 11.5 Security groups (+ CloudFront managed prefix list)
- **What they are:** stateful firewalls attached to resources; they allow only the traffic listed.
- **Function:** the chain CloudFront → ALB → app → DB/cache/endpoints (see section 4.4).
- **Why:** defence in depth. Even if one layer is misconfigured, the next still protects the data. The prefix list makes WAF impossible to bypass.
- **Code:** `infra/security_groups.tf`.
- **Cost:** free.

### 11.6 Application Load Balancer (Elastic Load Balancing)
- **What it is:** a layer-7 (HTTP) load balancer.
- **Function:** one entry point behind CloudFront that spreads requests over healthy instances in both AZs.
- **Config:**
  - internet-facing in both public subnets, HTTP 80 listener (users get HTTPS from CloudFront)
  - target port 8080, health check `/api/health`
  - access logs to S3
- **Why:** health checks by URL path and automatic removal of bad servers. A Network Load Balancer works at layer 4 and can't check paths.
- **Cost:** **~$0.60/day** plus LCU usage.

---

## 12. Compute services

### 12.1 AWS Elastic Beanstalk
- **What it is:** a managed platform (PaaS). You upload code; it creates and runs the EC2 instances, Auto Scaling group, ALB, health monitoring and deployments.
- **Function:** runs the Express API and the React site in environment `cst-library-prod`.
- **Why:** our app is one Node.js service. Beanstalk gives load balancing, auto scaling, rolling deploys, rollback and platform patching without building a container cluster. We still define the VPC, security groups and IAM ourselves. It was the core service in our proposal.
- **Config:**

| Setting | Value | Purpose |
|---|---|---|
| Platform | Node.js 22 on Amazon Linux 2023 | Node 20 is end-of-life |
| Environment type | Load balanced (ALB) | High availability |
| Instances | t3.micro, min 2 / max 4, private subnets, no public IP, IMDSv2 | Security + availability |
| Scaling | Add at CPU > 70%, remove at < 25% | Scalability |
| Deployment | Rolling with additional batch, batch size 1 | Zero downtime, auto rollback |
| Health | Enhanced, `/api/health` | Only healthy servers get traffic |
| Managed updates | Weekly, minor + patch | OS and Node patched automatically |
| Logs | Streamed to CloudWatch, 14 days | Troubleshooting |

- **Alternatives:**
  - ECS/Fargate: more setup (containers, task definitions).
  - EKS: control plane ≈ $73/month, too complex.
  - Lambda + API Gateway: would need a rewrite for transactions and connection pooling.
- **Cost:** Beanstalk itself is **free**; you pay for the EC2 instances and the ALB.

### 12.2 Amazon EC2
- **What it is:** virtual servers.
- **Function:** the 2–4 servers that run the app, created by Beanstalk.
- **Config:** t3.micro (2 vCPU burst, 1 GiB), Amazon Linux 2023, instance profile `library-ec2-role`, no SSH key, IMDSv2 only.
- **Why:** smallest instance that runs Node.js comfortably; CPU stayed under 1% in the demo.
- **Cost:** **~$0.30/day per instance** (2 normally = ~$0.60/day).

### 12.3 EC2 Auto Scaling
- **What it is:** keeps a group of instances at the right size and replaces unhealthy ones.
- **Function:**
  - **Availability:** one instance per AZ minimum, and automatic replacement.
  - **Scalability:** adds servers at busy times, such as the start of a semester.
- **Proof:** terminating an instance kept the site up, and a replacement launched automatically.
- **Cost:** free (you pay for the instances).

### 12.4 AWS Lambda
- **What it is:** serverless functions that run only when triggered; you pay per request and per millisecond.
- **Function:**

| Function | Trigger | What it does | Config |
|---|---|---|---|
| `library-notifier` | SQS `library-notifications` (batch 10, partial batch failures) | Sends each email with SES, logs `email_sent`/`email_failed`, reports status to the app | Node.js 22, arm64, 30 s, 256 MB |
| `library-daily-reminders` | EventBridge Scheduler, 08:00 daily | Calls `/api/internal/jobs/daily` to expire holds, promote waitlists and queue reminders | Node.js 22, arm64, 30 s, 128 MB |

- **Why:** short, event-driven jobs. They scale automatically, cost almost nothing, and keep slow work off the web servers. They run **outside the VPC** because they only need SES and the app's HTTPS URL: no NAT cost and no database credentials. **arm64 (Graviton)** is cheaper.
- **Cost:** within the free tier (1 million requests/month): **≈ $0**.

---

## 13. Data services

### 13.1 Amazon RDS for PostgreSQL
- **What it is:** a managed relational database; AWS handles backups, patching, encryption and failover.
- **Function:** stores users, books, reservations, loans, notifications (the outbox) and the activity log.
- **Why PostgreSQL:**
  - The data is relational, with foreign keys.
  - The key requirement, "the last copy goes to one student", needs **row locks** (`SELECT … FOR UPDATE`) and real transactions.
  - Check constraints and partial unique indexes stop bad data even if the code has a bug.
  - DynamoDB was rejected because it has no joins and the waitlist logic would need complex conditional writes.
- **Config:**

| Setting | Value |
|---|---|
| Instance | `library-db`, PostgreSQL 16, **db.t4g.micro** (Graviton), 20 GiB gp3 |
| Network | Private DB subnets, `library-db` SG, not publicly accessible |
| Encryption | At rest (KMS); in transit TLS with certificate verification |
| **Multi-AZ** (demo period) | Synchronous standby in AZ-B, automatic failover in about 60–120 s |
| Backups | Automated, 1 day (Free plan limit; 7 days on a paid account) |
| Read replica | Supported in Terraform and code (`enable_read_replica`, `DATABASE_READ_URL`), **not deployed**: Free plan refused it (`InstanceQuotaExceeded`) |
| Migrations | Run at start-up behind an advisory lock, so several servers can start safely |

- **Cost:** **~$0.40/day** single-AZ; **Multi-AZ doubles it** (~$0.80/day).

### 13.2 Amazon ElastiCache (Valkey, Redis-compatible)
- **What it is:** a managed in-memory cache.
- **Function:** caches catalogue searches and availability, which are read much more often than they change.
- **Why:** reduces database load and speeds up pages.
  - **Invalidation:** the cache key includes a version number, so any change to a book bumps the version and invalidates all cached pages.
  - **Fallback:** if the cache fails, the app uses an in-memory cache, so the cache is not a single point of failure.
- **Config:** `library-cache`, Valkey 8.0, cache.t4g.micro, 1 node, TLS in transit, encrypted at rest.
- **Cost:** **~$0.40/day**, demo period only.

### 13.3 Amazon S3
- **What it is:** object storage.
- **Function:**

| Bucket | Purpose | Config |
|---|---|---|
| `library-covers-…` | Book cover images | Private; uploaded by the app; shown with **1-hour presigned URLs** |
| `library-logs-…` | ALB access logs | Lifecycle: Glacier after 30 days, delete after 365 |
| `library-artifacts-…` | Deploy bundles | Written by GitHub Actions, read by Beanstalk |
| `cst-library-tfstate-…` | Terraform state | Versioned, encrypted, locked |

- **Why:** cheap, durable storage. Presigned URLs keep covers private while browsers download them directly from S3. All buckets have Block Public Access on and SSE-S3 encryption.
- **Cost:** a few cents a month.

### 13.4 AWS Secrets Manager
- **What it is:** secure storage for secrets.
- **Function:** holds `library/db` (username, a 32-character random password, host, port, database name). The app reads it once at start-up through the VPC endpoint. Only `library-ec2-role` may read it.
- **Why:** the password is never in code, Git or plain configuration.
- **Future work:** automatic rotation.
- **Cost:** **$0.40/month** per secret.

---

## 14. Messaging and scheduling services

### 14.1 Amazon SQS
- **What it is:** a managed message queue.
- **Function:** holds emails waiting to be sent, and failed ones in a dead-letter queue.
- **Why:** sending email is slow and can fail. The queue **decouples** the website from email. Reservations stay fast, failures are retried, and nothing is lost (the transactional outbox pattern).
- **Config:**

| Queue | Settings |
|---|---|
| `library-notifications` | Standard, visibility timeout 180 s (6 × the Lambda timeout), 4-day retention, encrypted, redrive to the DLQ after **3** receives |
| `library-notifications-dlq` | Dead-letter queue, 14-day retention, alarm at ≥ 1 message |

- **Alternatives:** sending directly from the app (slow, and emails are lost if SES fails); SNS (no queue or retry semantics for this).
- **Cost:** first 1 million requests/month free: **≈ $0**.

### 14.2 Amazon SES
- **What it is:** an email-sending service.
- **Function:** sends reservation confirmations, "book now available" emails and pickup/due/overdue reminders, as text + HTML.
- **Why:** native to AWS, cheap, and callable from Lambda with an IAM role (no SMTP passwords).
- **Sandbox:** the account is in the SES sandbox, so it can only send to **verified addresses**. Production access needs an AWS review of the account owner, and the account is sponsored. Mail to unverified addresses fails, is retried 3 times, and lands in the DLQ with an alarm.
- **Cost:** $0.10 per 1,000 emails: **≈ $0**.

### 14.3 Amazon EventBridge Scheduler
- **What it is:** a serverless scheduler (cron in the cloud).
- **Function:** schedule `library-daily`, `cron(0 8 * * ? *)` in **Asia/Thimphu**, invokes `library-daily-reminders`, with 2 retries.
- **Why:** reminders must run daily without a server. A cron job on EC2 would run on every instance and stop if the server stopped. EventBridge rules only use UTC; Scheduler supports time zones.
- **Cost:** 14 million invocations/month free: **≈ $0**.

---

## 15. Edge and protection services

### 15.1 Amazon CloudFront
- **What it is:** AWS's content delivery network, with edge locations near users.
- **Function:** the **single public entry point**: HTTPS, edge caching and hiding the ALB.
- **Why:**
  1. HTTPS without buying a domain: the default `*.cloudfront.net` certificate.
  2. Speed: the React build files are cached at edge locations in India.
  3. Protection: WAF is attached here, and the ALB only accepts CloudFront.
- **Config:**

| Setting | Value |
|---|---|
| Origin | Beanstalk domain, HTTP 80 (inside AWS) |
| Default behaviour (pages, `/api/*`) | CachingDisabled, all viewer headers forwarded (the login token), HTTP → HTTPS redirect |
| `/assets/*` | CachingOptimized (long edge cache) |
| Other | HTTP/2 + HTTP/3, IPv6, price class 200 (includes India) |

- **Cost:** first 1 TB and 10 million requests/month free: **≈ $0**.

### 15.2 AWS WAF
- **What it is:** a web application firewall with managed rule sets.
- **Function:** web ACL **`library-cdn`** on CloudFront with 4 rules:

| Priority | Rule | Action |
|---|---|---|
| 0 | `block-internal-without-token`: `/api/internal/` without the `x-internal-token` header | Block |
| 1 | `rate-limit-per-ip`: more than 3,000 requests in 5 min from one IP (high, because the campus shares one IP) | Block |
| 2 | `AWSManagedRulesCommonRuleSet` (XSS, bad inputs; body-size rule set to count so cover uploads work) | Block |
| 3 | `AWSManagedRulesSQLiRuleSet` (SQL injection) | Block |

- **Why on CloudFront and not the ALB:** attacks are stopped at the edge before they use VPC capacity.
- **Cost:** ~$5/month per web ACL + $1 per rule + $0.60 per million requests: **≈ $0.30/day**.

---

## 16. Monitoring and cost services

### 16.1 Amazon CloudWatch
- **What it is:** AWS's monitoring service: logs, metrics, alarms and dashboards.
- **Function:**

| Feature | In this project |
|---|---|
| Logs | Beanstalk instance logs and both Lambda log groups (14 days, JSON events such as `email_sent`) |
| Metrics | ALB requests/5xx/latency, EC2 CPU, RDS CPU/connections/storage, SQS, Lambda |
| **7 alarms** | `unhealthy-hosts` (≥ 1 for 2 min), `alb-5xx` (> 10 in 5 min), `ec2-cpu` and `rds-cpu` (> 80% for 10 min), `rds-storage` (< 2 GB), **`email-dlq`** (≥ 1 message), `lambda-errors` (≥ 1) |
| Dashboard | `cst-library`: requests, latency, CPU, DB connections, email queue + DLQ, Lambda |

- **Why:** we find out about failures within minutes, not when a student complains.
- **Cost:** alarms $0.10 each/month, dashboard $3/month, logs a few cents: **≈ $0.15/day**.

### 16.2 Amazon SNS
- **What it is:** a publish/subscribe notification service.
- **Function:** topic `library-alerts` turns CloudWatch alarms (ALARM and OK) into **emails** to the team.
- **Why:** the simplest way to push alerts to people.
- **Cost:** first 1,000 emails/month free.

### 16.3 AWS Budgets and Cost Explorer
- **What they are:** Budgets alerts when spending passes a limit; Cost Explorer shows cost by service or tag.
- **Function:** budget `cst-library-monthly` = **USD 50/month**, filtered by the tag `Project = cst-library`, alerting at 80% actual and 100% forecast.
- **Why:** the project runs in a sponsored account, so cost overrun was a real risk in the proposal.
- **Cost:** the first 2 budgets are free.

### 16.4 Resource Groups and Tag Editor
- **Function:** every resource gets `Project = cst-library` and `ManagedBy = terraform` (Terraform `default_tags`).
- **Why:** cost reporting per project, and proof that nothing is left behind when the stack is destroyed.
- **Cost:** free.

---

## 17. Security and identity services

### 17.1 AWS IAM + STS
- **What it is:** IAM controls who can do what; STS issues temporary credentials.
- **Function:**

| Identity | Permissions (least privilege) |
|---|---|
| IAM user (with MFA) | Builds the project; root is never used |
| `library-ec2-role` | Read **one** secret, send to **one** queue, read/write `covers/*` only, read deploy bundles |
| `library-eb-service-role` | Beanstalk enhanced health and managed updates |
| `library-notifier-role` | Read the SQS queue, write logs, `ses:SendEmail` |
| `library-reminders-role` | Write logs only |
| `library-scheduler-role` | Invoke only the reminders Lambda |
| `github-actions-library-deploy` (OIDC) | Temporary credentials for **this repository only**: deploy Beanstalk versions, write the artifacts bucket, update the two Lambdas |

- **Why:** each part can do only its own job, so a compromised component can't reach the rest. The application code contains **no access keys**; the SDK gets temporary credentials from the instance role (IMDSv2) or the Lambda role.
- **Cost:** free.

### 17.2 AWS KMS (used implicitly)
- **Function:** AWS-managed keys encrypt RDS storage, Secrets Manager and ElastiCache at rest. S3 and SQS use service-managed encryption (SSE-S3, SSE-SQS).
- **Why:** encryption at rest with no key management work.
- **Cost:** AWS-managed keys: free.

---

## 18. Delivery tools

| Tool | Function | Why |
|---|---|---|
| **Terraform** (`infra/`) | Defines all **104 resources** in code; `plan` → `apply` → `destroy`; state in S3; `demo.tfvars` switches the demo extras | Repeatable, reviewable, easy to clean up. Clicking in the console can't be repeated reliably |
| **GitHub Actions** (`.github/workflows/deploy.yml`) | test → build → deploy on every push to `main` (section 9) | Code is already on GitHub; OIDC means no stored AWS keys |
| **AWS SDK for JavaScript v3** | `client-s3` + presigner (covers), `client-secrets-manager` (DB secret), `client-sqs` (email queue), `client-ses` (in the Lambda) | Each client loads only when its feature is configured, so the same code runs on a laptop, in CI and on AWS |
| **pause.ps1 / resume.ps1** | Scale servers to 0, remove NATs and stop RDS overnight; bring everything back (`-Demo` for the extras) | Cost control without losing data |

---

## 19. Services considered but not used

| Service | Why not |
|---|---|
| Route 53 + ACM | Need a registered domain; CloudFront's default certificate gives HTTPS. Adding a domain later needs no code change |
| RDS read replica | Built and supported, but the Free plan refused it (`InstanceQuotaExceeded`) |
| ECS / Fargate | Containers add setup without benefit at this size |
| EKS | ≈ $73/month control plane and much more complexity |
| DynamoDB | No joins or simple row locking for the waitlist logic |
| Aurora Serverless v2 | Possible future upgrade; more expensive at this size |
| Cognito | Optional in the proposal; our own bcrypt + JWT sign-in is simpler for our two roles |
| CodePipeline | GitHub Actions does the same job and the repo is on GitHub |
| X-Ray | CloudWatch logs and metrics were enough for this scope |

---

# Part C: Cost

## 20. Cost summary

Approximate on-demand prices for ap-south-1 (USD per day):

| Item | Everyday setup | Demo period | Paused overnight |
|---|---|---|---|
| NAT Gateway | ~$1.30 (1 NAT) | ~$2.60 (2 NATs) | $0 (removed) |
| Application Load Balancer | ~$0.60 | ~$0.60 | ~$0.60 |
| EC2 2 × t3.micro | ~$0.60 | ~$0.60 | $0 (scaled to 0) |
| RDS db.t4g.micro | ~$0.40 | ~$0.80 (Multi-AZ) | storage only |
| ElastiCache cache.t4g.micro | — | ~$0.40 | — |
| Interface endpoints (4 × 2 AZs) | — | ~$2.00 | — |
| WAF | ~$0.30 | ~$0.30 | ~$0.30 |
| CloudFront, S3, SQS, SES, Lambda, EventBridge, SNS, CloudWatch, Secrets Manager | ~$0.15 | ~$0.20 | ~$0.10 |
| **Total** | **≈ $3/day** | **≈ $7–8/day** | **≈ $1/day** |

**Key points:**
- The **servers are not the big cost**. NAT Gateways, interface endpoints and the Multi-AZ standby are charged **by the hour even when idle**, so they sit behind the demo switch.
- Serverless services (Lambda, SQS, SES, EventBridge, SNS) cost almost nothing at our usage.
- Cost controls:
  - the **USD 50/month budget alert**
  - `demo.tfvars` turns the extras on only for assessment
  - `pause.ps1` overnight
  - Graviton (arm64/t4g) for Lambda, RDS and ElastiCache
  - the free S3 gateway endpoint
- The project stayed **under the USD 50/month** budget.
