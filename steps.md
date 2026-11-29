# steps.md: deploy the CST Library project with Terraform, step by step, with screenshots

Follow this file **from top to bottom**. Every step is numbered. Whenever you see **📸 SS-xx**, take that screenshot **at that moment**, before moving on.
Screenshots are numbered in the order you take them (SS-01 → SS-78). A checklist is at the end.

- **Account:** your friend's AWS account, signed in as **your IAM user** (not root)
- **Region:** **ap-south-1 (Mumbai)**
- **Tools:** Terraform (in `infra/`), Git Bash, a browser
- Background reading, only if you want the "why": `DEPLOY-TERRAFORM.md` (Terraform details), `implementation.md` (what each setting means), `improvement.md` (design decisions)

### Rough schedule
| Day | Phases | Running cost |
|---|---|---|
| Day 1 | A → F (prepare, deploy, first checks) | starts ~$3/day |
| Day 2 | G → J (console screenshots, functional tests, pipeline) | ~$3/day |
| Day 3 | K → L (monitoring, security checks) | ~$3/day |
| Demo week (2–3 days before) | M → N (high-availability upgrades, failure tests) | ~$7–8/day |
| After the presentation | O → P (cost, teardown) | $0 |

Do Day 1 → Day 3 no more than about **10 days before the presentation**. Pausing between days is explained in step O-1.

---

## Screenshot rules (read once, follow every time)

1. Make a folder **`docs/screenshots/`** in the project.
2. Capture with **Win + Shift + S** → *Rectangle* or *Window*. Then save it (Snipping Tool → Save) as PNG with the number and a short name, e.g. **`SS-17-eb-health-ok.png`**.
3. **Every screenshot must show:**
   - **AWS console:** the **region "Asia Pacific (Mumbai)"** (top-right), the **page title**, and the **status that proves the point** (*Available*, *Ok*, *Healthy*, *Verified*, *Confirmed*, *Sent*).
   - **The website:** the **address bar** (proves it is the real AWS URL).
   - **The terminal:** the **command** and its **result** together.
   - Show a **date/time** when there is one (events, logs, graphs).
4. **Before saving, cover these with the pen tool** (or Paint):
   - the **12-digit account ID** (top-right menu, and inside ARNs)
   - **secrets**: passwords, `JWT_SECRET`, `INTERNAL_API_TOKEN`, access keys
   - **never** click "Retrieve secret value" in Secrets Manager
5. Browser zoom **100 %**, the same theme every time, and close unrelated tabs.
6. After saving, add one line to **`docs/screenshots/CAPTIONS.md`**, e.g.
   `SS-17: Elastic Beanstalk cst-library-prod, health Ok, 2 instances (2026-12-02)`
   These become the figure captions in your report.
7. If a screenshot didn't come out well, retake it immediately. Once you destroy the infrastructure, you can't.

---

# Phase A: Prepare your laptop and the code (≈ 1 hour)

**A-1. Open Git Bash in the project folder.**
```bash
cd "C:/Users/HP/OneDrive/Desktop/aws-final-application"
git pull
```

**A-2. Check the tools.**
```bash
terraform version     # must be 1.10 or newer (this laptop has 1.13.3)
aws --version
node -v               # 22.x recommended (20+ works)
```
If Node is older than 20, install Node 22 LTS from nodejs.org.

**A-3. Install and run the app locally once** (proves the code works before AWS).
```bash
npm run setup
cp server/.env.example server/.env
npm run db:up
npm run dev
```
Open http://localhost:5173, look around, then press **Ctrl + C** to stop.

**A-4. Code change 1: trust two proxies (CloudFront + load balancer).**
Open `server/src/app.js`, find
```js
app.set('trust proxy', 1); // behind the Application Load Balancer
```
and change it to
```js
app.set('trust proxy', 2); // CloudFront -> Application Load Balancer
```

**A-5. Code change 2: make the pipeline safe.** Open `.github/workflows/deploy.yml`:
- Find `node-version: 20` and change it to `node-version: 22`.
- Find the line
  `--description "${{ github.event.head_commit.message || 'manual deploy' }}" | head -c 0`
  and replace it with
  `--description "commit ${GITHUB_SHA::7}" > /dev/null`

**A-6. Commit locally, but do NOT push yet** (a push to `main` starts a deploy, which only works after Phase J).
```bash
git add server/src/app.js .github/workflows/deploy.yml server/package.json server/package-lock.json
git commit -m "Prepare for AWS: trust proxy 2, safe deploy workflow"
```

**A-7. Build the bundles Terraform will upload.**
```bash
npm run package
ls build/
grep "file:\.\." server/package.json
```
`ls` must show **`library-app.zip`, `lambda-notifier.zip`, `lambda-reminders.zip`**. The `grep` must print **nothing**.

📸 **SS-01**: the terminal showing the end of `npm run package` and the `ls build/` result with the 3 zip files.

---

# Phase B: Your IAM user and AWS CLI access (≈ 30 minutes)

**B-1. Sign in.** Use the sign-in link your friend gave you (`https://<account-id-or-alias>.signin.aws.amazon.com/console`), your IAM user name and password.

