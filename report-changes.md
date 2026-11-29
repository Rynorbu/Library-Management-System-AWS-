# Report section: Changes from the proposal

Copy this section into the report (after the architecture section). Every difference between the proposal and the deployed system is listed with its reason.

## Implemented as proposed

| Proposal | Deployed |
|---|---|
| Elastic Beanstalk (Node.js + Express) across 2 AZs, Auto Scaling 2–4, ALB | ✅ Node.js 22 on Amazon Linux 2023, ASG min 2 / max 4, ALB across AZ-A and AZ-B |
| Custom VPC: public, private app and private DB subnets, IGW, NAT, security groups | ✅ 10.0.0.0/16, 6 subnets in 2 AZs; only the ALB is public |
| RDS PostgreSQL Multi-AZ | ✅ Multi-AZ primary with a synchronous standby in AZ-B (switched on for the demo period, see below) |
| RDS read replica (diagram) | ⚠️ Built into the code and Terraform, but not deployed (see change 7) |
| ElastiCache (diagram) | ✅ Valkey cache for the catalogue and availability, encrypted in transit |
| VPC interface endpoints (diagram) | ✅ Secrets Manager, SQS, CloudWatch Logs and Monitoring, plus a free S3 gateway endpoint |
| NAT Gateway in each AZ (diagram) | ✅ One per AZ, so each AZ has its own exit to the internet |
| Private S3 bucket for covers | ✅ Block Public Access on; covers are served with presigned URLs (1 hour) |
| SQS with DLQ → Lambda → SES | ✅ maxReceiveCount 3, then the DLQ; partial batch failures reported |
| EventBridge Scheduler → Lambda daily reminders | ✅ `cron(0 8 * * ? *)` in Asia/Thimphu |
| IAM roles and instance profile, Secrets Manager | ✅ Least-privilege roles; the DB password is only in Secrets Manager |
| CloudWatch logs, metrics, alarms → SNS | ✅ Dashboard `cst-library`, alarms including the email DLQ, SNS email alerts, AWS Budget |
| CI/CD to Elastic Beanstalk with rollback | ✅ GitHub Actions: **test → build → deploy**. 10 API tests run against PostgreSQL 16 first (reserve/waitlist/return, a 20-student race, no duplicate emails, verified RDS TLS); deploy only runs if they pass. OIDC (no access keys stored), rolling deployment with an additional batch, automatic rollback on failed health checks |

## Changes, with reasons

| # | Proposal | What we did instead | Why |
|---|---|---|---|
| 1 | **Route 53 + ACM certificate** | The site uses CloudFront's default domain (`*.cloudfront.net`) and its AWS-managed HTTPS certificate | We do not own a domain name. Route 53 and ACM are only needed for a custom domain. Browsers still connect over HTTPS, and adding a domain later only needs a hosted zone, an ACM certificate in us-east-1 and an alias record: no change to the application. |
| 2 | **AWS WAF on the ALB** | AWS WAF is attached to **CloudFront** (web ACL `library-cdn`) | Bad requests are blocked at the edge location, before they reach our VPC in Mumbai, so they never use ALB or EC2 capacity. The ALB's security group only accepts traffic from CloudFront's servers (the AWS-managed prefix list `com.amazonaws.global.cloudfront.origin-facing`), so nobody can go around WAF. Rules: AWS common rule set, SQL-injection rule set, a rate limit per IP, and a rule that blocks the internal API without its token. |
| 3 | **Amazon CloudFront** was in the diagram, but not in the service list | Used as the single entry point (HTTPS, caching of the React build) | Gives HTTPS without a domain (change 1) and is where WAF sits (change 2). |
| 4 | **Cognito (optional)** | Not used; the app has its own sign-in with bcrypt-hashed passwords and signed JWTs | It was optional in the proposal. The app's roles (student, librarian) and account deactivation were simpler to keep in our own database. |
| 5 | GitHub Actions **or** CodePipeline | GitHub Actions | The code is already on GitHub, and OIDC means no long-lived AWS keys are stored anywhere. |
| 6 | Not in the proposal | **Terraform** (Infrastructure as Code) builds the whole stack | The deployment is repeatable and documented, and the account is easy to clean up after the project. |
| 7 | **RDS read replica** in AZ-B | Not deployed | The project runs in a sponsored account on the **AWS Free plan**, which limits the number of RDS instances. Creating the replica failed with `InstanceQuotaExceeded: You reached the maximum number of instances available with free plan accounts`. The feature is fully implemented: Terraform creates the replica with `enable_read_replica = true`, and the app sends read-only catalogue queries to `DATABASE_READ_URL` when it is set (`server/src/db/index.js`). On a paid account it is one setting. Availability is still covered by the **Multi-AZ standby**. |
| 8 | Multi-AZ RDS, ElastiCache, interface endpoints and a second NAT always on | These run in the demo and assessment period (`demo.tfvars`); outside it the stack runs a cheaper configuration | Cost control, as planned in the proposal ("scale down after each lab"). The same Terraform code switches them on and off with one command, and the stack can also be paused overnight (`pause.ps1` / `resume.ps1`). |
| 9 | **SES production access** ("request production access early") | SES stays in the **sandbox**; the sender and the demo recipients are verified identities | A sandbox account can only send to verified addresses, which is enough for the demo. Production access is a manual AWS review of the account owner's use case (the account is sponsored, not ours). Mails to unverified addresses fail, are retried 3 times and land in the dead-letter queue, where the `library-email-dlq` alarm reports them: we used exactly this in the failure test. Going live only needs the production-access request: no code change. |

## Cost control (from the proposal's risk slide)

- AWS Budget `cst-library-monthly` emails an alert before the limit.
- One Terraform command switches the demo extras on or off.
- `pause.ps1` scales the servers to 0, removes the NAT Gateway and stops RDS overnight (all data kept); `resume.ps1` brings everything back.
