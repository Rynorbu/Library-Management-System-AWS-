# Quick guide: how to open the app and every AWS service

Use this page to find things. For the full recording script, see `video-demo.md`.

---

## 0. First: turn the system on (only if you paused it)

The app does not work while it is paused. Open **PowerShell** and paste:

```powershell
cd "C:\Users\HP\OneDrive\Desktop\aws-final-application\infra"
.\resume.ps1
```

- At the Terraform question, check it says **`4 to add, 1 to change, 0 to destroy`**, then type **`yes`**.
- Wait 10–15 minutes until it prints **RUNNING again** in green.

When you finish for the day, run `.\pause.ps1` to stop the costs.

---

## 1. Open the application

**1.1** Open Chrome and go to **`https://d2cv9uchj7nxsw.cloudfront.net`**

**1.2** Sign in from the top right (**Sign in**):

| Who | Email | What they can do |
|---|---|---|
| Librarian | `librarian@cst.edu.bt` | everything |
| Tashi (student) | `02230297.cst+studenta@rub.edu.bt` | reserve, waitlist, renew |
| Karma (student) | `02230297.cst+studentb@rub.edu.bt` | reserve, waitlist, renew |

**1.3** Tip: use 3 separate windows so you don't have to keep signing in and out:
- normal Chrome for **Tashi**
- Chrome Incognito (**Ctrl + Shift + N**) for the **librarian**
- Microsoft Edge for **Karma**

**1.4** Where each feature is, using the menu at the top of the page:

| I want to… | Sign in as | Click |
|---|---|---|
| Search books | anyone | **Catalogue** → type in the search box |
| Reserve a book | student | **Catalogue** → the book → **Reserve a copy** |
| Join a waitlist | student | the book (0 available) → **Join the waitlist** |
| See my holds and loans | student | **My Library** |
| See my notifications | student | 🔔 bell icon, top right |
| See statistics, run daily jobs | librarian | **Dashboard** (button **Run daily jobs now**) |
| Check out or check in a book | librarian | **Circulation** → tabs **Ready for pickup** / **Active loans** |
| Lend a book without a reservation | librarian | **Circulation** → **Walk-in checkout** |
| Add, edit or delete a book | librarian | **Books** → **Add book** / ✏️ / 🗑️ |
| Deactivate a student | librarian | **Members** → **Deactivate** |
| See every email sent | librarian | **Emails** |

---

## 2. Open the AWS console

**2.1** Go to **`https://console.aws.amazon.com`** → **IAM user** → sign in with your friend's account details.
⚠️ Never show the account ID or your password on screen.

**2.2** At the top right, check the region says **Asia Pacific (Mumbai)**. If not, click it and choose **Asia Pacific (Mumbai) ap-south-1**.
(CloudFront and WAF are global. AWS switches those by itself.)

**2.3** To open any service: click the **search bar at the top** → type the service name → click it.

---

## 3. Where each service is, and what it does in our app

Do each row this way: **search the name** → **follow the clicks** → **show the thing in the last column**.

### Front door (how users reach the app)

| Service | Search | Then click | What to show / what it does |
|---|---|---|---|
| **CloudFront** | `CloudFront` | **Distributions** → the one with `d2cv9uchj7nxsw.cloudfront.net` | the domain name: the HTTPS address of the website |
| **WAF** | `WAF` | **Web ACLs** → region dropdown **Global (CloudFront)** → **library-cdn** → **Rules** tab | 4 rules that block attacks, SQL injection, too many requests and the internal API |
| **Load Balancer** | `EC2` | left **Load Balancers** → the `awseb-…` one | it shares the traffic between the 2 servers |

### Servers (where the app runs)

| Service | Search | Then click | What to show / what it does |
|---|---|---|---|
| **Elastic Beanstalk** | `Elastic Beanstalk` | **Environments** → **cst-library-prod** | Health **Green**; it runs our Node.js app |
| **EC2** | `EC2` | left **Instances** | 2 `cst-library-prod` servers in **ap-south-1a** and **ap-south-1b**, with no public IP |
| **Auto Scaling** | `EC2` | left **Auto Scaling groups** → `awseb-…` → **Activity** tab | min 2, max 4; it replaces a broken server by itself |
| **VPC** | `VPC` | left **Your VPCs** / **Subnets** / **NAT gateways** | public, app and database subnets in 2 zones |

### Data