**B-2. Turn on MFA.** Top-right → your user name → **Security credentials** → **Assign MFA device** → *Authenticator app* → scan the QR code with Google Authenticator (or similar) → enter two codes → **Add MFA**.
(If you get "access denied", ask your friend to allow it.)

**B-3. Set the region.** Top-right region menu → **Asia Pacific (Mumbai) ap-south-1**.

**B-4. Check your permissions.** Console → **IAM** → **Users** → click your user → **Permissions** tab.
- You need **`AdministratorAccess`**, because Terraform creates IAM roles, a VPC, RDS, Beanstalk, CloudFront and more.
- If you don't have it, ask your friend: *"Please attach AdministratorAccess to my IAM user for the project; I'll tell you when to remove it."*

**B-5. Create an access key for the CLI.** IAM → Users → your user → **Security credentials** → **Access keys → Create access key** → choose **Command Line Interface (CLI)** → tick the confirmation → **Next** → **Create access key**. Copy the **Access key ID** and **Secret access key** now (the secret is shown only once). **Never commit or share them.**

**B-6. Configure the CLI** (this replaces the old, invalid keys on this laptop):
```bash
aws configure
# AWS Access Key ID [****]:      <paste your access key ID>
# AWS Secret Access Key [****]:  <paste your secret key>
# Default region name:           ap-south-1
# Default output format:         json
aws sts get-caller-identity
```
The result must show `"Arn": "arn:aws:iam::…:user/<your-user>"`.

📸 **SS-02**: the terminal showing `aws sts get-caller-identity` with your **user** ARN. Cover the account ID.

**B-7. Agree the budget with your friend.** Tell them the plan: about **$3/day** normally, about **$7–8/day** in demo week, about **$40–55 in total**, and that Terraform will email alerts at 80 % of **$50**.
Ask them (they must be signed in as **root**) to:
1. **Account → IAM user and role access to Billing information → Activate**, so you can see Budgets and Cost Explorer.
2. **Billing → Cost allocation tags** → after your deployment, activate the tag **`Project`**, so this project's cost can be shown separately.

---

# Phase C: Create the Terraform state bucket (≈ 5 minutes)

Terraform remembers what it built in a **state file**. We keep it in a private, versioned S3 bucket.

**C-1.**
```bash
cd infra/bootstrap
terraform init
terraform apply
```
Type **`yes`** when asked.

**C-2.** Copy the output value `state_bucket = "cst-library-tfstate-…"`.

📸 **SS-03**: the terminal showing `Apply complete!` and `state_bucket = …`. Cover the account ID in the bucket name.

**C-3.** Go back to the `infra` folder:
```bash
cd ..
```

---

# Phase D: Configure Terraform (≈ 15 minutes)

**D-1. Create the two config files** (both are git-ignored and never committed):
```bash
cp backend.hcl.example backend.hcl
cp terraform.tfvars.example terraform.tfvars
```

**D-2. Edit `backend.hcl`.** Set `bucket` to the name from C-2 and keep `region = "ap-south-1"`.

**D-3. Choose your Elastic Beanstalk name** and check it is free:
```bash
aws elasticbeanstalk check-dns-availability --cname-prefix cst-library-<yourname> --region ap-south-1
```
It must say `"Available": true`. If not, try another name.

**D-4. Check whether the account already has a GitHub OIDC provider:**
```bash
aws iam list-open-id-connect-providers
```
If the output contains `token.actions.githubusercontent.com`, you will set `create_github_oidc_provider = false` in D-5.

**D-5. Edit `terraform.tfvars`:**

| Setting | Put |
|---|---|
| `eb_cname_prefix` | your name from D-3, e.g. `"cst-library-tshering"` |
| `ses_sender_email` | your Gmail, e.g. `"you@gmail.com"` |
| `ses_recipient_emails` | `"you+studenta@gmail.com"`, `"you+studentb@gmail.com"`, `"you+librarian@gmail.com"` (Gmail `+` aliases all arrive in your one inbox) |
| `alert_email` | your Gmail |
| `github_repo` | leave `"Rynorbu/Library-Management-System-AWS-"` |
| `create_github_oidc_provider` | `true`, or `false` if D-4 found one |
| `enable_budget` | `true` (change to `false` only if step E-3 fails with budgets *AccessDenied*) |
| `budget_limit_usd` | the amount agreed with your friend, e.g. `50` |

📸 **SS-04**: VS Code (or Notepad) showing the `infra/` folder file list and `terraform.tfvars`. **Cover your email addresses** if you prefer.

---

# Phase E: Deploy everything with Terraform (≈ 45 minutes, mostly waiting)

**E-1. Initialise** (downloads the AWS provider; the first time takes a few minutes):
```bash
terraform init -backend-config=backend.hcl
```
It must end with `Terraform has been successfully initialized!`

**E-2. Plan** (Terraform shows what it will create; nothing changes yet):
```bash
terraform plan -var-file=terraform.tfvars -out=tfplan
```
Read the end: **`Plan: N to add, 0 to change, 0 to destroy.`** (N is roughly 80–100). **"0 to destroy" is important.** It means nothing of your friend's is touched.

