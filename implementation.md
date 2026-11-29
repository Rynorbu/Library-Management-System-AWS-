# Implementation guide: build, test and document the project on AWS

**Project:** Cloud-Native Library Book Reservation System. **Region:** `ap-south-1` (Mumbai).
**Account:** a normal AWS account owned by a friend. You sign in as an **IAM user**. **Who:** you, working alone.
**Repo:** `Rynorbu/Library-Management-System-AWS-`

This is the step-by-step runbook for **Part B, AWS Implementation & Deployment (20 %)**. It also collects the evidence for **Part C (documentation and presentation)**.
Do the parts **in order**. Each step says **what to do**, **what to write down**, and which **📸 screenshot** to take (S01 → S57).
Read `improvement.md` for **why** the design is like this. `TEAM-README.md` is your **day-by-day plan and progress tracker**.

> ### ⚠️ You are working in someone else's account
> - **Your friend pays the bill.** Agree on a spending limit with them **before** Part 4. Set the budget alert (2.3), and pause (Part 16) on days you don't work.
> - **Touch only your own resources.** Name everything with the `library` / `cst-library` prefix, and add the tag **`Project = cst-library`** to every resource that allows tags. Never edit or delete anything you didn't create.
> - **Never share your password or access keys**, and turn on **MFA** for your IAM user (2.1).

> AWS changes console labels from time to time. If a button has a slightly different name, use the closest match.

---

## Contents