| Service | Search | Then click | What to show / what it does |
|---|---|---|---|
| **RDS** | `RDS` | **Databases** → **library-db** | Engine **PostgreSQL**; **Connectivity & security** → **Publicly accessible: No**; **Monitoring** tab = graphs |
| **Secrets Manager** | `Secrets Manager` | **library/db** | the database password is kept here. ⚠️ **Never** click *Retrieve secret value* |
| **S3** | `S3` | **General purpose buckets** → `library-covers-…` → **covers/** | the book cover pictures, in a private bucket |

### Emails

| Service | Search | Then click | What to show / what it does |
|---|---|---|---|
| **SQS** | `SQS` | **library-notifications** → **Lambda triggers** tab | the email queue; `library-notifier` **Enabled** |
| **SQS (failed)** | `SQS` | **library-notifications-dlq** | emails that failed 3 times end up here |
| **Lambda (emails)** | `Lambda` | **library-notifier** → **Monitor** tab → **View CloudWatch logs** | it takes each message and sends the email |
| **SES** | `SES` | **Account dashboard** / **Identities** | sends the email; the verified addresses |

### Daily 8 AM jobs

| Service | Search | Then click | What to show / what it does |
|---|---|---|---|
| **EventBridge** | `EventBridge` | left **Scheduler → Schedules** → **library-daily** | `cron(0 8 * * ? *)`, **Asia/Thimphu** = every day 8 AM |
| **Lambda (daily)** | `Lambda` | **library-daily-reminders** → **Test** tab → **Test** | it sends reminders and ends old holds |

### Watching and alerts

| Service | Search | Then click | What to show / what it does |
|---|---|---|---|
| **CloudWatch Dashboard** | `CloudWatch` | left **Dashboards** → **cst-library** (time **1h**) | all the graphs on one page |
| **CloudWatch Alarms** | `CloudWatch` | left **Alarms → All alarms** | `library-…` alarms, normally **OK** |
| **CloudWatch Logs (app)** | `CloudWatch` | **Logs → Log groups** → search `web.stdout` → open it → **Search log group** | every request to the app, e.g. filter `register` or `reservations` |
| **CloudWatch Logs (emails)** | `CloudWatch` | **Logs → Log groups** → `/aws/lambda/library-notifier` → newest stream | filter `email_sent` or `email_failed` |
| **Logs Insights** | `CloudWatch` | **Logs → Logs Insights** → pick `web.stdout` log group → **Run query** | search the logs of both servers at once |
| **SNS** | `SNS` | **Topics** → **library-alerts** | sends the alarm emails to you |
| **Budgets** | `Budgets` | **cst-library-monthly** | emails you if the cost gets too high |

### Deployment

| Service | Where | What it does |
|---|---|---|
| **Terraform** | the `infra/` folder | built all of the above with code |
| **GitHub Actions** | GitHub repo → **Actions** tab | deploys new code automatically (IAM role `github-actions-library-deploy`) |

---

## 4. The demo order, in one look (app → AWS → app)

| # | Do in the app | Then show in AWS | Back in the app |
|---|---|---|---|
| 1 | Open the home page | **CloudFront** | same address |
| 2 | Tashi **Join**s, searches *Clean Code* | **CloudWatch Logs** (`register`), **Secrets Manager**, **RDS** | the book page |
| 3 | Tashi clicks **Reserve a copy** | **SQS** → **Lambda** log `email_sent` | **Emails: Sent**, Outlook inbox, 🔔 |
| 4 | Karma **Join the waitlist**; librarian **Check out**, then **Check in** | **Lambda** log, **SES** dashboard | Karma gets the book + email |
| 5 | Librarian **Add book** with a cover | **S3** `covers/` | the cover on the book page |
| 6 | **Walk-in checkout**, **Deactivate** | **Logs Insights** | **Emails** list |
| 7 | **Run daily jobs now** | **EventBridge**, **Lambda Test** | **Emails** / Dashboard |
| 8 | 30-student test in Git Bash | **RDS** graphs, `email_failed`, **DLQ**, **Alarm**, **SNS** email | app still works |
| 9 | Website probe in Git Bash | terminate 1 **EC2**, **WAF**, **Auto Scaling** | still 200 |
| 10 | – | **CloudWatch Dashboard**, alarms OK | home page, thank you |

The exact clicks and the words to say for each step are in `video-demo.md`, Chapters 1–10.

---

## 5. If something doesn't work

| Problem | Fix |
|---|---|
| Website doesn't load | The system is paused. Run `.\resume.ps1` (Section 0). |
| Can't find a service | Check the region at the top right is **Asia Pacific (Mumbai)**. |
| Elastic Beanstalk says *"The quota has been exceeded"* | Refresh the page. It's a console problem; the app is fine. |
| Email stays **In SQS** | Only `+studenta` and `+studentb` can get emails (SES sandbox). |
| A graph is empty | Wait 3–5 minutes, set the time to **1h**, refresh. |
