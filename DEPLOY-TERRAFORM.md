# Deploy with Terraform: full instructions

Build the whole CST Library architecture in AWS **with Terraform**, from your laptop, as your IAM user, in **ap-south-1 (Mumbai)**.

- **Code:** `infra/` (main stack) and `infra/bootstrap/` (state bucket)
- **This file:** the step-by-step deployment
- `implementation.md`: the console guide. Use it for **what each setting means**, for the **screenshots** (S01–S57) and for **testing** (Part 15). Terraform replaces its build steps (Parts 4–14).
- `improvement.md`: why the design is like this

> **Working in your friend's account:** agree a spending limit with them first. Everything Terraform creates is tagged `Project = cst-library` and `ManagedBy = terraform`. `terraform destroy` removes exactly what it created, and nothing of your friend's.

---

## 0. What Terraform builds

| File | Builds | Diagram |
|---|---|---|
| `network.tf` | VPC 10.0.0.0/16, 6 subnets (/19) in 2 AZs, IGW, NAT (1, or 2 in demo week), route tables, S3 gateway endpoint, interface endpoints (demo week) | VPC, subnets, IGW, NAT, endpoints |
| `security_groups.tf` | `sg-alb` (CloudFront only), `sg-app`, `sg-db`, `sg-cache`, `sg-endpoints` | security-group tiers |
| `database.tf` | RDS PostgreSQL 16 (Multi-AZ + read replica in demo week), DB secret in Secrets Manager, ElastiCache Valkey (demo week) | RDS primary / standby / replica, ElastiCache, Secrets Manager |
| `storage.tf` | S3: covers (private), logs (→ Glacier), artifacts (app bundles) | S3 |
| `messaging.tf` | SQS queue + DLQ, SES email identities | SQS, DLQ, SES |
| `iam.tf` | least-privilege roles: EC2 instance, EB service, 2 Lambdas, Scheduler | IAM |
| `beanstalk.tf` | Elastic Beanstalk app + environment: ALB, Auto Scaling 2–4, Node.js 22, rolling deploys, managed updates, logs | EB, ALB, EC2 Auto Scaling |
| `lambda.tf` | notifier Lambda (SQS trigger) + reminders Lambda + EventBridge Scheduler 08:00 Asia/Thimphu | Lambda, EventBridge |
| `cdn.tf` | CloudFront (HTTPS, `/assets/*` cached) + WAF (us-east-1) | CloudFront, WAF |
| `monitoring.tf` | SNS email, 7 CloudWatch alarms, dashboard `cst-library`, AWS Budget | CloudWatch, SNS, Budgets |
| `cicd.tf` | GitHub OIDC provider + deploy role (no AWS keys in GitHub) | GitHub Actions |

**Time:** about 2–3 hours the first time (most of it waiting: RDS ~10 min, CloudFront ~5–10 min, Elastic Beanstalk ~15 min).
**Cost:** about **$3/day** while running. `demo.tfvars` adds about **$4–5/day**. Plan for **$40–55 in total**, and destroy on long breaks (section 12).

**No domain needed:** users get HTTPS on `https://dxxxx.cloudfront.net`. Route 53 + ACM are left out. Say so under "Changes from the proposal" in the report.

---

## 1. Install the tools (once)

| Tool | Check | Notes |
|---|---|---|
| Terraform ≥ 1.10 | `terraform version` | Already installed on this laptop (1.13.3) |
| AWS CLI v2 | `aws --version` | This laptop has CLI **v1** (works for this guide). v2 is recommended: https://aws.amazon.com/cli/ |
| Node.js 22 | `node -v` | Builds the app bundle |
| Git + GitHub CLI (optional) | `git --version`, `gh --version` | |

---

## 2. Check your IAM user can run Terraform

Terraform creates **IAM roles**, an **OIDC provider**, VPCs, RDS, Elastic Beanstalk, CloudFront, WAF and more. In practice your IAM user needs **`AdministratorAccess`** (ask your friend; they can remove it after the project).
- Check: console → **IAM → Users → your user → Permissions**.
- Narrower list: `implementation.md` Appendix D. `IAMFullAccess` is required either way, because Terraform creates roles.

---

## 3. Give the AWS CLI your IAM user's keys

The keys saved on this laptop (`~/.aws/credentials`) are old and **invalid**, and the saved region is wrong (`ap-southeast-1`). Replace them:

1. Console → top-right your user → **Security credentials** → **Access keys → Create access key** → *Command Line Interface (CLI)* → tick the confirmation → **Create** → copy both values. (If "access denied", ask your friend to create it for you.)
2. In Git Bash:
   ```bash
   aws configure
   # AWS Access Key ID:     <paste>
   # AWS Secret Access Key: <paste>
   # Default region name:   ap-south-1
   # Default output format: json
   aws sts get-caller-identity
   ```
   The output must show `"Arn": "arn:aws:iam::<account>:user/<your-user>"`.