| Part | What | Rough time |
|---|---|---|
| [0](#part-0-screenshot-rules-read-first) | Screenshot rules | 10 min |
| [1](#part-1-prepare-the-code-on-your-laptop) | Prepare the code (and code fixes) | ½–1 day |
| [2](#part-2-your-iam-user-permissions-budget-region) | Your IAM user: MFA, permissions, budget, region | 30–60 min |
| [3](#part-3-https-and-the-domain-decision) | HTTPS and the domain decision | 5 min (or 1 h with a domain) |
| [4](#part-4-network-vpc-subnets-nat-security-groups) | VPC, subnets, NAT, security groups | 1 h |
| [5](#part-5-database-rds-postgresql--secrets-manager) | RDS PostgreSQL + Secrets Manager | 1 h |
| [6](#part-6-storage-s3-buckets) | S3 buckets | 30 min |
| [7](#part-7-messaging-ses-and-sqs) | SES + SQS | 30 min (+ SES approval) |
| [8](#part-8-iam-roles) | IAM roles | 30 min |
| [9](#part-9-the-application-on-elastic-beanstalk) | Elastic Beanstalk | 1–2 h |
| [10](#part-10-lambda-functions-and-eventbridge-scheduler) | Lambdas + EventBridge | 1 h |
| [11](#part-11-cloudfront-and-waf) | CloudFront + WAF | 1 h |
| [12](#part-12-cicd-pipeline-github-actions) | CI/CD pipeline | 1–2 h |
| [13](#part-13-monitoring-cloudwatch--sns) | CloudWatch + SNS | 1 h |
| [14](#part-14-high-availability-upgrades-demo-week) | High-availability upgrades (demo week) | 1 h |
| [15](#part-15-testing-and-evidence) | Testing and evidence | ½ day |
| [16](#part-16-pause-and-tear-down) | Pause and tear down | 30 min |
| [17](#part-17-diagrams-report-and-presentation) | Diagrams, report, presentation | 2–3 days |
| [A–D](#appendix-a-screenshot-checklist) | Checklist, record sheet, troubleshooting, permissions request | — |

**Cost (approx., ap-south-1):** the core stack (Parts 4–13) is about **$3/day**: NAT Gateway ~$1.3, load balancer ~$0.6, 2 EC2 ~$0.6, RDS ~$0.4. Part 14 adds about **$4–5/day**. Build the core about 10 days before the demo, do Part 14 only 2–3 days before, and pause on idle days. Expect roughly **$40–55 in total** (check it in the AWS Pricing Calculator and agree it with your friend). New accounts may have Free Tier credits: see **Billing → Credits / Free Tier**.

---

## Part 0: Screenshot rules (read first)

1. **Save to** `docs/screenshots/`, named with the number from this guide: `S16-eb-health-ok.png`.
2. **Tool:** Windows **Win + Shift + S** → *Window* or *Rectangle* → save as PNG.
3. **Every screenshot must show:**
   - the **region** (top-right) and the **page title / service name**
   - the **status that proves the point** (*Available*, *Ok*, *Healthy*, *Verified*, *Sent*, a green tick)
   - for the web app: the **address bar** (proves it is the AWS URL, not localhost)
   - a **date/time** where possible (events, logs, graphs)
4. **Hide before saving** (Snipping Tool pen or Paint):
   - the **12-digit account ID** (top-right menu and inside ARNs). It's your friend's account.
   - your **IAM user name** if you prefer
   - **secret values**: `JWT_SECRET`, `INTERNAL_API_TOKEN`, passwords, access keys
   - **never** press "Retrieve secret value" in Secrets Manager while capturing
5. Use browser zoom 100 % and the same theme every time, with no unrelated tabs.
6. After each screenshot, add a caption line to `docs/screenshots/CAPTIONS.md`:
   `S16: Elastic Beanstalk environment cst-library-prod, health Ok, 2 instances in 2 AZs (2026-12-02)`
7. **Take extra screenshots.** After teardown you can't go back.

---

## Part 1: Prepare the code on your laptop

### 1.1 Tools
Node.js **22 LTS** (`node -v`), Git, Docker Desktop. Optional: **AWS CLI v2** and the **GitHub CLI** (`gh`).

### 1.2 Run it locally once
```bash
git pull
npm run setup
cp server/.env.example server/.env
npm run db:up
npm run dev                 # http://localhost:5173
npm run test:concurrency    # in a second terminal
```

### 1.3 Make the code fixes from `improvement.md` §4 **before** the first AWS deploy
Do at least the 🔴 and 🟠 items:

| Fix | What changes | Why now |
|---|---|---|
| **C1** secret rotation | `db/index.js`: `password` becomes an async function that reads Secrets Manager through a short cache, and a new `DB_READ_HOST` builds the replica pool from the same secret | Otherwise the app breaks when RDS rotates the password (every 7 days by default) |
| C2 outbox claim | `notificationService.js`: `retryPending()` uses `FOR UPDATE SKIP LOCKED` | No duplicate emails with 2+ instances |
| C3 RDS TLS | add the RDS CA bundle, `rejectUnauthorized: true` | Encryption in transit, verified |
| C4 tests | ESLint + API tests, `test` job in the workflow | *Code Quality* marks |
| C5 workflow | safe `--description`, Node 22, `needs: test` | The pipeline won't break on commit messages |
| C6 proxy | `app.set('trust proxy', 2)` (CloudFront → ALB) | Rate limiting per real user, not per CloudFront IP |

> If C1 is not finished when you deploy, use the workaround in 5.4 (rotation schedule = 365 days).
> Until Part 12 is set up, change the workflow trigger to `workflow_dispatch` only. Otherwise every push to `main` starts a deploy that fails.

### 1.4 Build the bundles
```bash
npm run package
```
This creates `build/library-app.zip` (Elastic Beanstalk), `build/lambda-notifier.zip` and `build/lambda-reminders.zip`.
The command below must print **nothing**:
```bash
grep "file:\.\." server/package.json
```

### 1.5 Generate two secrets
Run this **twice**, and keep the values in a password manager, **never in Git**:
```bash
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```
Value 1 = `JWT_SECRET`, value 2 = `INTERNAL_API_TOKEN`.

### 1.6 Open the record sheet
Copy **Appendix B** into a private note and fill it in as you go.

---

## Part 2: Your IAM user: MFA, permissions, budget, region

### 2.1 Sign in safely
1. Use the **sign-in URL** your friend gave you (`https://<account-id-or-alias>.signin.aws.amazon.com/console`), your IAM user name and password. Change the password if asked.
2. Top-right menu → **Security credentials** → **Multi-factor authentication → Assign MFA device** (an authenticator app). If you get "access denied", ask your friend to turn on MFA for your user.

### 2.2 Check your permissions (do this before building anything)
**IAM → Users → your user → Permissions** tab.

| What you see | What it means |
|---|---|
| **`AdministratorAccess`** | ✅ You can do the whole guide. |
| **`PowerUserAccess`** | Everything **except IAM**. Part 8 (roles) and 12.2–12.3 (GitHub OIDC) need IAM. Ask your friend for the extra policy in **Appendix D**, or ask them to create those roles for you. |
| Specific policies / "access denied" on the IAM page | Send your friend the **Appendix D** list. |

Quick test: open **IAM → Roles → Create role**. If you can reach the last step without an error, you can create roles.

📸 *(no screenshot: this is your friend's account set-up, and it is not needed in the report)*

### 2.3 Budget alert (agree the amount with your friend)
**Billing and Cost Management → Budgets → Create budget → Use a template → Monthly cost budget.**
Name `cst-library-budget`, amount = the agreed limit (e.g. $50), emails = **you and your friend**.
- If Billing says **access denied**: IAM users can only see billing when the **root user** turns on *"IAM user and role access to Billing information"* (Account settings) and gives you billing permissions. Ask your friend to do that, or to create the budget themselves and send you a screenshot.
- Optional but useful: ask your friend to activate the **cost allocation tag `Project`** (Billing → Cost allocation tags). Cost Explorer can then show this project's cost separately from theirs.

📸 **S01**: the budget in the Budgets list (name, amount, recipients). Hide email addresses if you like.

### 2.4 Region
Top-right → **Asia Pacific (Mumbai) ap-south-1**. All resources go here **except** the CloudFront certificate (us-east-1, Option A only) and the CloudFront WAF (global).

> **Limits in a shared account:** a region allows **5 VPCs** and **5 Elastic IPs** by default. If your friend already uses Mumbai heavily, VPC creation can fail. See Appendix C.

### 2.5 (Optional) AWS CLI for your IAM user
The old keys in `~/.aws/credentials` on this laptop are **invalid**, and the saved region is `ap-southeast-1`. If you want the CLI:
**IAM → Users → you → Security credentials → Create access key → CLI**, then
```bash
aws configure          # paste the new key + secret, region ap-south-1, output json
aws sts get-caller-identity
```
You don't need the CLI for this guide. The tests in Part 15 use the public URL.

---

## Part 3: HTTPS and the domain decision

| Option | Cost | Result |
|---|---|---|
| **B. No domain (recommended for you)** | $0 | Users open `https://dxxxx.cloudfront.net`. CloudFront's default certificate gives HTTPS. CloudFront → ALB uses HTTP inside AWS, and only CloudFront can reach the ALB. |
| A. Own domain | ~$10–15/year + $0.50/month hosted zone | `https://library.<domain>`, HTTPS end to end. Matches the proposal diagram exactly. |

**Option B (default):** nothing to build here. In the report ("Changes from the proposal"), write: *"Route 53 and ACM were not used because no domain was available. CloudFront's default certificate provides HTTPS. In production we would add Route 53 + ACM."*

**Option A (only if you or your friend own a domain):**
1. Route 53 → **Hosted zones → Create hosted zone** (public). If the domain is registered elsewhere, copy the 4 NS records to the registrar.
2. ACM (**Mumbai**) → request a public certificate for `origin.<domain>` → DNS validation → *Create records in Route 53*.
3. ACM (**N. Virginia, us-east-1**) → request `library.<domain>` → DNS validation → *Create records in Route 53*. Switch back to Mumbai.

📸 **S02** (A only): the Route 53 hosted zone. 📸 **S03** (A only): ACM certificates **Issued** in both regions.

---

## Part 4: Network: VPC, subnets, NAT, security groups

### 4.1 Create the VPC (matching the diagram's CIDRs)
**VPC → Create VPC → VPC and more**

| Field | Value |
|---|---|
| Name tag | `library` |
| IPv4 CIDR | `10.0.0.0/16` |
| Number of AZs | **2** (`ap-south-1a`, `ap-south-1b`) |
| Public subnets | **2** |
| Private subnets | **4** |
| **Customize subnet CIDR blocks** | public `10.0.0.0/19`, `10.0.32.0/19`; private `10.0.64.0/19`, `10.0.96.0/19`, `10.0.128.0/19`, `10.0.160.0/19` |
| NAT gateways | **In 1 AZ** (second NAT = Part 14) |
| VPC endpoints | **S3 Gateway** |
| DNS hostnames / resolution | both on |
| Additional tags | `Project = cst-library` |

Then rename the subnets (Subnets → select → *Name*), **by CIDR and AZ**:

| CIDR | AZ | Name |
|---|---|---|
| 10.0.0.0/19 | a | `public-a` |
| 10.0.32.0/19 | b | `public-b` |
| 10.0.64.0/19 | a | `private-app-a` |
| 10.0.96.0/19 | b | `private-app-b` |
| 10.0.128.0/19 | a | `private-db-a` |
| 10.0.160.0/19 | b | `private-db-b` |

📸 **S04**: VPC → **Resource map**.
📸 **S05**: Subnets list filtered by `library` (name, AZ, CIDR, 8187 available IPs).
📸 **S06**: a private route table → Routes (`0.0.0.0/0 → nat-…`, `pl-… → vpce-…`).

### 4.2 Security groups
**VPC → Security groups → Create**, VPC = `library`, tag `Project = cst-library`:

| Name | Inbound | Purpose |
|---|---|---|
| `sg-app` | *(none; Elastic Beanstalk adds the ALB → instance rule)* | App instances. Used as the "source" below. |
| `sg-db` | TCP **5432** from `sg-app` | Only the app reaches RDS |
| `sg-cache` | TCP **6379** from `sg-app` | Only the app reaches ElastiCache |
| `sg-endpoints` | TCP **443** from `sg-app` | Interface VPC endpoints |

📸 **S07**: the security group list + `sg-db` → Inbound rules.

---

## Part 5: Database: RDS PostgreSQL + Secrets Manager

### 5.1 DB subnet group
**RDS → Subnet groups → Create**: `library-db`, VPC `library`, subnets **`private-db-a`, `private-db-b`**.

### 5.2 Create the database
**RDS → Create database → Standard create**

| Section | Value |
|---|---|
| Engine | **PostgreSQL 16.x** |
| Template | **Free tier** if offered, else Dev/Test |
| Availability | **Single-AZ** now → **Multi-AZ in Part 14** |
| Identifier | `library-db` |
| Master username | `library_admin` |
| Credentials | **Managed in AWS Secrets Manager** ✔ |
| Class | **db.t4g.micro** |
| Storage | gp3 20 GiB, autoscaling off |
| VPC / subnet group | `library` / `library-db` |
| Public access | **No** |
| Security group | **`sg-db`** only |
| AZ | `ap-south-1a` |
| **Additional configuration → Initial database name** | **`library`** ← don't miss this |
| Backup | 7 days. Encryption **on**. |
| Tags | `Project = cst-library` |
| Deletion protection | off (say in the report: *on in production*) |

About 10 minutes.

> If your permissions don't allow "Managed in Secrets Manager", choose **Self managed** with a strong password. Then **Secrets Manager → Store a new secret → Other type of secret** with the keys `username`, `password`, `host`, `port` (5432) and `dbname` (`library`), named `library/db`. The app reads all of them.

### 5.3 Write down
- **Endpoint** → `DB_HOST`
- **Master credentials ARN** (Configuration tab) → `DB_SECRET_ARN`

### 5.4 Secret rotation
**Secrets Manager → the `rds!db-…` secret → Rotation.**
- **C1 done:** leave rotation on (good security, and you can show it in the report).
- **C1 not done:** *Edit rotation* → schedule **365 days**, or the app breaks after 7 days.

📸 **S08**: RDS **Connectivity & security** (endpoint, *Publicly accessible: No*, `sg-db`).
📸 **S09**: RDS **Configuration** (engine, class, *Encryption: Enabled*, master credentials in Secrets Manager).
📸 **S10**: the secret's **overview + Rotation** (**no value shown**).

---

## Part 6: Storage: S3 buckets

### 6.1 Book covers
**S3 → Create bucket** `library-covers-<account-id>`. **Block all public access ✔**, SSE-S3, Bucket Key on, tag `Project = cst-library`. → `S3_BUCKET`.

📸 **S11**: covers bucket → Permissions → *Block all public access: On*.

### 6.2 Logs (ALB access logs → Glacier)
1. Create `library-logs-<account-id>` (same settings).
2. **Permissions → Bucket policy** (`718504428378` = the ELB account for ap-south-1):
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::718504428378:root" },
    "Action": "s3:PutObject",
    "Resource": "arn:aws:s3:::library-logs-<account-id>/alb/AWSLogs/<account-id>/*"
  }]
}
```
3. **Management → Lifecycle rule** `logs-to-glacier`: → Glacier Flexible Retrieval after **30 days**, expire after **365 days**.

📸 **S12**: the lifecycle rule summary.

---

## Part 7: Messaging: SES and SQS

### 7.1 SES (start today; the sandbox is your #1 risk)
1. **SES → Identities → Create identity → Email address** → your sender (e.g. your Gmail) → click the link in the email.
2. In the **sandbox** every **recipient** must be verified too. Use Gmail `+` aliases: `you+studenta@gmail.com`, `you+studentb@gmail.com`, `you+librarian@gmail.com` (one inbox, but verify each one).
3. **Account dashboard → Request production access** (use case: college library notifications, low volume, users sign up themselves). Approval can take a day or more. If it's refused, the verified aliases are enough for the demo.
4. Gmail-sender mail through SES often lands in **Spam**. Mark it "Not spam" before the demo.

→ `SES_FROM_EMAIL`

📸 **S13**: SES identities **Verified** + the account dashboard (sandbox or production status).

### 7.2 SQS
1. **Create queue → Standard** `library-notifications-dlq`, retention **14 days**.
2. **Create queue → Standard** `library-notifications`: visibility timeout **180 s**, **DLQ on** → `library-notifications-dlq`, **max receives 3**.
3. Record the queue **URL** → `SQS_QUEUE_URL` and both **ARNs**.

📸 **S14**: the queue list + `library-notifications` → Dead-letter queue tab.

---

## Part 8: IAM roles

> Needs IAM permissions (2.2). If you have PowerUserAccess only, send your friend this part, or Appendix D.

### 8.1 Instance role for the app servers
**IAM → Roles → Create role → AWS service → EC2** → attach **`AWSElasticBeanstalkWebTier`** → name **`library-ec2-role`**, tag `Project = cst-library`.
Then **Add permissions → Create inline policy** `library-app-access` (least privilege):
```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Sid": "ReadDbSecret",  "Effect": "Allow", "Action": "secretsmanager:GetSecretValue", "Resource": "<DB_SECRET_ARN>" },
    { "Sid": "PublishEmails", "Effect": "Allow", "Action": "sqs:SendMessage", "Resource": "<library-notifications ARN>" },
    { "Sid": "BookCovers",    "Effect": "Allow", "Action": ["s3:PutObject", "s3:GetObject"], "Resource": "arn:aws:s3:::<S3_BUCKET>/covers/*" }
  ]
}
```

📸 **S15**: the role → Permissions tab (managed + inline policy, with the JSON expanded).

### 8.2 Lambda roles
The Lambda console creates them in Part 10 (*Create a new role with basic permissions*). You add permissions there.

---

## Part 9: The application on Elastic Beanstalk

### 9.1 Create the environment
**Elastic Beanstalk → Create application**

**Step 1: Configure environment**
| Field | Value |
|---|---|
| Tier | **Web server** |
| Application | `cst-library` |
| Environment | `cst-library-prod` |
| Domain | `cst-library-<yourname>` |
| Platform | **Node.js 22 on 64bit Amazon Linux 2023** |
| Code | **Upload** `build/library-app.zip`, version `v1-initial` |
| Preset | **Custom configuration** |

**Step 2: Service access**
- Service role: **Create and use new service role** (`aws-elasticbeanstalk-service-role`)
- EC2 instance profile: **`library-ec2-role`**
- Key pair: **none** (no SSH, so a smaller attack surface)

**Step 3: Networking and database**
- VPC `library`. **Instance subnets: `private-app-a`, `private-app-b`**. **Public IP: off**.
- **Enable database: OFF** (we use our own RDS, so it survives if the environment is deleted)

**Step 4: Instance traffic and scaling**
- IMDSv1 **deactivated**. Security group **`sg-app`**.
- **Load balanced**, min **2**, max **4**, **t3.micro**, AZs: **any 2**
- Scaling trigger: CPU, upper 70 %, lower 25 %
- Load balancer: **Application, dedicated, public**, subnets **`public-a`, `public-b`**
- **Listeners:**
  - Option B (no domain): keep **80 HTTP** only.
  - Option A (domain): add **443 HTTPS** with the ACM certificate `origin.<domain>`, policy `ELBSecurityPolicy-TLS13-1-2-2021-06`, and **turn off port 80**.
  - Why one port: the CloudFront prefix list (11.5) uses about 55 of a security group's 60 rules, so only one port can use it.
- Processes → default: health check **`/api/health`**
- **Access logs: on** → bucket `library-logs-<id>`, prefix `alb`

**Step 5: Updates, monitoring and logging**
- Health: **Enhanced**
- **Managed platform updates: on**, weekly window, **minor and patch**
- Deployment: **Rolling with additional batch**, batch size 1
- **Log streaming to CloudWatch: on**, 14 days
- Tags: `Project = cst-library`
- **Environment properties:**

| Name | Value |
|---|---|
| `NODE_ENV` | `production` |
| `JWT_SECRET` | value 1 |
| `INTERNAL_API_TOKEN` | value 2 |
| `DB_SECRET_ARN` | RDS secret ARN |
| `DB_HOST` | RDS endpoint |
| `DB_NAME` | `library` |
| `DB_SSL` | `true` |
| `SQS_QUEUE_URL` | the queue URL |
| `S3_BUCKET` | covers bucket |
| `AWS_REGION` | `ap-south-1` |
| `APP_URL` | the EB URL for now (`http://cst-library-<yourname>.ap-south-1.elasticbeanstalk.com`). Changed in Part 11. |
| `SEED_ON_START` | `true` (**first deploy only**) |
| `AUTH_RATE_LIMIT` | `1000` (the campus shares one IP, and the race test registers many users) |
| `IN_PROCESS_REMINDERS` | `false` |

**Step 6: Submit.** Wait about 10–15 minutes.

### 9.2 Check it
1. Environment **Health: Ok**.
2. `<EB URL>/api/health` → `{"status":"ok","db":"up",...}` (Option A: port 80 is off, so check the **Health** tab instead).
3. The home page shows the demo books.

If it is not green, use **Appendix C**.

📸 **S16**: EB environment overview (Health **Ok**).
📸 **S17**: **Health** tab, 2 instances **in 2 AZs**.
📸 **S18**: **Configuration**: Capacity, Load balancer, Rolling updates, Managed updates.
📸 **S19**: **Environment properties**, **names only** (cover the values).
📸 **S20**: **EC2 → Target groups** → 2 healthy targets in 2 AZs.
📸 **S21**: the browser at `/api/health`.

### 9.3 After the first good deploy
1. Delete `SEED_ON_START` → Apply.
2. Log in as `librarian@cst.edu.bt` / `Password@123` → **Account → change the password**.
3. Register 2 students with your verified `+studenta` / `+studentb` addresses. As librarian, use **Members** to make `+librarian` a librarian.

📸 **S22**: the app home page on AWS.
📸 **S23**: Librarian **Dashboard → System card** (email via SQS, covers in S3).

---

## Part 10: Lambda functions and EventBridge Scheduler

### 10.1 Notifier (SQS → SES)
1. **Lambda → Create function** `library-notifier`, **Node.js 22.x**, arm64, *Create a new role with basic Lambda permissions*. **No VPC**.
2. **Upload .zip** `build/lambda-notifier.zip`, handler `index.handler`.
3. Timeout **30 s**, memory 256 MB.
4. Env vars: `SES_FROM_EMAIL`, `APP_URL` (EB URL for now), `INTERNAL_API_TOKEN`.
5. Configuration → Permissions → role → attach **`AWSLambdaSQSQueueExecutionRole`** + an inline policy allowing `ses:SendEmail` and `ses:SendRawEmail` on `arn:aws:ses:ap-south-1:<id>:identity/*`.
6. **Add trigger → SQS** `library-notifications`, batch **10**, **Report batch item failures ✔**.

### 10.2 Test the email flow
Student A → reserve a book → librarian **Email log**: **In SQS → Sent** → the email arrives (check spam).

📸 **S24**: Lambda overview with the **SQS trigger**.
📸 **S25**: CloudWatch log group `/aws/lambda/library-notifier` → `"event":"email_sent"`.
📸 **S26**: the email in the inbox.
📸 **S27**: the app's **Email log** showing **Sent**.

### 10.3 Reminders Lambda
Create `library-daily-reminders`, Node.js 22.x, basic role, `build/lambda-reminders.zip`, timeout **30 s**, env `APP_URL`, `INTERNAL_API_TOKEN`. **Test** with `{}`.

📸 **S28**: a successful test result.

### 10.4 EventBridge Scheduler
**EventBridge → Scheduler → Create schedule** `library-daily`: **Recurring, cron** `0 8 * * ? *`, **time zone Asia/Thimphu**, flexible window off → target **Lambda invoke** `library-daily-reminders`, payload `{}` → retries **2** → *Create new role*.

📸 **S29**: the schedule details (cron, time zone, target, next runs).

---

## Part 11: CloudFront and WAF

### 11.1 Create the distribution
**CloudFront → Create distribution**
- **Origin:** Option B: the EB domain, **HTTP only**, port 80. Option A: `origin.<domain>`, **HTTPS only** (create the Route 53 record in 11.3 first).
- **Default behaviour:** *Redirect HTTP to HTTPS*. Allowed methods **GET, HEAD, OPTIONS, PUT, POST, PATCH, DELETE**. Cache policy **CachingDisabled**. Origin request policy **AllViewer**.
- **Security:** **Enable security protections** (WAF). If a pricing-plan choice appears, the **Free flat-rate plan** includes WAF.
- Option A: alternate domain `library.<domain>` + the us-east-1 certificate.
- Tag `Project = cst-library`. Create and wait for *Deployed*.

### 11.2 Cache static files
**Behaviors → Create** `/assets/*` → same origin, Redirect to HTTPS, **CachingOptimized**.

### 11.3 DNS (Option A only)
Route 53 → **A alias** `origin` → the EB environment (before 11.1). **A alias** `library` → the CloudFront distribution.

### 11.4 WAF rules
**WAF & Shield → Web ACLs** (Global / CloudFront) → check it has the **Core rule set**, **SQL database** rules and a **rate-based rule**.
Add the custom rule `block-internal-without-token`: URI path starts with `/api/internal/` **and** the header `x-internal-token` does **not** exist → **Block**.

📸 **S30**: CloudFront **General** + **Behaviors**.
📸 **S31**: WAF web ACL → **Rules**.

### 11.5 Lock the ALB to CloudFront
EC2 → Security groups → the **load balancer SG created by EB** → Inbound → set the listener port's source to the prefix list **`com.amazonaws.global.cloudfront.origin-facing`**, and delete any `0.0.0.0/0` rule.

📸 **S32**: the ALB SG inbound rule with the prefix list.

### 11.6 Switch every URL to HTTPS
New `APP_URL` = `https://dxxxx.cloudfront.net` (B) or `https://library.<domain>` (A) → update the EB property **and** both Lambdas.

📸 **S33**: the app on HTTPS with the **padlock**.
📸 **S34** (A only): Route 53 records.

---

## Part 12: CI/CD pipeline (GitHub Actions)

The workflow `.github/workflows/deploy.yml`: **test → build → package → S3 → new EB version → rolling deploy → wait → smoke test → update the Lambdas.** It signs in with **OIDC**, so **no AWS keys are stored in GitHub**.

### 12.1 Workflow fixes (if not done in Part 1)
- Replace `--description "${{ github.event.head_commit.message || 'manual deploy' }}" | head -c 0` with `--description "commit ${GITHUB_SHA::7}" > /dev/null`
- `node-version: 22`. Add the `test` job (C4) and `needs: test`.
- Change the trigger back to `push: branches: [main]` (plus `workflow_dispatch`) once 12.2–12.4 are done.

### 12.2 OIDC provider (needs IAM permissions)
**IAM → Identity providers → Add → OpenID Connect**: `https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.
If it already exists in your friend's account, reuse it (an account has only one per URL).

### 12.3 Deploy role
**IAM → Roles → Create → Web identity** → that provider, audience `sts.amazonaws.com` → attach **`AdministratorAccess-AWSElasticBeanstalk`** → name **`github-actions-library-deploy`**.
**Edit the trust policy.** The job uses `environment: production`, so the subject is `environment:production`:
```json
"Condition": {
  "StringEquals": { "token.actions.githubusercontent.com:aud": "sts.amazonaws.com" },
  "StringLike": { "token.actions.githubusercontent.com:sub": [
    "repo:Rynorbu/Library-Management-System-AWS-:environment:production",
    "repo:Rynorbu/Library-Management-System-AWS-:ref:refs/heads/main"
  ] }
}
```
Inline policy for the Lambdas:
```json
{ "Version": "2012-10-17", "Statement": [{ "Effect": "Allow", "Action": "lambda:UpdateFunctionCode",
  "Resource": ["arn:aws:lambda:ap-south-1:<id>:function:library-notifier",
               "arn:aws:lambda:ap-south-1:<id>:function:library-daily-reminders"] }] }
```

📸 **S35**: the role's **Trust relationships** (account ID hidden).

### 12.4 GitHub settings
**Settings → Secrets and variables → Actions → Variables:**

| Variable | Value |
|---|---|
| `AWS_REGION` | `ap-south-1` |
| `AWS_DEPLOY_ROLE_ARN` | the role ARN |
| `EB_APPLICATION` | `cst-library` |
| `EB_ENVIRONMENT` | `cst-library-prod` |
| `EB_BUCKET` | `elasticbeanstalk-ap-south-1-<account-id>` |
| `APP_URL` | your HTTPS URL |

**Settings → Environments → `production`** → *Required reviewers* = **you** (a manual approval gate; good for the report even when working alone).

📸 **S36**: the Variables page (account ID hidden) + the `production` protection rule.

### 12.5 Run it
Make a small visible change → commit → `git push origin main` → **Actions** → approve → watch test → build → deploy. EB **Events** shows the batches.

📸 **S37**: the Actions run, every job green.
📸 **S38**: EB **Application versions** + **Events** for the rolling deploy.

---

## Part 13: Monitoring (CloudWatch + SNS)

### 13.1 SNS
**SNS → Create topic (Standard)** `library-alerts` → an **email subscription** for yourself → confirm it.

📸 **S39**: the subscription **Confirmed**.

### 13.2 Alarms (action → `library-alerts`)
| Alarm | Metric | Condition |
|---|---|---|
| `library-unhealthy-hosts` | ApplicationELB, per target group, **UnHealthyHostCount** | ≥ 1 for 2 min |
| `library-5xx` | ApplicationELB **HTTPCode_Target_5XX_Count** (Sum) | > 10 in 5 min |
| `library-ec2-cpu` | EC2 by Auto Scaling group **CPUUtilization** | > 80 % for 10 min |
| `library-rds-cpu` | RDS **CPUUtilization** | > 80 % for 10 min |
| `library-rds-storage` | RDS **FreeStorageSpace** | < 2 GB |
| `library-email-dlq` | SQS DLQ **ApproximateNumberOfMessagesVisible** | ≥ 1 |
| `library-lambda-errors` | Lambda `library-notifier` **Errors** | ≥ 1 in 5 min | 

📸 **S40**: the alarm list (all *OK*).

### 13.3 Dashboard
**CloudWatch → Dashboards → Create** `cst-library`: ALB requests + response time + 5xx, EC2 CPU, RDS CPU + connections, SQS sent/received + DLQ depth, Lambda invocations/errors.

📸 **S41**: the dashboard **after real use**.

### 13.4 Logs Insights
Log group `/aws/elasticbeanstalk/cst-library-prod/var/log/web.stdout.log`:
```
fields @timestamp, @message
| filter @message like /api\/reservations/
| stats count() by bin(5m)
```

📸 **S42**: the query + the result chart.

---

## Part 14: High-availability upgrades (demo week)

They complete the diagram and add about **$4–5/day**. Do them **2–3 days before the presentation**. Run the failure tests (15.3–15.4), then remove the expensive ones (endpoints, 2nd NAT, replica) after the demo.

| # | Upgrade | How | Then |
|---|---|---|---|
| 1 | **RDS Multi-AZ** | RDS → Modify → **Multi-AZ DB instance** → Apply immediately | standby in AZ-B |
| 2 | **Read replica** | RDS → Actions → **Create read replica** `library-db-replica`, AZ `ap-south-1b`, `sg-db`, subnet group `library-db` | With C1: EB property **`DB_READ_HOST=<replica endpoint>`**. Without C1: `DATABASE_READ_URL=postgres://library_admin:<url-encoded password>@<replica endpoint>:5432/library` |
| 3 | **ElastiCache** | **Valkey** (or Redis OSS) → *Design your own* → node-based, `cache.t4g.micro`, cluster mode off, 0 replicas, subnets `private-app-a/b`, AZ `ap-south-1a`, SG `sg-cache`, **encryption in transit on** | EB property `REDIS_URL=rediss://<primary endpoint>:6379` |
| 4 | **Interface endpoints** | VPC → Endpoints → Create ×4: `com.amazonaws.ap-south-1.secretsmanager`, `.sqs`, `.logs`, `.monitoring` → VPC `library`, subnets `private-app-a/b`, SG `sg-endpoints`, **private DNS on** | nothing |
| 5 | **Second NAT** | NAT gateways → Create in `public-b` → edit the **private-app-b** route table: `0.0.0.0/0 → new NAT` | each AZ has its own exit |

📸 **S43**: RDS list, **Multi-AZ: Yes** + the **replica**.
📸 **S44**: ElastiCache *Available* + the System card showing **redis**.
📸 **S45**: VPC → Endpoints (1 gateway + 4 interface).
📸 **S46**: 2 NAT gateways + the two private-app route tables.

---

## Part 15: Testing and evidence

`URL=https://dxxxx.cloudfront.net` (or `https://library.<domain>`) in Git Bash.

### 15.1 Functional tests (10 of your 20 marks): screenshot every row
Report table: **ID · requirement · steps · expected · actual · pass/fail · screenshot**. Use two browser windows (one normal, one private) to be two users at once.

| ID | Requirement | Steps | Expected | 📸 |
|---|---|---|---|---|
| F01 | Register + log in | register a student, log out, log in | logged in, name in the header | S47-F01 |
| F02 | Search / filter / sort | search an author, filter a category, sort by title | correct results | S47-F02 |
| F03 | Live availability + shelf + cover | open a book | copy count, shelf location, cover image | S47-F03 |
| F04 | Reserve a copy | Student A → *Clean Code* → **Reserve** | "Held until …" (48 h) + email | S47-F04 |
| F05 | Join the waitlist | Student B → same book → **Join waitlist** | "You're #1" | S47-F05 |
| F06 | My Library | Student A → My Library | the hold with its pickup deadline | S47-F06 |
| F07 | Check out | Librarian → Circulation → Ready for pickup → **Check out** | loan created, due date | S47-F07 |
| F08 | Renew | Student A → renew while someone waits | **refused** | S47-F08 |
| F09 | Check in → promote waitlist | Librarian → Active loans → **Check in** | toast "Now held for Student B" | S47-F09 |
| F10 | "Now available" notification | Student B → bell + inbox | in-app + **real email** | S47-F10 |
| F11 | Walk-in checkout | Librarian → walk-in checkout | loan created, count decreases | S47-F11 |
| F12 | Catalogue CRUD + ISBN auto-fill | add with ISBN → auto-filled → edit → delete a test book | works | S47-F12 |
| F13 | Cover upload to S3 | upload → DevTools → Network → image URL | contains `X-Amz-Signature` | S47-F13 |
| F14 | Members | change a role, deactivate a test user | the deactivated user can't log in | S47-F14 |
| F15 | Dashboard / reports | Librarian → Dashboard | stats, 14-day chart, demand, subjects, activity | S47-F15 |
| F16 | Email log | Librarian → Email log | In SQS → Sent | S47-F16 |
| F17 | Daily reminders | Dashboard → **Run daily jobs now** | reminders queued | S47-F17 |
| F18 | Hold expiry | EB property `PICKUP_WINDOW_HOURS=1`, reserve, wait > 1 h, run daily jobs | expired, next promoted. Remove the property afterwards. | S47-F18 |
| F19 | Cancel reservation | cancel a hold | copy freed / next promoted | S47-F19 |

### 15.2 Consistency: "two students take the last copy"
```bash
API_URL=$URL STUDENTS=30 LIB_PASSWORD='<new librarian password>' npm run test:concurrency
```
Expected: **1 reserved, 29 waitlisted, positions 1…29 in order.**
📸 **S48**: the terminal output.
> The test users have fake emails, so SES rejects them (sandbox). After 3 tries the messages go to the **DLQ** and the alarm fires. That's your evidence for 15.5. Afterwards: SQS → DLQ → **Purge**.

### 15.3 Availability test 1: lose an app server
```bash
while true; do echo "$(date +%T) $(curl -s -o /dev/null -w '%{http_code}' $URL/api/health)"; sleep 1; done
```
EC2 → one `cst-library-prod` instance → **Terminate**. The probe keeps returning **200**, and Auto Scaling replaces the instance.
📸 **S49**: the probe output + **Auto Scaling group → Activity**.

### 15.4 Availability test 2: database failover (needs Multi-AZ)
Probe running → RDS → **Reboot with failover** → count the non-200 seconds (= your measured **RTO**).
📸 **S50**: RDS **Logs & events** + the probe output.

### 15.5 Reliability: email failure → DLQ → alarm
📸 **S51**: the DLQ with messages + the alarm **In alarm**. 📸 **S52**: the SNS alarm email.

### 15.6 Zero-downtime deploy
Probe running → push a small commit → approve → it stays **200** throughout.
📸 **S53**: the probe output next to the EB events.

### 15.7 Security checks
| Check | How | 📸 |
|---|---|---|
| S3 is private | open a cover URL without the `?X-Amz-…` part | AccessDenied, S54a |
| ALB not reachable directly | `curl -m 5 http://<EB URL>/api/health` | timeout, S54b |
| Internal API protected | `curl -X POST $URL/api/internal/jobs/daily` | 403 (WAF) or 401, S54c |
| No public IPs, DB not public | EC2 details + S08 | S54d |

### 15.8 Performance and cost
- Latency: `curl -s -o /dev/null -w '%{time_total}\n' $URL/api/books` ×10 → the average.
- **Cost Explorer**: filter by tag `Project = cst-library` (if your friend activated it), or by service and date. Otherwise ask your friend for a screenshot of the bill. Make a **Pricing Calculator** estimate (export the PDF).
📸 **S55**: the Cost Explorer chart. 📸 **S56**: the Pricing Calculator summary.

---

## Part 16: Pause and tear down

**Pause (days without work, to save your friend's money):**
1. Elastic Beanstalk → **Terminate environment** (removes the ALB + EC2s). Later, **Restore terminated environment** (within 6 weeks) or recreate it from the same version.
2. VPC → **NAT gateway → Delete**, and release its Elastic IP. Later, create a new one in `public-a` and point the private-app route tables at it.
3. Delete the interface endpoints / ElastiCache / replica / 2nd NAT if they exist.
4. RDS → **Stop temporarily** (up to 7 days).

**Final teardown (after the marks are safe):**
1. EB environment → Terminate, then delete the application.
2. CloudFront → Disable → Delete. Delete the WAF web ACL.
3. ElastiCache. RDS replica, then the primary.
4. Interface endpoints, NAT gateways, Elastic IPs.
5. Lambdas, the schedule, SQS queues, SNS topic, alarms, dashboard.
6. S3: **Empty** → Delete (covers, logs, and the `elasticbeanstalk-ap-south-1-…` **folder `cst-library/` only**; your friend may use that bucket for their own EB apps).
7. Delete the VPC.
8. IAM: `library-ec2-role`, the Lambda roles, `github-actions-library-deploy`. **Leave the OIDC provider if your friend uses it.** SES identities, ACM, the Route 53 zone (A).
9. **Resource Groups & Tag Editor** → search tag `Project = cst-library` in all regions → should be empty.
10. Tell your friend it's done, and check the bill the next day.

📸 **S57** (optional): the Tag Editor search showing no resources left.

---

## Part 17: Diagrams, report and presentation

### 17.1 Diagrams
- **Figure 1:** import `docs/architecture/library-architecture.json` into the architecture lab site → **Simulate** "Reserve a book" → export. Or redraw it in draw.io with AWS icons (fixes D1–D16 from `improvement.md` §2).
- **Figure 2:** reservation sequence (BEGIN, FOR UPDATE, INSERT + outbox, COMMIT → SQS → Lambda → SES → callback).
- **Figure 3:** CI/CD (push → test → build → OIDC → S3 → EB version → approval → rolling deploy → health → smoke test → Lambdas).
- **Figure 4:** ER diagram from `server/src/db/schema.sql`.

### 17.2 Report outline (mapped to the rubric)

| § | Section | Content | Screenshots | Rubric |
|---|---|---|---|---|
| 1 | Title, module, date | — | — | — |
| 2 | Executive summary | problem, solution, results (numbers), cost | — | Clarity |
| 3 | Objectives | business + **measurable** AWS targets | — | Clarity |
| 4 | Architecture | Figure 1 + legend; tiers, AZs, why each choice; alternatives (EB vs ECS/EKS, PostgreSQL vs DynamoDB); region Mumbai (latency measured from Bhutan) | S04–S07 | **Architecture 2, Diagrams 2** |
| 5 | AWS services | service · role · why · configuration | S08–S15, S24, S29–S31 | **Service integration 4** |
| 6 | Implementation | features; **code excerpts** (row locking, outbox → SQS, Secrets Manager, S3 presign, Lambda partial batch failures) | S22–S28, S47 | **Functional 10, Code quality 2** |
| 7 | Deployment & configuration | EB, `.ebextensions`, env properties, CloudFront/WAF, CI/CD (Figure 3) | S16–S21, S32–S38 | **Deployment 2** |
| 8 | Security | least-privilege IAM, OIDC, Secrets Manager + rotation, private subnets, SG chain, WAF, HTTPS, private S3, IMDSv2, MFA | S07, S10, S15, S31, S32, S35, S54 | Technical docs |
| 9 | Monitoring | alarms, dashboard, logs, SNS | S39–S42 | Service integration |
| 10 | Testing | F01–F19; concurrency; failure tests with **measured** results; target vs result | S48–S53 | **Functional 10** |
| 11 | Cost | estimate vs actual, cost decisions (1 NAT, pause, demo-week upgrades) | S01, S55, S56 | Technical docs |
| 12 | Changes from the proposal | WAF on CloudFront, Lambda outside the VPC, Node 22, (no domain → no Route 53/ACM) | — | Clarity |
| 13 | Challenges & lessons | real problems and fixes | — | Presentation |
| 14 | Conclusion & future work | Terraform, Cognito, containers/ECS, multi-region DR | — | — |
| A | Appendix | repo link, `implementation.md`, `docs/DEPLOYMENT.md` | — | Technical docs |

### 17.3 Final presentation (about 10 min)
1. Problem (1 min) → 2. Architecture (2 min) → 3. **Live demo** (4 min: F04, F05, F07, F09, F10 + Email log; keep the S47 screenshots as a backup) → 4. Pipeline + monitoring (1 min) → 5. Tests + cost (1 min) → 6. Lessons, questions (1 min).
**Before the demo:** EB Ok, emails verified, DLQ purged, alarms OK, **no pushes to `main`**, the second browser already logged in as Student B.

---

## Appendix A: Screenshot checklist

| ID | Screenshot | Part |
|---|---|---|
| S01 | Budget | 2.3 |
| S02 | Route 53 hosted zone (Option A only) | 3 |
| S03 | ACM certificates (Option A only) | 3 |
| S04 | VPC resource map | 4.1 |
| S05 | Subnets with CIDRs | 4.1 |
| S06 | Private route table | 4.1 |
| S07 | Security groups + `sg-db` inbound | 4.2 |
| S08 | RDS connectivity | 5 |
| S09 | RDS configuration | 5 |
| S10 | Secret overview + rotation | 5.4 |
| S11 | Covers bucket, public access blocked | 6.1 |
| S12 | Logs lifecycle rule | 6.2 |
| S13 | SES identities + account status | 7.1 |
| S14 | SQS queues + DLQ | 7.2 |
| S15 | EC2 instance role | 8.1 |
| S16 | EB health Ok | 9.2 |
| S17 | EB instances in 2 AZs | 9.2 |
| S18 | EB configuration | 9.2 |
| S19 | EB env property names | 9.2 |
| S20 | Target group healthy | 9.2 |
| S21 | `/api/health` | 9.2 |
| S22 | App home page | 9.3 |
| S23 | System card | 9.3 |
| S24 | Notifier with SQS trigger | 10.2 |
| S25 | Notifier `email_sent` log | 10.2 |
| S26 | Email in inbox | 10.2 |
| S27 | Email log "Sent" | 10.2 |
| S28 | Reminders Lambda test | 10.3 |
| S29 | EventBridge schedule | 10.4 |
| S30 | CloudFront general + behaviors | 11 |
| S31 | WAF rules | 11.4 |
| S32 | ALB SG with prefix list | 11.5 |
| S33 | App on HTTPS (padlock) | 11.6 |
| S34 | Route 53 records (Option A only) | 11.6 |
| S35 | OIDC role trust policy | 12.3 |
| S36 | GitHub variables + environment rule | 12.4 |
| S37 | Actions run green | 12.5 |
| S38 | EB versions + rolling events | 12.5 |
| S39 | SNS subscription | 13.1 |
| S40 | Alarms | 13.2 |
| S41 | Dashboard | 13.3 |
| S42 | Logs Insights | 13.4 |
| S43 | RDS Multi-AZ + replica | 14 |
| S44 | ElastiCache + "redis" | 14 |
| S45 | VPC endpoints | 14 |
| S46 | 2 NATs + route tables | 14 |
| S47-F01…F19 | Functional tests | 15.1 |
| S48 | Concurrency test | 15.2 |
| S49 | Instance loss test | 15.3 |
| S50 | DB failover test | 15.4 |
| S51 | DLQ + alarm | 15.5 |
| S52 | Alarm email | 15.5 |
| S53 | Zero-downtime deploy | 15.6 |
| S54a–d | Security checks | 15.7 |
| S55 | Cost Explorer | 15.8 |
| S56 | Pricing Calculator | 15.8 |
| S57 | Tag Editor: nothing left (optional) | 16 |

---

## Appendix B: Record sheet (keep private, 🔒 = never commit)

| Item | Value |
|---|---|
| Sign-in URL / IAM user name | |
| Your permissions (2.2) | |
| Agreed budget with your friend | |
| Domain (Option A only) | |
| VPC ID, subnets, security group IDs | |
| `DB_HOST`, `DB_SECRET_ARN`, replica endpoint | |
| `S3_BUCKET`, logs bucket | |
| `SES_FROM_EMAIL` | |
| `SQS_QUEUE_URL`, queue ARN, DLQ ARN | |
| EB URL, CloudFront domain / `APP_URL` | |
| `REDIS_URL` | |
| Deploy role ARN, SNS topic ARN | |
| 🔒 `JWT_SECRET`, `INTERNAL_API_TOKEN`, librarian password | password manager only |

---

## Appendix C: Troubleshooting

| Symptom | Cause → fix |
|---|---|
| `You are not authorized to perform …` | Your IAM user lacks that permission → Appendix D, ask your friend |
| VPC wizard fails: `VpcLimitExceeded` / `AddressLimitExceeded` | The region's VPC or Elastic IP limit is used up → ask your friend to free one, or request a quota increase (Service Quotas) |
| Billing / Budgets "access denied" | The root user must turn on IAM access to billing (2.3) |
| EB deploy fails with `npm ERR` | Old bundle → `npm run package` again. Check there is no `file:..`. |
| Health red, `db: down` / timeouts | `sg-db` doesn't allow `sg-app`, `sg-app` not attached, or `DB_HOST` is wrong |
| Health red after ~7 days, `password authentication failed` | Rotated secret without C1 → EB *Restart app servers* + rotation 365 days |
| `AccessDeniedException … secretsmanager` | The ARN in the inline policy isn't exact (it ends with a random suffix) |
| `database "library" does not exist` | Initial DB name missed → `DB_NAME=postgres` or create the DB |
| Instances can't install packages | Private route table has no `0.0.0.0/0 → NAT` (or the NAT was deleted during a pause) |
| Targets unhealthy, timeout | Health checks go to **port 8080**: the instance SG must allow 8080 from the ALB SG |
| CloudFront 502/504 | B: origin HTTP 80. A: origin `origin.<domain>` HTTPS. The ALB SG must allow the prefix list. EB must be running. |
| SG "rules limit exceeded" | The prefix list ≈ 55 rules, so only one port can use it |
| Emails stay "In SQS" | Lambda trigger off or a Lambda error → `/aws/lambda/library-notifier` |
| `Email address is not verified` | SES sandbox → verify the recipient |
| Email arrives but the log never shows "Sent" | Lambda `APP_URL`/`INTERNAL_API_TOKEN` mismatch, or the WAF rule (header must be `x-internal-token`) |
| Login 429 | `AUTH_RATE_LIMIT` missing, or `trust proxy` not 2 (C6) |
| GitHub: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | Trust `sub` must include `environment:production` (12.3) |
| GitHub: `InvalidParameterValue` creating the version | The description fix (12.1) is missing |
| Broken covers | Instance role lacks `s3:GetObject` on `covers/*`, or `S3_BUCKET` is wrong |

---

## Appendix D: Permissions to ask your friend for

The simplest option: **`AdministratorAccess`** on your IAM user for the project period, and your friend removes it afterwards.
If they prefer narrower access, attach these AWS managed policies to your user (or to a group you're in):

| Policy | For |
|---|---|
| `AdministratorAccess-AWSElasticBeanstalk` | Elastic Beanstalk (Part 9) |
| `AmazonVPCFullAccess` | VPC, NAT, endpoints (Parts 4, 14) |
| `AmazonEC2FullAccess` | security groups, instances, ALB (Parts 4, 9, 15) |
| `AmazonRDSFullAccess` | RDS (Parts 5, 14) |
| `SecretsManagerReadWrite` | the DB secret (Part 5) |
| `AmazonS3FullAccess` | buckets (Part 6) |
| `AmazonSESFullAccess` | SES (Part 7) |
| `AmazonSQSFullAccess` | SQS (Part 7) |
| `AWSLambda_FullAccess` | Lambdas (Part 10) |
| `AmazonEventBridgeSchedulerFullAccess` | the schedule (Part 10) |
| `CloudFrontFullAccess`, `AWSWAFFullAccess` | CloudFront + WAF (Part 11) |
| `AmazonElastiCacheFullAccess` | ElastiCache (Part 14) |
| `CloudWatchFullAccess`, `AmazonSNSFullAccess` | monitoring (Part 13) |
| `IAMFullAccess` | roles + the GitHub OIDC provider (Parts 8, 10, 12) |
| `Billing` (job-function policy), after the root user turns on IAM access to billing | the budget + Cost Explorer (2.3, 15.8) |
| `ResourceGroupsandTagEditorReadOnlyAccess` | the teardown check (Part 16) |

`IAMFullAccess` is powerful. If your friend doesn't want to give it, ask them to create the 3 roles and the OIDC provider from Parts 8, 10 and 12 for you instead.
