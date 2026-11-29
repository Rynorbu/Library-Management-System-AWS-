# AWS services used in the CST Library Reservation System

This file explains **every AWS service** in the project: what it is, **why** we chose it, **how it is configured** here, what it **connects to**, its **security**, the **alternatives** we considered, **where** it lives in the code, which **screenshots** prove it (`steps.md` SS-numbers), and its approximate **cost**.

- **Region:** ap-south-1 (Mumbai). Chosen because it measured the lowest latency from Bhutan and offers every service below.
- **Built with:** Terraform (`infra/`). The application uses the **AWS SDK for JavaScript v3** (`server/src/services/`, `lambda/`).
- **Costs** are approximate on-demand prices for ap-south-1. Confirm them in the AWS Pricing Calculator.

---

## Contents

1. [Summary table](#1-summary-table)
2. [How the services work together (one reservation)](#2-how-the-services-work-together-one-reservation)
3. [Networking](#3-networking): VPC, subnets and route tables, Internet Gateway, NAT Gateway, VPC endpoints, security groups
4. [Compute](#4-compute): Elastic Beanstalk, EC2, EC2 Auto Scaling, Application Load Balancer, Lambda
5. [Data](#5-data): RDS for PostgreSQL, ElastiCache, S3, Secrets Manager
6. [Messaging and scheduling](#6-messaging-and-scheduling): SQS, SES, EventBridge Scheduler
7. [Edge and protection](#7-edge-and-protection): CloudFront, WAF
8. [Monitoring and operations](#8-monitoring-and-operations): CloudWatch, SNS, Budgets and Cost Explorer, Tag Editor
9. [Security and identity](#9-security-and-identity): IAM, STS, KMS (implicit)
10. [Delivery tools](#10-delivery-tools-not-aws-services-but-part-of-the-architecture): Terraform, GitHub Actions
11. [Services considered but not used](#11-services-considered-but-not-used)
12. [Cost summary](#12-cost-summary)

---

## 1. Summary table

| # | Service | Category | Purpose in this project | Always on / demo week |
|---|---|---|---|---|
| 1 | **Amazon VPC** | Networking | Private network across 2 AZs with public, app and DB tiers | Always |
| 2 | **Internet Gateway** | Networking | Lets the public load balancer receive traffic from CloudFront | Always |
| 3 | **NAT Gateway** | Networking | Outbound-only internet for the private app servers | 1 always, 2nd in demo week |
| 4 | **VPC endpoints** (S3 gateway, interface/PrivateLink) | Networking | Private access to S3, Secrets Manager, SQS and CloudWatch without the internet | S3 always, interface demo week |
| 5 | **Security groups** | Networking / security | Firewall per tier: CloudFront → ALB → app → DB/cache | Always |
| 6 | **AWS Elastic Beanstalk** | Compute | Runs and deploys the Node.js app (provisioning, health, rolling deploys, updates) | Always |
| 7 | **Amazon EC2** | Compute | The 2–4 virtual servers running the Express app | Always |
| 8 | **EC2 Auto Scaling** | Compute | Keeps 2–4 instances across 2 AZs and replaces failed ones | Always |
| 9 | **Application Load Balancer** | Networking | Spreads requests across healthy instances, health checks | Always |
| 10 | **AWS Lambda** | Compute (serverless) | Email sender (SQS → SES) and the daily reminder job | Always |
| 11 | **Amazon RDS for PostgreSQL** | Database | Books, users, reservations, loans, waitlist; row locking | Always (Multi-AZ + replica in demo week) |
| 12 | **Amazon ElastiCache (Valkey)** | Database / cache | Caches catalogue pages to reduce database load | Demo week |
| 13 | **Amazon S3** | Storage | Book covers, load-balancer logs, deploy bundles, Terraform state | Always |
| 14 | **AWS Secrets Manager** | Security | Stores the database credentials; the app reads them at start-up | Always |
| 15 | **Amazon SQS** | Messaging | Queue of emails to send, plus a dead-letter queue for failures | Always |
| 16 | **Amazon SES** | Messaging | Sends the actual emails to students | Always |
| 17 | **Amazon EventBridge Scheduler** | Scheduling | Runs the reminders Lambda every day at 08:00 Bhutan time | Always |
| 18 | **Amazon CloudFront** | Content delivery | HTTPS entry point, edge cache for static files, hides the ALB | Always |
| 19 | **AWS WAF** | Security | Blocks common attacks, SQL injection, floods and the internal API | Always |
| 20 | **Amazon CloudWatch** | Monitoring | Logs, metrics, 7 alarms, dashboard, Logs Insights | Always |
| 21 | **Amazon SNS** | Messaging | Emails the alarms to the project owner | Always |
| 22 | **AWS IAM** (+ STS) | Security | Least-privilege roles, GitHub OIDC (no stored keys), IAM user with MFA | Always |
| 23 | **AWS Budgets / Cost Explorer** | Cost management | Monthly cost alert and cost reporting | Always |
| 24 | **AWS KMS** (implicit) | Security | AWS-managed keys behind RDS, Secrets Manager and ElastiCache encryption | Always |
| 25 | **Resource Groups & Tag Editor** | Management | Finds every resource tagged `Project = cst-library` (cost and clean-up) | Always |

**Total: 20+ distinct AWS services** (the proposal promised "more than 15").

---

## 2. How the services work together (one reservation)

| Step | What happens | Services |
|---|---|---|
| 1 | A student opens `https://dxxxx.cloudfront.net` | CloudFront |
| 2 | WAF checks the request (attacks, SQL injection, rate limit) | WAF |
| 3 | CloudFront serves `/assets/*` from the edge cache; pages and `/api/*` go to the load balancer | CloudFront → Internet Gateway → ALB |
| 4 | The ALB picks a healthy server in AZ-A or AZ-B | ALB, EC2, Auto Scaling, Elastic Beanstalk |
| 5 | The app reads catalogue data from the cache, or from the read replica | ElastiCache, RDS read replica |
| 6 | Reserve: `BEGIN; SELECT … FOR UPDATE; INSERT reservation + email row; COMMIT` on the primary database | RDS (Multi-AZ) |
| 7 | After COMMIT the app puts an email message on the queue and answers the student immediately | SQS (through a VPC endpoint) |
| 8 | SQS triggers the notifier Lambda, which sends the email | Lambda → SES → student inbox |
| 9 | If sending fails 3 times, the message moves to the dead-letter queue, and an alarm emails the owner | SQS DLQ → CloudWatch alarm → SNS |
| 10 | The Lambda reports "sent" back to the app, shown in the librarian's Email log | Lambda → CloudFront → app |
| 11 | Every day at 08:00, the scheduler runs the reminders job | EventBridge Scheduler → Lambda → app |
| 12 | Book covers are uploaded to S3 and shown with 1-hour presigned links | S3 (gateway endpoint) |
| — | At start-up each server reads the DB password | Secrets Manager |
| — | Logs, metrics and alarms for everything | CloudWatch, SNS |
| — | New code: GitHub Actions signs in with OIDC and deploys a rolling update | IAM/STS, S3, Elastic Beanstalk |

---

## 3. Networking

### 3.1 Amazon VPC (Virtual Private Cloud)

**What it is:** a private, isolated network inside AWS, where you choose the IP range, the subnets and the routing.

**Why we use it:** the database and app servers must never be reachable from the internet. A custom VPC lets us put only the load balancer in public subnets and keep everything else private. Using **two Availability Zones** (two separate data centres) means the system survives the loss of one.

**How it is configured:**
| Item | Value |
|---|---|
| CIDR | `10.0.0.0/16` |
| AZs | `ap-south-1a` (AZ-A), `ap-south-1b` (AZ-B) |
| Public subnets | `public-a` 10.0.0.0/19, `public-b` 10.0.32.0/19: ALB, NAT |
| Private app subnets | `private-app-a` 10.0.64.0/19, `private-app-b` 10.0.96.0/19: EC2, ElastiCache, interface endpoints |
| Private DB subnets | `private-db-a` 10.0.128.0/19, `private-db-b` 10.0.160.0/19: RDS |
| Subnet size | /19 = 8,192 addresses, **8,187 usable** (AWS reserves 5 per subnet) |
| Route tables | public → Internet Gateway; private-app-a/b → NAT + S3 endpoint; DB → local only (no internet) |
| DNS | hostnames and resolution on (needed for endpoints and RDS names) |

**Security:** three tiers. The DB subnets have **no route to the internet at all**. Instances get **no public IP**.
**Alternatives:** the default VPC has only public subnets, so it was rejected for security.
**Where:** `infra/network.tf`
**Evidence:** SS-12 (resource map), SS-13 (subnets), SS-14 (route table), SS-31 (no public IP)
**Cost:** the VPC itself is free.

### 3.2 Internet Gateway (IGW)

**What it is:** the VPC's door to the internet.
**Why:** the public load balancer must receive traffic from CloudFront, and the NAT Gateway needs it to reach the internet.
**Config:** one IGW attached to the VPC. The public route table sends `0.0.0.0/0` to it.
**Security:** only the public subnets use it. The ALB security group allows only CloudFront.
**Where:** `infra/network.tf` · **Evidence:** SS-12 · **Cost:** free.

### 3.3 NAT Gateway (+ Elastic IP)

**What it is:** a managed device that lets private servers make **outbound** connections (downloads, AWS APIs) while blocking all **inbound** connections from the internet.
**Why:** the Beanstalk servers are private but must download npm packages, talk to the Beanstalk service and call SES.
**Config:** `library-nat-a` in `public-a` with an Elastic IP. In demo week, **`library-nat-b`** in `public-b`, so each AZ has its own exit (removes a single point of failure). Without it, AZ-B routes through NAT-A.
**Security:** outbound only, so nothing on the internet can start a connection to the servers.
**Alternatives:** NAT instances (cheaper, but you patch and scale them yourself). Public IPs on the servers (rejected: it exposes them).
**Where:** `infra/network.tf` (`enable_second_nat`) · **Evidence:** SS-12, SS-14, SS-74d
**Cost:** the biggest fixed cost: **~$1.3/day per NAT** + data processing.

### 3.4 VPC endpoints (S3 gateway endpoint + interface endpoints / AWS PrivateLink)

**What they are:** private connections from the VPC to AWS services, so traffic doesn't go out through the NAT and the internet.
**Why:** better security (AWS API traffic stays inside AWS's network), lower latency and lower NAT data cost.
**Config:**
| Endpoint | Type | Used for | When |
|---|---|---|---|
| `com.amazonaws.ap-south-1.s3` | **Gateway** (free) | book cover uploads/downloads, bundle downloads | always |
| `…secretsmanager` | Interface | reading the DB secret at start-up | demo week |
| `…sqs` | Interface | publishing email messages | demo week |
| `…logs` | Interface | streaming logs to CloudWatch | demo week |
| `…monitoring` | Interface | CloudWatch metrics | demo week |

Interface endpoints sit in both app subnets, with **private DNS** on (the SDK uses them automatically) and the security group `library-endpoints` (443 from the app only).
**Note:** the NAT is still needed for the Beanstalk agent, npm and SES.
**Where:** `infra/network.tf` (`enable_interface_endpoints`) · **Evidence:** SS-14, SS-74c
**Cost:** gateway endpoint free. Interface endpoints **~$0.25/day each per AZ** (≈ $2/day for 4 × 2).

### 3.5 Security groups (+ CloudFront managed prefix list)

**What they are:** stateful firewalls attached to resources. They allow only the traffic you list.
**Why:** each tier may only be reached by the tier in front of it (**defence in depth**).
**Config:**
| Group (display name) | Inbound rule | Attached to |
|---|---|---|
| `library-alb` (sg-alb) | TCP 80 from **`com.amazonaws.global.cloudfront.origin-facing`** prefix list only | load balancer |
| `library-app` (sg-app) | TCP 8080 from `library-alb` | EC2 instances |
| `library-db` (sg-db) | TCP 5432 from `library-app` | RDS + replica |
| `library-cache` (sg-cache) | TCP 6379 from `library-app` | ElastiCache |
| `library-endpoints` (sg-endpoints) | TCP 443 from `library-app` | interface endpoints |

**Security result:** the load balancer can't be reached directly (proved by SS-72), and the database accepts connections only from the app servers.
**Where:** `infra/security_groups.tf` · **Evidence:** SS-15, SS-16, SS-17, SS-72 · **Cost:** free.

---

## 4. Compute

### 4.1 AWS Elastic Beanstalk

**What it is:** a managed platform (PaaS). You upload the code; it creates and manages the EC2 instances, Auto Scaling group, load balancer, health monitoring and deployments.
**Why:** the proposal's core service. It gives load balancing, scaling, rolling deployments and health checks with far less setup than building them by hand. We still control the VPC, load balancer security and IAM ourselves.
**Config (`cst-library` / `cst-library-prod`):**
| Setting | Value | Purpose |
|---|---|---|
| Platform | **Node.js 22 on Amazon Linux 2023** | Node 20 is end-of-life |
| Environment type | Load balanced, **Application Load Balancer** | high availability |
| Instances | `t3.micro`, **min 2 / max 4**, private app subnets, no public IP, **IMDSv2 only**, gp3 | security + availability |
| Scaling | CPU > 70 % add, < 25 % remove | scalability |
| Health check | `/api/health` on port 8080 (also checks the database) | only healthy servers get traffic |
| Deployment | **Rolling with additional batch**, batch 1 | zero downtime, auto rollback on failure |
| Managed platform updates | on, weekly, minor + patch | OS/Node patched automatically ("no servers to patch") |
| Health reporting | **Enhanced** | detailed health per instance |
| Logs | streamed to CloudWatch, 14 days | troubleshooting |
| ALB access logs | to S3 `library-logs-…/alb` | audit + traffic analysis |
| Environment properties | `DB_SECRET_ARN`, `SQS_QUEUE_URL`, `S3_BUCKET`, `APP_URL`, `REDIS_URL`, `DATABASE_READ_URL`, … | each AWS feature switched on by config, so the same code also runs on a laptop |

Also in the code: `server/.ebextensions/01-environment.config`. Graceful shutdown on SIGTERM (`server/src/index.js`) so rolling deploys don't drop requests.
**Alternatives:** **ECS/Fargate** (more setup: containers, task definitions); **EKS** (control plane ≈ $73/month, too complex for this size); **Lambda + API Gateway** (would need a rewrite for DB transactions and pooling). The proposal chose Beanstalk for simplicity and cost.
**Where:** `infra/beanstalk.tf`, `server/.ebextensions/`, `.github/workflows/deploy.yml` · **Evidence:** SS-26–SS-30, SS-69
**Cost:** Beanstalk itself is free. You pay for the EC2 instances and the ALB.

### 4.2 Amazon EC2 (Elastic Compute Cloud)

**What it is:** virtual servers.
**Why:** they run the Express API and serve the React app. Beanstalk creates and manages them.
**Config:** `t3.micro` (2 vCPU burst, 1 GiB), Amazon Linux 2023, instance profile `library-ec2-role`, security group `library-app`, private subnets, IMDSv2 only, no SSH key.
**Security:** no public IP, no SSH, least-privilege role, OS patched by managed updates.
**Where:** `infra/beanstalk.tf` · **Evidence:** SS-27, SS-31, SS-75a
**Cost:** ~$0.3/day per instance (2 normally).

### 4.3 Amazon EC2 Auto Scaling

**What it is:** keeps a group of EC2 instances at the right size, and replaces unhealthy ones.
**Why:** **availability** (an instance in each AZ; replacement if one dies) and **scalability** (adds instances at start-of-semester peaks).
**Config:** min 2, max 4, across both AZs. Scale on average CPU (70 % / 25 %). Managed by Beanstalk.
**Proof:** failure test N-1. One instance is terminated, the site keeps answering 200, and Auto Scaling launches a replacement (SS-75a, SS-75b).
**Where:** `infra/beanstalk.tf` · **Cost:** free (you pay for the instances).

### 4.4 Elastic Load Balancing: Application Load Balancer (ALB)

**What it is:** a layer-7 (HTTP) load balancer.
**Why:** one entry point that spreads requests over the healthy instances in both AZs, and removes unhealthy ones automatically.
**Config:** internet-facing in `public-a` + `public-b`. Listener HTTP 80 (users get HTTPS from CloudFront). Target port 8080. Health check `/api/health` (200). Security group `library-alb` (CloudFront only). Access logs to S3. The app trusts the 2 proxies (CloudFront + ALB) to read the real client IP (`app.set('trust proxy', 2)`).
**Alternatives:** Network Load Balancer (layer 4, no HTTP health checks by path); Classic LB (legacy).
**Where:** `infra/beanstalk.tf`, `infra/security_groups.tf` · **Evidence:** SS-17, SS-30
**Cost:** ~$0.6/day + LCU usage.

### 4.5 AWS Lambda

**What it is:** serverless functions. Code runs only when triggered, and you pay per request and per millisecond.
**Why:** sending emails and running a daily job are short, event-driven tasks. Lambda scales automatically, costs almost nothing, and keeps that work off the web servers.
**Functions:**
| Function | Trigger | What it does | Config |
|---|---|---|---|
| **`library-notifier`** (`lambda/notifier/index.mjs`) | **SQS** `library-notifications`, batch 10, **ReportBatchItemFailures** | sends each email via **SES**, logs `email_sent`/`email_failed` as JSON, reports `sent`/`failed` back to the app's `/api/internal/notifications/:id/status` | Node.js 22, arm64, 30 s, 256 MB, role `library-notifier-role` |
| **`library-daily-reminders`** (`lambda/reminders/index.mjs`) | **EventBridge Scheduler**, daily 08:00 Asia/Thimphu | calls the app's `/api/internal/jobs/daily`: expires uncollected holds, promotes the waitlist, queues pickup/due/overdue reminders | Node.js 22, arm64, 30 s, 128 MB, role `library-reminders-role` |

**Design points:**
- **Partial batch failures:** only failed messages are retried, not the whole batch.
- **Outside the VPC:** they call SES and the app's public HTTPS URL, so they need no NAT or database credentials. The business logic stays in one place (the app).
- **Shared secret** `X-Internal-Token` protects the internal API, and WAF also blocks requests without the header.

**Where:** `infra/lambda.tf`, `lambda/` · **Evidence:** SS-32, SS-33, SS-45
**Cost:** within the free tier for this usage (≈ $0).

---

## 5. Data

### 5.1 Amazon RDS for PostgreSQL

**What it is:** a managed relational database (AWS handles backups, patching and failover).
**Why PostgreSQL:** the data is relational (users, books, reservations, loans) with foreign keys, and the most important requirement is **"two students cannot take the last copy"**. PostgreSQL row locking does exactly this:
```sql
BEGIN;
SELECT * FROM books WHERE id = $1 FOR UPDATE;   -- lock the book row
-- reserve a copy, or add to the waitlist (FIFO by created_at)
INSERT INTO notifications (...);                -- email "outbox" row in the SAME transaction
COMMIT;
```
Proved by the race test: 30 simultaneous requests → **1 reserved, 29 waitlisted in order** (SS-62).
**Config:**
| Setting | Value |
|---|---|
| Instance | `library-db`, PostgreSQL 16, **db.t4g.micro**, 20 GiB gp3 |
| Network | private DB subnets, `library-db` security group, **not publicly accessible** |
| Encryption | at rest (KMS), in transit (TLS, `DB_SSL=true`) |
| Backups | automated, 7 days |
| **Multi-AZ** (demo week) | synchronous **standby in AZ-B** with **automatic failover** (measured in failure test N-2) |
| **Read replica** (demo week) | `library-db-replica` in AZ-B, asynchronous, used for catalogue browsing (`readQuery()` in `server/src/db/index.js`) |
| Schema | `server/src/db/schema.sql`. Migrations run at start-up behind an **advisory lock**, so several instances can start safely. |

**Alternatives:** **DynamoDB** (no joins; the waitlist/last-copy logic would need complex conditional writes, so it was rejected); **Aurora Serverless v2** (future scale option); MySQL (the proposal said "MySQL / PostgreSQL"; PostgreSQL was chosen for its row locking, JSONB and partial indexes).
**Where:** `infra/database.tf`, `server/src/db/`, `server/src/services/reservationService.js` · **Evidence:** SS-18, SS-19, SS-62, SS-74a, SS-75c, SS-75d
**Cost:** ~$0.4/day single-AZ; Multi-AZ doubles it; replica +$0.4/day.

### 5.2 Amazon ElastiCache (Valkey, Redis-compatible)

**What it is:** a managed in-memory cache.
**Why:** catalogue searches are read far more often than they change. Caching them reduces database load and speeds up pages.
**Config:** `library-cache`, **Valkey 8.0**, `cache.t4g.micro`, 1 node in the app subnets, **TLS in transit** (`rediss://`), encrypted at rest, security group `library-cache`. The app uses the `redis` client (`server/src/services/cache.js`). The cache key contains a **version number**, so any change to a book bumps the version and invalidates every cached page at once.
**Resilience:** if the cache is down, the app **falls back to an in-memory cache**, so the cache is not a hard dependency (a design decision, not a single point of failure).
**Alternatives:** no cache (fine at low load); MemoryDB (durable, more expensive); DAX (DynamoDB only).
**Where:** `infra/database.tf` (`enable_elasticache`) · **Evidence:** SS-74b, SS-74e (System card shows "redis")
**Cost:** ~$0.4/day (demo week only).

### 5.3 Amazon S3 (Simple Storage Service)

**What it is:** object storage.
**Buckets in this project:**
| Bucket | Purpose | Config |
|---|---|---|
| `library-covers-<account>` | **book cover images** uploaded by librarians | private (Block Public Access), SSE-S3; the app uploads with `PutObject` and shows covers with **1-hour presigned URLs** (`server/src/services/storage.js`) |
| `library-logs-<account>` | **ALB access logs** | bucket policy for the regional ELB log-delivery account; **lifecycle: Glacier after 30 days, delete after 365** (cheaper storage classes, as in the proposal) |
| `library-artifacts-<account>` | **deployment bundles** (`library-app.zip`) | written by Terraform and GitHub Actions, read by Elastic Beanstalk |
| `cst-library-tfstate-<account>` | **Terraform state** | versioned, encrypted, public access blocked, native S3 state locking |

All buckets: Block Public Access on, BucketOwnerEnforced, SSE-S3 encryption.
**Why presigned URLs:** covers stay private, but the browser downloads them **directly from S3** without loading the app servers. Each link expires after an hour.
**Where:** `infra/storage.tf`, `infra/bootstrap/main.tf` · **Evidence:** SS-21, SS-22, SS-57, SS-72b
**Cost:** a few cents per month.

### 5.4 AWS Secrets Manager

**What it is:** a service to store and retrieve secrets securely.
**Why:** the database password must never be in the code, Git or plain configuration.
**Config:** secret **`library/db`** containing `{ username, password, host, port, dbname }`. The password is a 32-character random value generated by Terraform. At start-up the app calls `GetSecretValue` (`server/src/services/secrets.js`, SDK `@aws-sdk/client-secrets-manager`), through the interface endpoint in demo week. Only `library-ec2-role` may read it.
**Rotation:** not enabled for the project. The app reads the secret once at start-up; future work: rotate it and re-read on authentication failure (improvement C1).
**Where:** `infra/database.tf` · **Evidence:** SS-20
**Cost:** $0.40/month per secret.

---

## 6. Messaging and scheduling

### 6.1 Amazon SQS (Simple Queue Service)

**What it is:** a managed message queue.
**Why:** sending email is slow and can fail. The app writes the email to an **outbox** row in the same transaction as the reservation, then publishes it to SQS **after COMMIT** and answers the student immediately. The email can never be lost, and it is never sent for a change that was rolled back (the **transactional outbox pattern**, `server/src/services/notificationService.js`).
**Config:**
| Queue | Settings |
|---|---|
| `library-notifications` | Standard, visibility timeout **180 s** (6 × the Lambda timeout), encrypted (SSE-SQS), redrive to the DLQ after **3** receives |
| `library-notifications-dlq` | **dead-letter queue**, 14-day retention, CloudWatch alarm when ≥ 1 message |

**Proof:** I-17/I-18. Unverified addresses fail 3 times → DLQ → alarm → email (SS-63, SS-64).
**Alternatives:** sending directly from the app (slow requests, lost emails if SES fails); SNS (no retries/queue semantics for this); EventBridge (more for routing events).
**Where:** `infra/messaging.tf` · **Evidence:** SS-23, SS-24, SS-63
**Cost:** first 1 million requests per month free.

### 6.2 Amazon SES (Simple Email Service)

**What it is:** an email-sending service.
**Why:** students get confirmations, "book now available", and pickup/due/overdue reminders by email.
**Config:** verified sender identity and verified recipient identities (Terraform `aws_sesv2_email_identity`). The notifier Lambda calls `SendEmail` with text + HTML bodies and a `type` tag.
**Sandbox:** new accounts can only send **to verified addresses**, so the demo uses verified Gmail `+` aliases, and production access was requested (the proposal's top risk and its mitigation).
**Alternatives:** Amazon Pinpoint (marketing campaigns); a third-party SMTP service (outside AWS).
**Where:** `infra/messaging.tf`, `lambda/notifier/index.mjs`, `server/src/services/emailTemplates.js` · **Evidence:** SS-08, SS-44, SS-54
**Cost:** $0.10 per 1,000 emails (free from Lambda within the free tier).

### 6.3 Amazon EventBridge Scheduler

**What it is:** a serverless scheduler (cron in the cloud).
**Why:** reminders and hold expiry must run every day, without a server running a cron job.
**Config:** schedule **`library-daily`**, `cron(0 8 * * ? *)` in time zone **Asia/Thimphu** (08:00 Bhutan time), target `library-daily-reminders`, 2 retries, role `library-scheduler-role` (may only invoke that one function).
**Alternatives:** EventBridge rules (UTC only, no time-zone support); a cron job on EC2 (runs on every instance, and stops if the server stops).
**Where:** `infra/lambda.tf` · **Evidence:** SS-34, SS-60
**Cost:** 14 million invocations per month free (≈ $0).

---

## 7. Edge and protection

### 7.1 Amazon CloudFront

**What it is:** AWS's content delivery network, with edge locations close to users (including in India).
**Why:**
1. **HTTPS without buying a domain:** the default certificate on `https://dxxxx.cloudfront.net`.
2. **Speed:** the React build files (`/assets/*`, hashed names) are cached at the edge near Bhutan.
3. **Protection:** the only public entry point. The ALB accepts only CloudFront, and WAF is attached here.

**Config:**
| Setting | Value |
|---|---|
| Origin | the Beanstalk domain `<prefix>.ap-south-1.elasticbeanstalk.com`, HTTP 80 (inside AWS) |
| Default behaviour (pages, `/api/*`) | **CachingDisabled**, origin request policy **AllViewer** (forwards the login token), all HTTP methods, redirect HTTP → HTTPS |
| `/assets/*` | **CachingOptimized** (long edge cache) |
| Other | HTTP/2 + HTTP/3, IPv6, price class 200 (includes India), WAF attached |

**Design note:** the origin is the *predictable* Beanstalk name, so CloudFront and Beanstalk don't depend on each other in Terraform, and the app can receive `APP_URL = the CloudFront URL`.
**Where:** `infra/cdn.tf` · **Evidence:** SS-09, SS-35, SS-36
**Cost:** first 1 TB and 10 million requests per month free (≈ $0 here).

### 7.2 AWS WAF (Web Application Firewall)

**What it is:** a firewall for HTTP requests, with managed rule sets.
**Why:** blocks common web attacks before they reach the VPC.
**Config:** web ACL **`library-cdn`** (scope CloudFront, created in us-east-1 as AWS requires), 4 rules:
| Priority | Rule | Action |
|---|---|---|
| 0 | `block-internal-without-token`: path starts with `/api/internal/` **and** no `x-internal-token` header | Block (SS-72: 403) |
| 1 | `rate-limit-per-ip`: more than 3,000 requests in 5 minutes from one IP (generous, because a campus shares one IP) | Block |
| 2 | `AWSManagedRulesCommonRuleSet` (OWASP-style: XSS, bad inputs, …). The body-size rule is set to **count**, so cover uploads > 8 KB still work. | Block |
| 3 | `AWSManagedRulesSQLiRuleSet`: SQL injection | Block |

**Where:** `infra/cdn.tf` · **Evidence:** SS-37, SS-72
**Cost:** ~$5/month per web ACL + $1 per rule + $0.60 per million requests (≈ $0.3/day).

---

## 8. Monitoring and operations

### 8.1 Amazon CloudWatch

**What it is:** AWS's monitoring service: logs, metrics, alarms, dashboards and log queries.
**How we use it:**
| Feature | In this project |
|---|---|
| **Logs** | Beanstalk instance logs (14 days), both Lambda log groups (14 days, JSON lines such as `email_sent`) |
| **Metrics** | ALB requests/5xx/response time, EC2 CPU, RDS CPU/connections/storage, SQS, Lambda |
| **Alarms (7)** | `library-unhealthy-hosts`, `library-alb-5xx`, `library-ec2-cpu`, `library-rds-cpu`, `library-rds-storage`, **`library-email-dlq`**, `library-lambda-errors`. All notify SNS on ALARM and OK. |
| **Dashboard** | `cst-library`: 6 widgets (requests, latency p90, CPU, DB connections, email queue + DLQ, Lambda) |
| **Logs Insights** | query reservations per 5 minutes from the app logs |

**Where:** `infra/monitoring.tf`, `infra/lambda.tf` · **Evidence:** SS-39, SS-45, SS-63, SS-70, SS-71
**Cost:** alarms $0.10 each/month, dashboard $3/month, logs a few cents.

### 8.2 Amazon SNS (Simple Notification Service)

**What it is:** a pub/sub messaging service that can deliver to email, SMS, Lambda and more.
**Why:** turns CloudWatch alarms into **emails** to the project owner, so failures are found fast.
**Config:** topic **`library-alerts`** with an email subscription (it must be confirmed by clicking the link).
**Where:** `infra/monitoring.tf` · **Evidence:** SS-38, SS-64
**Cost:** first 1,000 emails per month free.

### 8.3 AWS Budgets and Cost Explorer (Billing)

**What they are:** Budgets sends alerts when spending passes a limit. Cost Explorer shows cost over time by service or tag.
**Why:** the project runs in a friend's account, so cost control is a real requirement (a proposal risk: "cost overrun").
**Config:** budget **`cst-library-monthly`** (e.g. $50), filtered to the tag `Project = cst-library`. Alerts at **80 % actual** and **100 % forecast** to the owner's email. Cost Explorer filtered by the same tag for the report. (IAM users need billing access activated by the root user.)
**Other cost decisions:** one NAT normally; demo-week features behind `demo.tfvars`; pause with `terraform destroy`; arm64 Lambdas; Graviton (t4g) database and cache.
**Where:** `infra/monitoring.tf` · **Evidence:** SS-40, SS-76
**Cost:** the first 2 budgets are free.

### 8.4 Resource Groups and Tag Editor (tagging)

**What it is:** finds resources across all regions by tag.
**Why:** every resource gets `Project = cst-library` and `ManagedBy = terraform` (Terraform `default_tags`). That allows cost reporting per project, and proves at the end that nothing is left behind in the friend's account.
**Evidence:** SS-41, SS-78 · **Cost:** free.

---

## 9. Security and identity

### 9.1 AWS IAM (Identity and Access Management) + AWS STS

**What it is:** controls **who** can do **what** in the account. STS issues temporary credentials.
**How we use it:**
| Identity | Type | Permissions (least privilege) |
|---|---|---|
| Your IAM user | user + **MFA** | builds the project (root is never used) |
| **`library-ec2-role`** (+ instance profile) | role for EC2 | `AWSElasticBeanstalkWebTier` + inline: read **one secret**, send to **one queue**, read/write **`covers/*`** only, read bundles |
| `library-eb-service-role` | role for Elastic Beanstalk | enhanced health + managed updates |
| `library-notifier-role` | role for Lambda | read the SQS queue, write logs, `ses:SendEmail` |
| `library-reminders-role` | role for Lambda | write logs only |
| `library-scheduler-role` | role for EventBridge Scheduler | invoke **only** the reminders Lambda |
| **GitHub OIDC provider** + **`github-actions-library-deploy`** | web-identity role | GitHub Actions gets **temporary STS credentials** (`AssumeRoleWithWebIdentity`) only for **this repository** in the **`production`** environment. It may only deploy Beanstalk versions, write to the artifacts bucket and update the two Lambdas. **No AWS keys are stored in GitHub.** |

The application code contains **no access keys**: the AWS SDK picks up the role's temporary credentials from the instance (IMDSv2) or the Lambda environment automatically.
**Where:** `infra/iam.tf`, `infra/cicd.tf` · **Evidence:** SS-02, SS-25, SS-67
**Cost:** free.

### 9.2 AWS KMS (Key Management Service, used implicitly)

**What it is:** manages encryption keys.
**In this project:** AWS-managed keys encrypt **RDS storage** (`aws/rds`), **Secrets Manager** (`aws/secretsmanager`) and **ElastiCache at rest**. S3 and SQS use their own service-managed encryption (SSE-S3, SSE-SQS). No customer-managed keys, so no extra cost.
**Evidence:** SS-19 (Encryption: Enabled), SS-20.

---

## 10. Delivery tools (not AWS services, but part of the architecture)

| Tool | Role |
|---|---|
| **Terraform** (`infra/`) | **Infrastructure as Code**: every resource above is defined in code, reviewed with `terraform plan`, built with `terraform apply` and removed with `terraform destroy`. State is in S3 (versioned, encrypted, locked). Demo-week scaling is a variable file (`demo.tfvars`). |
| **GitHub Actions** (`.github/workflows/deploy.yml`) | **CI/CD**: on every push to `main`: build → package → upload to S3 → new Beanstalk version → **manual approval** (`production`) → rolling deploy → smoke test `/api/health` → update both Lambdas. Signs in to AWS with **OIDC**. |
| **AWS SDK for JavaScript v3** | used in the app: `@aws-sdk/client-s3` + `s3-request-presigner` (covers), `client-secrets-manager` (DB secret), `client-sqs` (email queue), `client-ses` (in the notifier Lambda). Each client is loaded **only when its feature is configured**, so the same code runs locally without AWS. |

---

## 11. Services considered but not used

| Service | Why not |
|---|---|
| Amazon Route 53 + AWS Certificate Manager | Need a registered domain. CloudFront's default certificate gives HTTPS for free. Would be added for a real launch (`library.<domain>`). |
| Amazon ECS / Fargate | Containers add setup without benefit at this size; the proposal chose Elastic Beanstalk. |
| Amazon EKS | Control plane ≈ $73/month and much more complexity. |
| Amazon DynamoDB | No joins or easy row locking; the reservation and waitlist logic needs a relational database. |
| Amazon Aurora Serverless v2 | Possible future upgrade for scale; more expensive at this size. |
| Amazon Cognito | The app already has secure JWT + bcrypt auth; listed as future work. |
| AWS CodePipeline | GitHub Actions does the same job and the repo is on GitHub. |
| AWS X-Ray | Optional tracing; CloudWatch logs and metrics are enough for this scope. |

---

## 12. Cost summary (approx., ap-south-1)

| Item | Normal (per day) | Demo week (per day) |
|---|---|---|
| NAT Gateway | ~$1.30 | ~$2.60 (2 NATs) |
| Application Load Balancer | ~$0.60 | ~$0.60 |
| EC2 2 × t3.micro | ~$0.60 | ~$0.60 |
| RDS db.t4g.micro | ~$0.40 | ~$0.80 (Multi-AZ) + ~$0.40 (replica) |
| ElastiCache cache.t4g.micro | — | ~$0.40 |
| Interface endpoints (4 × 2 AZ) | — | ~$2.00 |
| WAF | ~$0.30 | ~$0.30 |
| CloudFront, S3, SQS, SES, Lambda, EventBridge, SNS, CloudWatch, Secrets Manager | ~$0.15 | ~$0.20 |
| **Total** | **≈ $3.3/day** | **≈ $8/day** |

Plan: build about 10 days before the demo, add the demo-week features 2–3 days before, and destroy on long breaks. Expected total **≈ $40–55**.