3. **Never commit or share these keys.** Delete the access key at the end of the project (IAM → your user → Security credentials).

> **If your friend enforces MFA for CLI use**, get temporary credentials first:
> `aws sts get-session-token --serial-number arn:aws:iam::<account>:mfa/<your-user> --token-code <6 digits>`
> Then export `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_SESSION_TOKEN` from the result.

---

## 4. Build the application bundle

Terraform uploads the zips from `build/`, so build them first:
```bash
cd "C:/Users/HP/OneDrive/Desktop/aws-final-application"
npm run setup
npm run package
ls build/        # library-app.zip  lambda-notifier.zip  lambda-reminders.zip
grep "file:\.\." server/package.json   # must print nothing
```

**Recommended code change before deploying (improvement C6):** CloudFront sits in front of the ALB, so in `server/src/app.js` change
`app.set('trust proxy', 1);` → `app.set('trust proxy', 2);` and run `npm run package` again. Otherwise the login rate limiter sees CloudFront's IP instead of the user's.

> The database password is a Terraform-generated secret **without automatic rotation**, so improvement **C1 is not needed** for this deployment.

---

## 5. Create the Terraform state bucket (bootstrap, once)

Terraform keeps its "memory" of what it built (the **state**) in an S3 bucket, encrypted and versioned, with locking.
```bash
cd infra/bootstrap
terraform init
terraform apply          # type: yes
```
Output: `state_bucket = "cst-library-tfstate-<account-id>"`. Keep the `terraform.tfstate` file in this folder (it's git-ignored; it tracks only this bucket).

📸 **T1**: the terminal showing `Apply complete!` + `state_bucket` (hide the account ID).

---

## 6. Configure the main stack

```bash
cd ..                                   # now in infra/
cp backend.hcl.example backend.hcl
cp terraform.tfvars.example terraform.tfvars
```

**6.1 `backend.hcl`:** set `bucket` to the bootstrap output, region `ap-south-1`.

**6.2 `terraform.tfvars`:** fill in:

| Variable | What to put |
|---|---|
| `eb_cname_prefix` | A unique name. Check it's free: `aws elasticbeanstalk check-dns-availability --cname-prefix cst-library-<yourname> --region ap-south-1` → `"Available": true` |
| `ses_sender_email` | Your Gmail (the "From" address) |
| `ses_recipient_emails` | Demo addresses, e.g. `you+studenta@gmail.com`, `you+studentb@gmail.com`, `you+librarian@gmail.com` |
| `alert_email` | Where alarm/budget emails go (you, or you + your friend) |
| `create_github_oidc_provider` | Check first: `aws iam list-open-id-connect-providers`. If the list already contains `token.actions.githubusercontent.com`, set **false**. |
| `enable_budget` | `true`. If the plan or apply fails with `AccessDenied` on budgets, set `false` (your friend can create it in the console). |

These two files are git-ignored. Never commit them.

---

## 7. Deploy

### 7.1 Initialise
```bash
terraform init -backend-config=backend.hcl
```
Expect `Terraform has been successfully initialized!` (it downloads the AWS provider the first time).

### 7.2 Plan (read it before applying)
```bash
terraform plan -var-file=terraform.tfvars -out=tfplan
```
Check the last line: roughly **`Plan: 80–100 to add, 0 to change, 0 to destroy.`** Scroll up and confirm that every name starts with `library`, `cst-library` or `github-actions-library`, and that **nothing says `destroy`** (that would mean it touches something that already exists).

📸 **T2**: the end of the plan (the `Plan: … to add` line).

### 7.3 Apply
```bash
terraform apply tfplan
```
This takes **30–45 minutes**. The order, so you know it isn't stuck:
1. VPC, subnets, security groups, S3, SQS, IAM, SES (1–2 min)
2. NAT Gateway (~2 min), RDS (~10 min), CloudFront (~5–10 min), WAF
3. Elastic Beanstalk environment (~10–15 min: it launches 2 instances, runs `npm install`, passes the `/api/health` check)
4. Lambdas, Scheduler, alarms, dashboard, budget

When it finishes:
```bash
terraform output
```

📸 **T3**: `Apply complete! Resources: N added` + the outputs (`app_url`, `github_actions_variables`). Hide the account ID.

> If the apply stops with an error, read section 13, fix it, and run the same `terraform plan … -out=tfplan` + `terraform apply tfplan` again. Terraform continues from where it stopped.

---

## 8. Click the confirmation emails (right after apply)

AWS sends these to your inbox:

| Email | From | Action |
|---|---|---|
| "Amazon Web Services – Email Address Verification Request" (one per address) | SES | Click each link (sender + every recipient) |
| "AWS Notification - Subscription Confirmation" | SNS | Click **Confirm subscription** |

Check: SES → **Identities** all *Verified*. SNS → `library-alerts` → subscription *Confirmed*.
Optional: SES → **Account dashboard → Request production access** (then any recipient works).

---

## 9. Check it works

1. `terraform output -raw app_url` → open it, e.g. `https://d1abc23xyz.cloudfront.net`. The library home page with the demo books appears.
2. `<app_url>/api/health` → `{"status":"ok","db":"up",...}`
3. The EB URL (`terraform output eb_url`) should **time out**. The ALB only accepts CloudFront, by design.
4. Log in as `librarian@cst.edu.bt` / `Password@123` → **Account → change the password immediately**.
5. Register students with your verified `+studenta` / `+studentb` addresses. Use the librarian's **Members** page to make `+librarian` a librarian.
6. Student A → reserve a book → librarian **Email log** shows *In SQS → Sent* → the email arrives (check Spam).
7. Librarian **Dashboard → System card**: email **SQS**, covers **S3**.

Console checks: **Elastic Beanstalk → cst-library-prod** Health *Ok*, 2 instances in 2 AZs; **CloudWatch → Alarms** all *OK*.

---

## 10. CI/CD: GitHub Actions deploys every push to `main`

Terraform created the OIDC provider and the role `github-actions-library-deploy`. Now connect GitHub.

### 10.1 Fix the workflow (`.github/workflows/deploy.yml`)
1. Replace
   `--description "${{ github.event.head_commit.message || 'manual deploy' }}" | head -c 0`
   with
   `--description "commit ${GITHUB_SHA::7}" > /dev/null`
   (commit messages with quotes or > 200 characters break the old line).
2. `node-version: 20` → `node-version: 22`.
3. Optional but good for marks: a `test` job before `build` (improvement C4).

### 10.2 Set the GitHub variables
```bash
terraform output github_actions_variables
```
GitHub → repo → **Settings → Secrets and variables → Actions → Variables → New repository variable**. Add each one: `AWS_REGION`, `AWS_DEPLOY_ROLE_ARN`, `EB_APPLICATION`, `EB_ENVIRONMENT`, `EB_BUCKET`, `APP_URL`.
**Settings → Environments → New environment `production`** → *Required reviewers* = you.

(You need admin rights on the repo. If the repo isn't yours, ask its owner to add you or to set these.)

### 10.3 Lock the role to this exact repository (optional, recommended)
GitHub's newer tokens include numeric IDs. Get them:
```bash
curl -s https://api.github.com/repos/Rynorbu/Library-Management-System-AWS- | grep -E '"id"' | head -2
```
The first `id` = repo id, the second = owner id. Add them to `terraform.tfvars` as `github_repo_id` and `github_owner_id`, then plan + apply. Without them (`"*"`), the classic `repo:Rynorbu/Library-Management-System-AWS-:…` match still restricts the role to this repo.

### 10.4 Run it
Commit the workflow fix → push to `main` → GitHub **Actions** → approve the `production` deployment → watch *Deploy* and *Smoke test* go green. EB → **Events** shows the rolling deploy.

> From now on, **GitHub deploys the code** and **Terraform manages the infrastructure**. Terraform ignores later app versions and Lambda code (`ignore_changes`), so a `terraform apply` won't roll back what GitHub deployed.

---

## 11. Demo week: turn on the high-availability features

2–3 days before the presentation:
```bash
terraform plan  -var-file=terraform.tfvars -var-file=demo.tfvars -out=tfplan
terraform apply tfplan
```
This adds **RDS Multi-AZ**, a **read replica**, **ElastiCache**, **4 interface endpoints** and a **second NAT** (~20–30 min, mostly RDS). Elastic Beanstalk gets `DATABASE_READ_URL` and `REDIS_URL` automatically (rolling update).
Check: Librarian **System card** shows cache **redis**; RDS shows *Multi-AZ: Yes* + the replica.

Then run the failure tests (`implementation.md` 15.3–15.6). After the demo, go back to the cheaper setup:
```bash
terraform plan -var-file=terraform.tfvars -out=tfplan && terraform apply tfplan
```

---

## 12. Pause between work days, and destroy at the end

| Situation | Do |
|---|---|
| Back tomorrow | Leave it running (~$3/day) |
| Away 3+ days | `terraform destroy -var-file=terraform.tfvars` (~20 min). Later `terraform apply` again (~40 min). The database is re-seeded, and the **CloudFront URL changes**, so update the GitHub variable `APP_URL`. |
| Project finished (after marks) | Destroy the stack, then the state bucket (below) |

**Final teardown:**
```bash
cd infra
terraform destroy -var-file=terraform.tfvars          # type: yes
cd bootstrap
# the state bucket is versioned: empty it first (console: S3 -> bucket -> Empty), then
terraform destroy
```
Check: console → **Resource Groups & Tag Editor** → regions *All* → tag `Project = cst-library` → **no resources**. Delete your IAM access key, and tell your friend.

---

## 13. Troubleshooting

| Error | Fix |
|---|---|
| `no valid credential sources` / `InvalidClientTokenId` | Section 3: `aws configure` with your new key; `aws sts get-caller-identity` |
| `AccessDenied … iam:CreateRole` (or any service) | Your IAM user lacks permissions → section 2 |
| `Error: … filemd5 … no such file` | Run `npm run package` first (section 4) |
| `DNS name … is not available` (EB `cname_prefix`) | Choose another `eb_cname_prefix` (check availability, section 6.2) |
| `EntityAlreadyExists: Provider with url https://token.actions.githubusercontent.com already exists` | Set `create_github_oidc_provider = false` |
| `AccessDenied` on `budgets` | `enable_budget = false` |
| `VpcLimitExceeded` / `AddressLimitExceeded` | Mumbai already has 5 VPCs / 5 Elastic IPs in this account → ask your friend, or request a quota increase |
| EB apply fails: *"Environment health … Severe"* / timeout | Console → Elastic Beanstalk → **Events** and **Logs → Last 100 lines**. Common causes: an old bundle (rebuild), the database not reachable. Fix it, then plan + apply again. If Terraform says the environment is **tainted**, the next apply recreates it. |
| `Error acquiring the state lock` | Another apply is running, or one crashed. Wait, or `terraform force-unlock <LOCK_ID>` (only if you're sure nothing is running). |
| ElastiCache: engine `valkey` not supported | In `database.tf` set `engine = "redis"` and `engine_version = "7.1"` |
| CloudFront shows 502/504 just after apply | EB is still starting. Wait for Health *Ok*. |
| Emails stay "In SQS" | SES identities not verified yet (section 8), or check `/aws/lambda/library-notifier` logs |
| Login returns 429 | Set `trust proxy` to 2 (section 4) and redeploy |
| `destroy` hangs on security groups / subnets | Elastic Beanstalk or Lambda network interfaces are still being released. Wait 5–10 min and run `destroy` again. |
| GitHub: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | The variable `AWS_DEPLOY_ROLE_ARN` is wrong, the job isn't using `environment: production`, or 10.3 IDs are wrong (set them back to `"*"`) |

Useful: `terraform state list` (everything Terraform manages), `terraform output`, `terraform plan` (shows drift if someone changed something in the console).

---

## 14. Screenshots

The console screenshots in `implementation.md` (S01–S57) still apply: Terraform built the same resources, so open each console page and capture it. Add these Infrastructure-as-Code screenshots:

| ID | What |
|---|---|
| T1 | Bootstrap `Apply complete!` + state bucket |
| T2 | `terraform plan` summary (`Plan: N to add`) |
| T3 | `terraform apply` complete + outputs |
| T4 | S3 state bucket → `cst-library/terraform.tfstate` (versioning on) |
| T5 | `terraform state list` (the list of managed resources) |
| T6 | The `infra/` folder in VS Code (file structure) |
| T7 | Demo-week apply (`-var-file=demo.tfvars`) showing the in-place changes |
| T8 | A resource's **Tags** tab showing `ManagedBy = terraform` |

Name conflicts: the console guide's S15 role is `library-ec2-role` here, S29 schedule `library-daily`, and the Lambdas are `library-notifier` and `library-daily-reminders`.

---

## 15. What to write in the report about Terraform

- **Section "Deployment & configuration":** the whole infrastructure is code. 11 files map one-to-one to the architecture (table in section 0). Remote state in S3 with versioning and locking. Same commands rebuild it in about 40 minutes. Demo-week scaling is a variable file (`demo.tfvars`), not manual clicks.
- **Short code excerpts (5–15 lines each)**, explained:
  - `security_groups.tf`: the ALB accepts only the CloudFront prefix list
  - `iam.tf`: `app_access`, the least-privilege policy
  - `beanstalk.tf`: the `eb_settings` for private subnets, rolling deploys and managed updates
  - `cdn.tf`: the WAF rule blocking `/api/internal/*` without the token
  - `cicd.tf`: the OIDC trust (no stored keys)
- **Separation of concerns:** Terraform owns infrastructure; GitHub Actions owns application releases (`ignore_changes`).
- **Lessons learned:** e.g. a circular dependency (CloudFront ↔ EB `APP_URL`) solved by using the predictable EB domain name as the CloudFront origin; WAF body-size rule set to *count* so cover uploads work.