📸 **SS-05**: the end of the plan output showing the `Plan: … to add, 0 to change, 0 to destroy` line.

**E-3. Apply** (this builds everything):
```bash
terraform apply tfplan
```
Leave it running. **30–45 minutes is normal.** Roughly:
- first 2 minutes: VPC, subnets, security groups, S3, SQS, IAM, SES
- next ~10 minutes: NAT Gateway, **RDS database**, **CloudFront**
- next ~15 minutes: **Elastic Beanstalk** (launches 2 servers and installs the app)
- last minute: Lambdas, scheduler, alarms, dashboard, budget

If it stops with a red **Error**, read the message, find it in the table in `DEPLOY-TERRAFORM.md` §13, fix it, and run **E-2 and E-3 again**. Terraform continues where it stopped.

**E-4.** When it finishes, take the screenshot:

📸 **SS-06**: the terminal showing **`Apply complete! Resources: N added`** and the **Outputs** (`app_url`, `eb_url`, …). Cover the account ID.

**E-5. Save the outputs** to your private notes (not Git):
```bash
terraform output
terraform output -raw app_url
```
`app_url` looks like `https://d1abc2xyz3.cloudfront.net`. That's **your website** from now on.

**E-6. Record what Terraform manages:**
```bash
terraform state list
```

📸 **SS-07**: the terminal showing `terraform state list` (the list of managed resources). Scroll so most of the list is visible.

---

# Phase F: Confirm emails and check the website (≈ 20 minutes)

**F-1. Open your Gmail** (check **Spam** too). You will have:
- **one "Email Address Verification Request" per address** (sender + each `+` alias) → click **every** link
- **"AWS Notification – Subscription Confirmation"** → click **Confirm subscription**

**F-2. Check SES in the console:** search **SES** → **Identities**. Every address must be **Verified** (refresh after clicking the links).

📸 **SS-08**: SES → Identities, all **Verified**.

**F-3. (Optional, can take a day)** SES → **Account dashboard → Request production access**. Use case: *college library notifications, low volume, users sign up themselves.* Until it's approved, only verified addresses receive email, which is fine for the demo.

**F-4. Open the website** (`app_url` from E-5) in the browser. The library home page with books appears.

📸 **SS-09**: the website home page, with the **`https://…cloudfront.net`** address bar and **padlock** visible.

**F-5. Open `<app_url>/api/health`.** It must show `{"status":"ok","db":"up",...}`.

📸 **SS-10**: the browser showing the health JSON and the address bar.

**F-6. Change the default librarian password (security).** On the website: **Log in** → `librarian@cst.edu.bt` / `Password@123` → **Account** → change the password → save the new one in your password manager.

**F-7. Create your demo users.** Log out → **Register** two students:
- Student A: name e.g. *Karma*, email **`you+studenta@gmail.com`**
- Student B: name e.g. *Pema*, email **`you+studentb@gmail.com`**

Register a third account with **`you+librarian@gmail.com`**. Then log in as the librarian → **Members** → change that account's role to **Librarian**.

**F-8. Show the AWS integrations are live.** Log in as librarian → **Dashboard** → the **System** card.

📸 **SS-11**: the System card showing email via **SQS** and covers in **S3**.

---

# Phase G: Console tour: screenshot what Terraform built (≈ 1 hour)

Region **Mumbai** for everything except where noted. Go through these pages **in this order**.

### Network
**G-1.** **VPC** → **Your VPCs** → click **`library`** → **Resource map** tab.
📸 **SS-12**: the resource map (VPC, 6 subnets, route tables, internet gateway, NAT, S3 endpoint).

**G-2.** **VPC → Subnets** → in the search box type `private` and `public` (or filter by VPC `library`).
📸 **SS-13**: the 6 subnets (`public-a/b`, `private-app-a/b`, `private-db-a/b`) with AZ, CIDR (/19) and *Available IPv4 addresses 8187*.

**G-3.** **VPC → Route tables** → **`library-private-app-a-rt`** → **Routes** tab.
📸 **SS-14**: routes `0.0.0.0/0 → nat-…` and `pl-… → vpce-…` (S3 endpoint).

**G-4.** **VPC → Security groups** → filter `library`. Then click **`library-db`** → **Inbound rules**.
📸 **SS-15**: the list of the 5 security groups.
📸 **SS-16**: `library-db` inbound: **5432 from `library-app`** only.

**G-5.** Click **`library-alb`** → **Inbound rules**.
📸 **SS-17**: port **80** from the prefix list **`com.amazonaws.global.cloudfront.origin-facing`** only (the load balancer accepts only CloudFront).

### Database and secrets
**G-6.** **RDS** → **Databases** → **`library-db`** → **Connectivity & security** tab.
📸 **SS-18**: endpoint, **Publicly accessible: No**, VPC security group `library-db`, subnet group `library-db`.

**G-7.** Same database → **Configuration** tab.
📸 **SS-19**: engine **PostgreSQL 16**, class **db.t4g.micro**, **Encryption: Enabled**, Multi-AZ **No** (it becomes Yes in Phase M).

**G-8.** **Secrets Manager** → **`library/db`** → overview only. **Do not click "Retrieve secret value".**
📸 **SS-20**: the secret's name, description and encryption key.

### Storage
**G-9.** **S3** → **`library-covers-…`** → **Permissions** tab.
📸 **SS-21**: **Block all public access: On**.

**G-10.** **S3** → **`library-logs-…`** → **Management** tab → lifecycle rule **`logs-to-glacier`**.
📸 **SS-22**: the rule: transition to **Glacier** after **30 days**, expire after **365 days**.

### Messaging
**G-11.** **SQS** → queue list.
📸 **SS-23**: `library-notifications` and `library-notifications-dlq`.

**G-12.** Click **`library-notifications`** → **Dead-letter queue** tab.
📸 **SS-24**: DLQ = `library-notifications-dlq`, **Maximum receives: 3**.

### IAM (least privilege)
**G-13.** **IAM** → **Roles** → **`library-ec2-role`** → **Permissions** tab → expand the inline policy **`library-app-access`**.
📸 **SS-25**: the managed policy `AWSElasticBeanstalkWebTier` + the inline JSON (one secret, one queue, `covers/*`). Cover the account ID.

### Application (Elastic Beanstalk)
**G-14.** **Elastic Beanstalk** → **Environments** → **`cst-library-prod`**.
📸 **SS-26**: the overview: **Health Ok**, platform *Node.js 22 running on 64bit Amazon Linux 2023*, running version.

**G-15.** Same environment → **Health** tab (turn on the **Availability zone** column with the ⚙ icon if hidden).
📸 **SS-27**: **2 instances**, both **Ok**, in **ap-south-1a** and **ap-south-1b**.

**G-16.** **Configuration** → scroll so you see **Instance traffic and scaling** (load balanced, min 2 / max 4, Application Load Balancer), **Updates, monitoring and logging** (rolling with additional batch, managed updates on, log streaming on).
📸 **SS-28**: the Configuration page (take 2 screenshots if it doesn't fit: SS-28a, SS-28b).

**G-17.** **Configuration** → **Updates, monitoring and logging** → **Edit** → scroll to **Environment properties**. **Cover all values**, show the **names only**. Then press **Cancel** (don't save anything).
📸 **SS-29**: the environment property names (`DB_SECRET_ARN`, `SQS_QUEUE_URL`, `S3_BUCKET`, `APP_URL`, …) with values covered.

**G-18.** **EC2** → **Target groups** → the group whose name starts with **`awseb`** → **Targets** tab.
📸 **SS-30**: **2 healthy targets** in 2 AZs, port **8080**.

**G-19.** **EC2** → **Instances** → click one `cst-library-prod` instance → **Details**.
📸 **SS-31**: **Public IPv4 address: –** (none) and the subnet `private-app-…`.

### Serverless email pipeline
**G-20.** **Lambda** → **Functions** → **`library-notifier`**.
📸 **SS-32**: the function overview diagram with the **SQS trigger** (`library-notifications`).

**G-21.** **Lambda** → **`library-daily-reminders`** → **Test** tab → event name `test`, JSON `{}` → **Test**.
📸 **SS-33**: **Executing function: succeeded**, with the result counts (e.g. `{"expired":0,…}`).

**G-22.** **EventBridge** → **Scheduler** → **Schedules** → **`library-daily`**.
📸 **SS-34**: cron `0 8 * * ? *`, time zone **Asia/Thimphu**, target `library-daily-reminders`.

### Edge (CloudFront + WAF)
**G-23.** **CloudFront** → **Distributions** → the one with comment **"CST Library"** → **General** tab, then the **Behaviors** tab.
📸 **SS-35**: General (domain name, price class, WAF attached).
📸 **SS-36**: Behaviors: `/assets/*` (CachingOptimized) and `Default (*)` (CachingDisabled).

**G-24.** **WAF & Shield** → **Web ACLs** → region selector **Global (CloudFront)** → **`library-cdn`** → **Rules** tab.
📸 **SS-37**: the 4 rules: `block-internal-without-token`, `rate-limit-per-ip`, `aws-common`, `aws-sqli`.

### Monitoring
**G-25.** **SNS** → **Topics** → **`library-alerts`** → **Subscriptions**.
📸 **SS-38**: your email subscription, **Status: Confirmed**.

**G-26.** **CloudWatch** → **Alarms** → **All alarms**.
📸 **SS-39**: the 7 `library-…` alarms, all **OK** (or *Insufficient data* for a fresh one, which is fine).

**G-27.** **Billing and Cost Management** → **Budgets** (needs the access from B-7).
📸 **SS-40**: budget **`cst-library-monthly`** with the limit. (If access is denied, ask your friend for this screenshot.)

**G-28.** Any resource (e.g. the `library` VPC) → **Tags** tab.
📸 **SS-41**: tags **`Project = cst-library`** and **`ManagedBy = terraform`**.

---

# Phase H: Test the email flow end to end (≈ 15 minutes)

**H-1.** Use two browser windows: a **normal** one and a **private/incognito** one. Two users can then be logged in at once.

**H-2.** Window 1: log in as **Student A** → open **Clean Code** → **Reserve a copy**.

📸 **SS-42**: the confirmation ("held until …").

**H-3.** Window 2: log in as the **librarian** → **Email log**. Watch the status change **In SQS → Sent** (refresh after a few seconds).

📸 **SS-43**: the Email log row showing **Sent**.

**H-4.** Open Gmail (check Spam): the reservation email to `you+studenta@gmail.com`.

📸 **SS-44**: the email (sender, subject, time).

**H-5.** Console → **CloudWatch** → **Log groups** → **`/aws/lambda/library-notifier`** → newest stream → find the line with **`"event":"email_sent"`**.

📸 **SS-45**: that log line (shows SQS → Lambda → SES worked).

---

# Phase I: Functional tests: every feature on AWS (≈ 2 hours)

This phase is the **10-mark "Functional requirements"** part. For each row: do the steps, check the result, take the screenshot, and write **Pass/Fail** in your report's test table (ID · requirement · steps · expected · actual · pass/fail · screenshot).

| Step | ID | Do this | Expected | 📸 |
|---|---|---|---|---|
| I-1 | F01 | Log out, log in as Student B | name shown in the header | **SS-46** |
| I-2 | F02 | **Catalogue**: search an author, filter a category, sort by title | correct results | **SS-47** |
| I-3 | F03 | Open any book | copies available, shelf location, cover image | **SS-48** |
| I-4 | F05 | Student B → **Clean Code** → **Join the waitlist** | "You're #1" | **SS-49** |
| I-5 | F06 | Student A → **My Library** | the hold with its pickup deadline | **SS-50** |
| I-6 | F07 | Librarian → **Circulation → Ready for pickup → Check out** (Student A) | loan created, due date shown | **SS-51** |
| I-7 | F08 | Student A → My Library → **Renew** | **refused**, because Student B is waiting | **SS-52** |
| I-8 | F09 | Librarian → **Circulation → Active loans → Check in** | toast "Now held for …Student B" | **SS-53** |
| I-9 | F10 | Student B → bell icon **and** Gmail | "Now available: Clean Code" in-app **and** by email | **SS-54** (both side by side) |
| I-10 | F11 | Librarian → Circulation → **walk-in checkout** for a member | loan created, copies decrease | **SS-55** |
| I-11 | F12 | Librarian → **Manage books → Add** → type an ISBN (e.g. 9780132350884) → auto-fill → save → edit → delete a test book | each action works | **SS-56** |
| I-12 | F13 | Add a **cover image** to a book → press **F12** → **Network** tab → click the image request | URL contains **`X-Amz-Signature`** (private S3 + presigned URL) | **SS-57** |
| I-13 | F14 | Librarian → **Members** → change a test user's role, then **deactivate** it → try logging in as it | the deactivated user **cannot** log in | **SS-58** |
| I-14 | F15 | Librarian → **Dashboard** | stats, 14-day chart, most-demanded books, subjects, activity feed | **SS-59** |
| I-15 | F17 | Dashboard → **Run daily jobs now** | reminder / overdue notices queued (see Email log) | **SS-60** |
| I-16 | F19 | Student → My Library → **Cancel** a hold | the copy is freed, or the next person is promoted | **SS-61** |

> F04 (reserve) and F16 (Email log) were already shown in H-2 and H-3 (SS-42, SS-43).
>
> **F18 (hold expiry), optional:** EB → Configuration → Updates, monitoring and logging → Edit → Environment properties → add `PICKUP_WINDOW_HOURS = 1` → Apply → reserve a book → wait over 1 hour → Dashboard → Run daily jobs now → the hold shows *Expired* and the next student is promoted. Then delete the property again. (Terraform doesn't manage this property; the next `terraform apply` removes it.)

**I-17. Race test: "two students take the last copy"** (in Git Bash, from the project folder):
```bash
cd "C:/Users/HP/OneDrive/Desktop/aws-final-application"
API_URL=$(cd infra && terraform output -raw app_url) STUDENTS=30 LIB_PASSWORD='<your new librarian password>' npm run test:concurrency
```
Expected: **exactly 1 reserved, 29 waitlisted, positions 1…29 in order.**

📸 **SS-62**: the test output.

> This test registers 30 fake users. SES rejects their emails (they are not verified), so after 3 tries the messages go to the **dead-letter queue** and the **`library-email-dlq` alarm** fires. That is the evidence for the next step, so **don't purge the DLQ yet**.

**I-18. Email failure → DLQ → alarm** (wait about 5 minutes after I-17):
- **SQS** → `library-notifications-dlq` → *Messages available* > 0
- **CloudWatch → Alarms** → **`library-email-dlq`** = **In alarm**
- Gmail: the alarm email from SNS

📸 **SS-63**: the DLQ showing messages available **and** the alarm *In alarm* (two windows side by side, or two screenshots SS-63a / SS-63b).
📸 **SS-64**: the **ALARM email** in Gmail.

**I-19. Clean up the DLQ:** SQS → `library-notifications-dlq` → **Purge** → confirm. The alarm returns to OK within minutes.

---

# Phase J: CI/CD: deploy with GitHub Actions (≈ 45 minutes)

**J-1. Get the values for GitHub:**
```bash
cd infra
terraform output github_actions_variables
```

**J-2. GitHub** → the repository → **Settings → Secrets and variables → Actions → Variables** tab → **New repository variable**. Create each one with the exact name and the value from J-1: `AWS_REGION`, `AWS_DEPLOY_ROLE_ARN`, `EB_APPLICATION`, `EB_ENVIRONMENT`, `EB_BUCKET`, `APP_URL`.
(You need admin rights on the repo. If the repo isn't yours, ask its owner to add you as an admin or to do this step.)

📸 **SS-65**: the Variables list. Cover the account ID inside the role ARN and bucket name.

**J-3. Settings → Environments → New environment** → name **`production`** → tick **Required reviewers** → add yourself → **Save protection rules**.

📸 **SS-66**: the `production` environment with the required reviewer rule.

**J-4. Console → IAM → Roles → `github-actions-library-deploy` → Trust relationships.**

📸 **SS-67**: the trust policy: federated `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`, subjects limited to this repository. (No AWS keys are stored in GitHub.)

**J-5. Make a small visible change** so you can see the deploy worked, e.g. change a heading in `client/src/pages/Home.jsx`. Then push everything (including the commit from A-6):
```bash
git add client/src/pages/Home.jsx
git commit -m "Home page heading tweak to test the pipeline"
git push origin main
```

**J-6. GitHub → Actions** → the running **Deploy to Elastic Beanstalk** workflow → when it pauses at `deploy`, click **Review deployments → production → Approve and deploy**. Wait until every step is green (~10 minutes; Beanstalk replaces instances one at a time).

📸 **SS-68**: the workflow run with **build** and **deploy** green (expand the *Deploy* and *Smoke test* steps).

**J-7. Console → Elastic Beanstalk → cst-library-prod → Events** (and **Application versions** in the left menu).

📸 **SS-69**: the events of the rolling deployment (batches) + the new version `v-<commit>-…`.

**J-8.** Refresh the website. Your heading change is visible. From now on: **GitHub deploys the code, and Terraform manages the infrastructure.**

---

# Phase K: Monitoring evidence (≈ 20 minutes, after the tests created some traffic)

**K-1. CloudWatch → Dashboards → `cst-library`** → time range **3h** (or 12h).

📸 **SS-70**: the dashboard with real graphs (requests, response time, CPU, database connections, SQS, Lambda).

**K-2. CloudWatch → Logs Insights** → select the log group **`/aws/elasticbeanstalk/cst-library-prod/var/log/web.stdout.log`** → paste:
```
fields @timestamp, @message
| filter @message like /api\/reservations/
| stats count() by bin(5m)
```
→ **Run query** → open the **Visualization** tab.

📸 **SS-71**: the query and its chart.

---

# Phase L: Security checks (≈ 15 minutes)

Do these in Git Bash (`cd infra` first, so `terraform output` works).

**L-1. The load balancer can't be reached directly (only through CloudFront):**
```bash
curl -m 10 -s -o /dev/null -w "%{http_code}\n" $(terraform output -raw eb_url)/api/health
```
Expected: it **times out** and prints `000`.

**L-2. The internal API is blocked without the token (WAF):**
```bash
curl -s -o /dev/null -w "%{http_code}\n" -X POST $(terraform output -raw app_url)/api/internal/jobs/daily
```
Expected: **403**.

**L-3. Covers are private:** take a cover image URL from SS-57 (it starts `https://library-covers-…`), delete everything from `?` onwards, and open it in the browser. Expected: **AccessDenied** XML.

📸 **SS-72**: the terminal with L-1 (`000`) and L-2 (`403`) **plus** the browser with the S3 *AccessDenied* page (two screenshots SS-72a / SS-72b are fine).

---

# Phase M: Demo week: switch on high availability (≈ 30 minutes + waiting)

Do this **2–3 days before the presentation**. It adds about **$4–5/day**.

**M-1.**
```bash
cd infra
terraform plan -var-file=terraform.tfvars -var-file=demo.tfvars -out=tfplan
```
Check the plan: it **adds** the replica, the cache, 4 endpoints and a NAT, and **changes in place** the database (Multi-AZ) and the Beanstalk environment (new settings). **"0 to destroy"** (or only the route being replaced).

📸 **SS-73**: the plan summary line for the demo-week change.

**M-2.**
```bash
terraform apply tfplan
```
Takes about 20–30 minutes (mostly RDS). Beanstalk then does a rolling update with the new `DATABASE_READ_URL` and `REDIS_URL`.

**M-3. Check and screenshot the upgrades (one combined screenshot or several):**
- **RDS → Databases**: `library-db` **Multi-AZ: Yes**, plus the row **`library-db-replica`** (*Replica*)
- **ElastiCache → Valkey caches**: `library-cache` *Available*
- **VPC → Endpoints**: 1 gateway (S3) + 4 interface endpoints (secretsmanager, sqs, logs, monitoring)
- **VPC → NAT gateways**: `library-nat-a` and `library-nat-b`
- Website → librarian **Dashboard → System card**: cache **redis**

📸 **SS-74**: these 5 views (save as SS-74a … SS-74e).

---

# Phase N: Failure tests (≈ 45 minutes): the strongest evidence

You need two Git Bash windows. In **window 1**, start the probe and leave it running for each test:
```bash
cd "C:/Users/HP/OneDrive/Desktop/aws-final-application/infra"
URL=$(terraform output -raw app_url)
while true; do echo "$(date +%T) $(curl -s -o /dev/null -w '%{http_code}' $URL/api/health)"; sleep 1; done
```
It prints one line per second: the time and `200` (OK).

**N-1. Lose an app server (high availability).** Probe running → console **EC2 → Instances** → select one `cst-library-prod` instance → **Instance state → Terminate** → confirm. Watch the probe: it should stay **200**. Wait ~5 minutes for Auto Scaling to launch a replacement.

📸 **SS-75a**: the probe output during the termination (all 200).
📸 **SS-75b**: **EC2 → Auto Scaling groups → the `awseb-…` group → Activity** tab (the terminate and the launch).

**N-2. Database failover (Multi-AZ).** Probe running → **RDS → `library-db` → Actions → Reboot** → tick **Reboot with failover** → **Confirm**. Count the seconds when the probe shows something other than `200` (usually 30–120 s). **That number is your measured recovery time (RTO).** Write it down.

📸 **SS-75c**: the probe output showing the gap and the recovery.
📸 **SS-75d**: **RDS → library-db → Logs & events** → *Recent events* showing the failover started and completed.

**N-3. Zero-downtime deploy.** Probe running → make another small change, commit, **push**, approve in GitHub (as in J-5 and J-6). The probe should stay **200** during the whole rolling deploy.

📸 **SS-75e**: the probe output during the deploy, with the EB **Events** next to it.

Stop the probe with **Ctrl + C**.

---

# Phase O: Cost evidence and pausing

**O-1. Pausing between work days (save your friend money).**
- Back tomorrow → leave it running.
- Away 3+ days → `cd infra && terraform destroy -var-file=terraform.tfvars` (type `yes`). When you return, run Phase E again (~45 min), then update the GitHub variable `APP_URL` (the CloudFront address changes) and redo F-6 and F-7 (the database is new).

**O-2. After the demo, turn the expensive extras off:**
```bash
cd infra
terraform plan -var-file=terraform.tfvars -out=tfplan
terraform apply tfplan
```

**O-3. Cost screenshots (for the report's cost section):**
- **Billing → Cost Explorer** → *Group by: Service* → *Filter: Tag `Project` = `cst-library`* (if your friend activated the tag in B-7) → the project dates.
- **AWS Pricing Calculator** (calculator.aws) → add the services with the sizes used (EC2 t3.micro ×2, ALB, NAT, RDS db.t4g.micro, …) for **ap-south-1** → **Export** PDF.

📸 **SS-76**: the Cost Explorer chart. (No billing access? Ask your friend for this screenshot.)
📸 **SS-77**: the Pricing Calculator summary.

---

# Phase P: Tear down (only after your marks are safe)

**P-1. Destroy the main stack:**
```bash
cd "C:/Users/HP/OneDrive/Desktop/aws-final-application/infra"
terraform destroy -var-file=terraform.tfvars
```
Type `yes`. It takes ~20–30 minutes (CloudFront is the slowest). If it stops on a security group or subnet ("DependencyViolation"), wait 5 minutes and run it again.

**P-2. Destroy the state bucket:** console → **S3** → `cst-library-tfstate-…` → **Empty** (type `permanently delete`) → then:
```bash
cd bootstrap
terraform destroy
```

**P-3. Check nothing is left:** console → **Resource Groups & Tag Editor** → **Tag Editor** → Regions: **All regions** → Resource types: **All supported** → Tag key `Project`, value `cst-library` → **Search resources**. The result should be **empty**.

📸 **SS-78**: the empty Tag Editor search.

**P-4. Clean up access:** IAM → your user → **Security credentials** → **Deactivate** and **Delete** your access key. Tell your friend they can remove `AdministratorAccess` from your user.

---

# Phase Q: Diagrams, report and presentation

**Q-1. Architecture diagram:** open the architecture lab site → **Import** `docs/architecture/library-architecture.json` → **Simulate** "Reserve a book" → export the picture as **Figure 1**.
**Q-2.** Draw **Figure 2** (reservation sequence), **Figure 3** (CI/CD pipeline: push → GitHub Actions → OIDC → S3 → Beanstalk rolling deploy → smoke test) and **Figure 4** (ER diagram from `server/src/db/schema.sql`) in draw.io.
**Q-3. Write the report** using the outline in `implementation.md` Part 17.2. Add a **"Infrastructure as Code"** section (see `DEPLOY-TERRAFORM.md` §15). Use your CAPTIONS.md lines as figure captions, and put **numbers** in the results (RTO from N-2, 1 reserved / 29 waitlisted from I-17, 0 failed requests in N-1 and N-3).
**Q-4. Presentation (~10 min):** problem → architecture (Figure 1) → **live demo** (H-2, I-4, I-6, I-8, I-9 + Email log; keep SS-42…SS-61 as a backup) → pipeline + monitoring → test results + cost → lessons learned.
**Q-5. On the day:** the stack running with `demo.tfvars`, website open, emails verified, DLQ empty, alarms OK, **no pushes to `main`**, a second browser already logged in as Student B.

---

## Screenshot checklist

| ✔ | ID | What | Step |
|---|---|---|---|
| ☐ | SS-01 | `npm run package` + 3 zips | A-7 |
| ☐ | SS-02 | `aws sts get-caller-identity` (IAM user) | B-6 |
| ☐ | SS-03 | Bootstrap apply + state bucket | C-2 |
| ☐ | SS-04 | `infra/` files + `terraform.tfvars` | D-5 |
| ☐ | SS-05 | `terraform plan` summary | E-2 |
| ☐ | SS-06 | `terraform apply` complete + outputs | E-4 |
| ☐ | SS-07 | `terraform state list` | E-6 |
| ☐ | SS-08 | SES identities Verified | F-2 |
| ☐ | SS-09 | Website on HTTPS (padlock) | F-4 |
| ☐ | SS-10 | `/api/health` | F-5 |
| ☐ | SS-11 | System card (SQS, S3) | F-8 |
| ☐ | SS-12 | VPC resource map | G-1 |
| ☐ | SS-13 | 6 subnets | G-2 |
| ☐ | SS-14 | Private route table | G-3 |
| ☐ | SS-15 | Security group list | G-4 |
| ☐ | SS-16 | `library-db` inbound | G-4 |
| ☐ | SS-17 | `library-alb` inbound (CloudFront only) | G-5 |
| ☐ | SS-18 | RDS connectivity | G-6 |
| ☐ | SS-19 | RDS configuration | G-7 |
| ☐ | SS-20 | Secret overview | G-8 |
| ☐ | SS-21 | Covers bucket private | G-9 |
| ☐ | SS-22 | Logs lifecycle rule | G-10 |
| ☐ | SS-23 | SQS queues | G-11 |
| ☐ | SS-24 | DLQ, max receives 3 | G-12 |
| ☐ | SS-25 | `library-ec2-role` policies | G-13 |
| ☐ | SS-26 | EB overview Ok | G-14 |
| ☐ | SS-27 | EB 2 instances in 2 AZs | G-15 |
| ☐ | SS-28 | EB configuration | G-16 |
| ☐ | SS-29 | EB property names (values hidden) | G-17 |
| ☐ | SS-30 | Target group 2 healthy | G-18 |
| ☐ | SS-31 | EC2 without public IP | G-19 |
| ☐ | SS-32 | Notifier Lambda + SQS trigger | G-20 |
| ☐ | SS-33 | Reminders Lambda test | G-21 |
| ☐ | SS-34 | Scheduler | G-22 |
| ☐ | SS-35 | CloudFront general | G-23 |
| ☐ | SS-36 | CloudFront behaviors | G-23 |
| ☐ | SS-37 | WAF rules | G-24 |
| ☐ | SS-38 | SNS subscription confirmed | G-25 |
| ☐ | SS-39 | Alarms | G-26 |
| ☐ | SS-40 | Budget | G-27 |
| ☐ | SS-41 | Tags (Terraform) | G-28 |
| ☐ | SS-42 | Reservation confirmation | H-2 |
| ☐ | SS-43 | Email log "Sent" | H-3 |
| ☐ | SS-44 | Email in Gmail | H-4 |
| ☐ | SS-45 | Lambda `email_sent` log | H-5 |
| ☐ | SS-46 … SS-61 | Functional tests F01–F19 | I-1 … I-16 |
| ☐ | SS-62 | Race test output | I-17 |
| ☐ | SS-63 | DLQ + alarm In alarm | I-18 |
| ☐ | SS-64 | Alarm email | I-18 |
| ☐ | SS-65 | GitHub variables | J-2 |
| ☐ | SS-66 | GitHub `production` environment | J-3 |
| ☐ | SS-67 | OIDC role trust policy | J-4 |
| ☐ | SS-68 | GitHub Actions run green | J-6 |
| ☐ | SS-69 | EB rolling deploy events + versions | J-7 |
| ☐ | SS-70 | CloudWatch dashboard | K-1 |
| ☐ | SS-71 | Logs Insights | K-2 |
| ☐ | SS-72 | Security checks (000 / 403 / AccessDenied) | L-1 … L-3 |
| ☐ | SS-73 | Demo-week plan | M-1 |
| ☐ | SS-74a–e | Multi-AZ + replica, cache, endpoints, 2 NATs, System card redis | M-3 |
| ☐ | SS-75a–e | Failure tests (instance loss, DB failover, zero-downtime deploy) | N-1 … N-3 |
| ☐ | SS-76 | Cost Explorer | O-3 |
| ☐ | SS-77 | Pricing Calculator | O-3 |
| ☐ | SS-78 | Tag Editor empty after teardown | P-3 |
