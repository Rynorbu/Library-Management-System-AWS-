# Presentation Notes and Panel Q&A: CST Library Reservation System

Read this before the presentation. Part 1 is the story to tell. Part 2 is the facts to remember. Part 3 is the questions the panel is likely to ask, with short answers you can say out loud.

> Never show the AWS account ID, passwords, secret values or access keys on screen.

---

## Part 1: The story (what to say in 2 minutes)

1. **Problem.** At CST, students walk to the library without knowing if a book is available. Popular books cause arguments about who was first, and librarians track waitlists by hand.
2. **Solution.** A web app where students search the catalogue, reserve a book, and join a waitlist when no copies are free. They get an email when a copy is ready. Librarians check books out, take them back, and manage the catalogue.
3. **Cloud design.** The app runs on AWS in Mumbai (ap-south-1), across **two Availability Zones**, so losing one server or one data centre does not take the site down.
4. **The hard part.** If 30 students reserve the last copy at the same second, exactly one must get it. We solved this with **database row locks** and proved it with a test.
5. **Automation.** The whole infrastructure is **Terraform** code (127 resources). Every push to GitHub runs **tests, then build, then deploy**, with automatic rollback if the new version is unhealthy.

---

## Part 2: Key facts to remember

### The request path (say it in this order)
**User → CloudFront (+ WAF) → ALB → EC2 (Elastic Beanstalk, 2 AZs) → ElastiCache / RDS**

| Layer | Service | Key details |
|---|---|---|
| Edge | **CloudFront** | HTTPS on the default `*.cloudfront.net` domain; caches the React build |
| Edge security | **AWS WAF** (`library-cdn`) | AWS common rules, SQL-injection rules, rate limit of 3000 requests per IP, blocks `/internal` without a token |
| Load balancer | **ALB** | In the public subnets of both AZs; its security group only allows the **CloudFront prefix list**, so nobody can bypass WAF |
| Compute | **Elastic Beanstalk** | Node.js 22 on Amazon Linux 2023, t3.micro, Auto Scaling **min 2 / max 4**, scale out at 70% CPU and in at 25%, IMDSv2 required |
| Database | **RDS PostgreSQL 16** | db.t4g.micro, **Multi-AZ** (primary in 1a, standby in 1b), gp3 20 GiB, encrypted, TLS verified with the RDS CA bundle |
| Cache | **ElastiCache (Valkey 8)** | Catalogue and availability cache; TLS and encryption at rest |
| Files | **S3** | Private bucket for book covers, Block Public Access on, **presigned URLs** valid for 1 hour |
| Messaging | **SQS** `library-notifications` | Visibility timeout 180 s, 4-day retention, after **3 failed tries** → **DLQ** (kept 14 days) |
| Email worker | **Lambda** `library-notifier` | Node.js 22, arm64; reads SQS and sends through **SES** |
| Scheduled job | **EventBridge Scheduler** → Lambda `library-daily-reminders` | `cron(0 8 * * ? *)` Asia/Thimphu, so 8 AM every day; 2 retries |
| Email | **SES** | Sandbox mode with verified addresses |
| Secrets | **Secrets Manager** | DB password and JWT secret; nothing in code |
| Monitoring | **CloudWatch + SNS** | Dashboard `cst-library`, 7 alarms (including the email DLQ alarm), email alerts through SNS `library-alerts` |
| Cost | **AWS Budgets** | `cst-library-monthly`, alert before $50 |
| Access | **IAM** | 6 least-privilege roles; GitHub uses **OIDC**, so no AWS keys are stored in GitHub |
| IaC | **Terraform** | 127 resources; `demo.tfvars` switches the extras on |
| CI/CD | **GitHub Actions** | test → build → deploy; rolling with an additional batch; automatic rollback |

### Network (VPC 10.0.0.0/16)
- **6 subnets (/19)**, 3 in each AZ: public, private-app and private-db.
- **Public subnets:** ALB and NAT Gateways only. Internet Gateway attached.
- **Private app subnets:** EC2 servers. Each AZ has its **own NAT Gateway**, so one AZ failing does not cut the other off from the internet.
- **Private DB subnets:** RDS and ElastiCache. The route table is **local only**, with no internet route at all.
- **VPC endpoints:** an S3 gateway endpoint (free), plus interface endpoints for Secrets Manager, SQS, CloudWatch Logs and Monitoring. AWS traffic stays inside the AWS network.

### Security groups (chain of trust)
- **ALB SG:** allows 80/443 only from the CloudFront prefix list.
- **App SG:** allows 8080 only from the ALB SG.
- **DB SG:** allows 5432 only from the App SG.
- **Cache SG:** allows the Redis port only from the App SG.
- **Endpoint SG:** allows 443 only from the App SG.

Each layer only accepts traffic from the layer in front of it.

### Library rules (from `server/src/config.js`)
- Pickup window **48 hours** after a copy is held for you.
- Loan period **14 days**.
- Maximum **5 active reservations** per student.
- **1 renewal**, and none if someone is waiting for the book.
- Students cannot sign up as librarians.

### App patterns to mention
- **Row locks (`SELECT … FOR UPDATE`):** stop two students getting the same copy.
- **Transactional outbox:** the reservation and its email record are saved in the **same transaction**, then sent to SQS. No email is lost, and none is sent for a reservation that failed.
- **`FOR UPDATE SKIP LOCKED` retry:** two servers retrying at the same time never send the same email twice. A test proves this.
- **Waitlist promotion:** when a book is returned, the next person in the queue gets it automatically and is emailed.
- **Passwords** are hashed with bcrypt, and logins use signed **JWTs**.
- **Trust proxy 2:** the app sits behind CloudFront and the ALB, so it reads the real client IP for rate limiting.

### Testing
- **10 automated API tests** run against real PostgreSQL 16 in CI, and a failing test stops the deploy. They cover:
  - login and roles
  - the full reserve → waitlist → checkout → return flow
  - a **20-student race**
  - no duplicate emails
  - verified TLS
- **Failure tests:**
  - terminate an EC2 instance: the ASG replaces it and the site stays up
  - send mail to an unverified address: it lands in the DLQ and the alarm fires
- **Load test:** 30 students reserving at once. Fill in your own result here: `[[result]]`.

### Changes from the proposal (be ready to defend them)
1. **No Route 53/ACM:** we don't own a domain; CloudFront gives HTTPS.
2. **WAF on CloudFront, not the ALB:** attacks are blocked at the edge before they reach our VPC.
3. **CloudFront added** as the single entry point.
4. **No Cognito** (it was optional): we use our own JWT and bcrypt sign-in.
5. **GitHub Actions** instead of CodePipeline: the code is on GitHub, and OIDC means no stored keys.
6. **Terraform added.**
7. **No read replica:** the Free plan refuses it (`InstanceQuotaExceeded`). The code and Terraform support it, so it is one setting on a paid account.
8. **Demo extras** (Multi-AZ, cache, endpoints, second NAT) are on only during the demo period, to control cost.
9. **SES stays in the sandbox:** production access needs an AWS review of the account owner.

---

## Part 3: Expected panel questions and answers

### A. Architecture and design

**Q1. Why did you choose Elastic Beanstalk instead of plain EC2, ECS or Lambda?**
Elastic Beanstalk gives us the ALB, Auto Scaling, health checks, rolling deployments and rollback without building them by hand. The servers are still real EC2 instances in our own VPC, so we keep full control of the network. ECS would need container skills and more setup. Lambda is a poor fit for a long-running Express app with database connections. We still use Lambda where it fits: for emails and the daily job.

**Q2. How is your system highly available?**
Every layer exists in **two AZs**:
- the ALB spans both AZs
- the ASG keeps at least 2 servers, one per AZ
- each AZ has its own NAT Gateway
- RDS is Multi-AZ with a synchronous standby

If one AZ fails, the ALB sends traffic to the other AZ, and RDS fails over to the standby in about 1–2 minutes.

**Q3. What happens if one EC2 instance crashes?**
The ALB health check marks it unhealthy within seconds and stops sending traffic to it. The Auto Scaling group then launches a replacement. We tested this by terminating an instance during the demo, and the site stayed up.

**Q4. What happens if the database primary fails?**
RDS Multi-AZ promotes the standby in AZ-B automatically. The DNS endpoint stays the same, so the app reconnects without any code change. No data is lost because replication is synchronous.

**Q5. What if ElastiCache goes down?**
The cache is only a speed-up. If it fails, the app reads straight from PostgreSQL. It is slower, but nothing breaks. The database is the source of truth.

**Q6. Why are the servers in private subnets?**
So they cannot be reached from the internet. The only way in is CloudFront → ALB → app. The servers reach out through the NAT Gateway for updates only. This reduces the attack surface.

**Q7. Why two NAT Gateways? Isn't that expensive?**
One NAT would be a single point of failure: if its AZ fails, the servers in the other AZ lose internet access too. One NAT per AZ removes that. To control cost, the second NAT is only on during the demo period (`demo.tfvars`), and `pause.ps1` removes the NAT Gateways overnight.

**Q8. Why use VPC endpoints?**
Calls from the servers to Secrets Manager, SQS and CloudWatch stay on the private AWS network instead of going through the NAT to the internet. This is more secure, and it reduces NAT data charges. The S3 gateway endpoint is free.

**Q9. Why CloudFront if your users are all in Bhutan?**
- It gives us **HTTPS without owning a domain**.
- It caches the React files close to users.
- It is where **WAF** sits.
- It hides the ALB: the ALB only accepts CloudFront traffic.

**Q10. Why is the Lambda outside the VPC?**
It only needs SQS and SES, which are public AWS APIs reached with IAM permissions. Putting it in the VPC would need ENIs and NAT and would add a cold-start delay, with no security gain. It never touches the database.

**Q11. Why did you split the system with SQS instead of sending email directly?**
To **decouple** it. If SES is slow or down, the reservation still succeeds instantly; the message waits in the queue. Failed sends are retried 3 times and then moved to the dead-letter queue, where an alarm alerts us. The user never waits for email.

### B. Concurrency and correctness

**Q12. What if two students reserve the last copy at the same time?**
The reservation runs in a database transaction that **locks the book's row** (`SELECT … FOR UPDATE`). The second request waits until the first finishes, then sees no free copies and joins the waitlist instead. Our automated test runs 20 students at once and checks that exactly one gets the copy. The live load test with 30 students gave the same result.

**Q13. Why not handle that in the application code with a check?**
We run 2–4 servers. A check in memory on one server cannot see the others. Only the database is shared by all servers, so the lock must live there.

**Q14. What is the transactional outbox and why do you use it?**
When a reservation is made, the notification is written to a `notifications` table **in the same transaction**. Then it is published to SQS. If SQS fails, the row stays and a retry job sends it later. If the reservation fails, the notification is rolled back too. So we never lose an email and never send a wrong one.

**Q15. Could two servers send the same email twice?**
No. The retry job uses `FOR UPDATE SKIP LOCKED`, so each pending row is picked up by only one server. We have a test for this, and it failed on our old code, which is how we found and fixed the bug.

**Q16. What happens when a student doesn't pick up the book in 48 hours?**
A job expires the hold, and the copy goes to the next student on the waitlist, who gets an email. If no one is waiting, the copy becomes available again.

### C. Security

**Q17. How do you secure the application?** (layer by layer)
- **Edge:** WAF with the common and SQL-injection rules and a rate limit; HTTPS only.
- **Network:** private subnets; security groups that chain CloudFront → ALB → app → DB; the DB subnets have no internet route.
- **Data:** RDS, S3 and ElastiCache encrypted at rest; TLS in transit, including a **verified** TLS connection to RDS using the AWS CA bundle.
- **Identity:** least-privilege IAM roles, IMDSv2 on EC2, GitHub OIDC (no stored keys).
- **Secrets:** in Secrets Manager, never in code or Git.
- **App:** bcrypt passwords, JWTs, role checks, a login rate limit, and students cannot make themselves librarians.

**Q18. Where is the database password stored?**
In **AWS Secrets Manager**. The EC2 role has permission to read only that secret, and it reads it through the VPC endpoint. It is not in the code, the Git repo or the Terraform files we commit.

**Q19. How does GitHub deploy without AWS access keys?**
**OpenID Connect (OIDC).** GitHub proves its identity to AWS, and AWS gives it a short-lived token for the role `github-actions-library-deploy`. That role only trusts our repository. Nothing long-lived is stored in GitHub secrets.

**Q20. Can someone bypass WAF by calling the ALB directly?**
No. The ALB security group only allows the AWS-managed **CloudFront origin-facing prefix list**. Anything else is dropped.

**Q21. How are book cover images protected?**
The S3 bucket is private with Block Public Access on. The app creates a **presigned URL** that works for 1 hour, so only people using the app can view covers.

**Q22. What is the shared responsibility model in your project?**
AWS secures the physical data centres, the hardware and the managed services (RDS patching, the Lambda runtime). We are responsible for our configuration: security groups, IAM policies, encryption settings, our application code and our users' data.

### D. Scalability and performance

**Q23. How does the system scale?**
- The ASG adds servers when average CPU passes 70%, up to 4, and removes them below 25%.
- The servers are **stateless** (JWT sign-in, data in RDS and the cache), so any server can handle any request.
- The cache takes read load off the database.
- Lambda scales on its own with the queue.

**Q24. What would you change for 10,000 students?**
- Turn on the **read replica** (one setting) for catalogue reads.
- Use bigger instance types and a larger ASG maximum.
- Possibly use RDS Proxy for connection pooling.
- Get SES production access.
- Add a custom domain with Route 53 and ACM.

The architecture itself does not need to change.

**Q25. Why is the database the bottleneck, and how do you protect it?**
All the servers share one primary. We reduce its load with ElastiCache for catalogue and availability reads, keep transactions short, and use indexes. The read replica support is ready for more read load.

### E. Deployment, DevOps and IaC

**Q26. Explain your CI/CD pipeline.**
On every push to `main`, GitHub Actions runs three jobs:
1. **Test:** 10 API tests against a real PostgreSQL 16 container.
2. **Build:** builds the React frontend and the server bundle and uploads it to S3.
3. **Deploy:** creates a new Elastic Beanstalk version and waits until the environment is Ready and Green.

If a test fails, nothing deploys. If the new version fails its health checks, Elastic Beanstalk rolls back and the job fails.

**Q27. Why "rolling with additional batch"?**
It launches a new instance first, then replaces the old ones one at a time. We never drop below 2 healthy servers during a deploy, so users see no downtime.

**Q28. Why Terraform?**
The whole stack (127 resources) is written as code. It is **repeatable**: we can rebuild it in another account or region. It is **reviewable**: changes show in Git. It is **easy to clean up**. Clicking in the console is easy to forget and hard to repeat.

**Q29. What files did you keep out of Git?**
`terraform.tfvars`, `backend.hcl`, the state files, and any secrets or keys. These are in `.gitignore`.

### F. Monitoring and operations

**Q30. How do you know if something goes wrong?**
CloudWatch collects the app logs and metrics, and the `cst-library` dashboard shows them. Seven alarms cover:
- ALB 5xx errors
- unhealthy hosts
- high CPU
- RDS CPU and free storage
- Lambda errors
- the **email DLQ**

The alarms email us through SNS.

**Q31. What is a dead-letter queue and did you test it?**
It is where messages go after they fail too many times: 3 tries for us. Instead of retrying forever, the message is parked for 14 days so we can investigate. We tested it by sending to an unverified email address: the message reached the DLQ and the `library-email-dlq` alarm fired.

### G. Cost

**Q32. How much does it cost, and how do you control cost?**
- The **AWS Budget** alerts before $50 a month.
- The expensive extras (Multi-AZ, ElastiCache, interface endpoints and the second NAT) are switched on only for the demo period with `demo.tfvars`.
- `pause.ps1` scales servers to 0, removes the NAT Gateways and stops RDS overnight; `resume.ps1 -Demo` brings it all back.
- We use small Graviton (arm64) Lambda and t4g/t3 instances.

**Q33. What is the most expensive part?**
The NAT Gateways (charged per hour plus per GB) and Multi-AZ RDS, which doubles the instance cost. That is why they are the ones we pause or switch off.

### H. Changes and limitations

**Q34. Your proposal had a read replica. Where is it?**
The Free plan account refused it: `InstanceQuotaExceeded`. It is fully built: Terraform has `enable_read_replica`, and the app sends read-only queries to `DATABASE_READ_URL` when it is set. On a paid account it is one setting. Availability is still covered by the Multi-AZ standby.

**Q35. Why no Route 53 or a custom domain?**
We don't own a domain. Route 53 and ACM are only needed for a custom domain name. CloudFront already gives HTTPS. Adding a domain later needs no app change, only a hosted zone, a certificate and an alias record.

**Q36. Why is SES still in the sandbox?**
Production access needs an AWS review of the account owner's use case, and the account is sponsored. The sandbox can send to verified addresses, which is enough for the demo. Going live only needs that request, not a code change.

**Q37. Why not Cognito?**
It was optional in the proposal. Our roles (student and librarian) and account deactivation were simpler to keep in our own database, with bcrypt and JWTs.

**Q38. What were your biggest challenges?**
- **Race conditions** on the last copy: solved with row locks and a race test.
- **Duplicate emails** when two servers retried: solved with `SKIP LOCKED`, found by a failing test.
- **Free plan limits** on RDS: we documented the change and kept the code ready.
- **Deploy timeouts** in GitHub Actions: we replaced the AWS waiter with our own wait loop.
- **Cost:** solved with demo extras and pause/resume scripts.

**Q39. What would you improve with more time?**
- Turn on the read replica.
- Add a custom domain and get SES production access.
- Add Cognito or SSO with the college accounts.
- Add a mobile view and push notifications.
- Add more end-to-end tests.
- Add a backup restore drill.

### I. Teamwork and general

**Q40. How did you divide the work?**
Fill this in: who did the frontend, the backend and API, the AWS and Terraform infrastructure, CI/CD, and testing and documentation.
`[[Kelden: …, Ranjung: …, Pema: …, Tshering: …]]`

**Q41. Which AWS Well-Architected pillars does this follow?**
All six:
- **Operational excellence:** IaC, CI/CD, dashboards
- **Security:** WAF, private subnets, IAM, encryption
- **Reliability:** Multi-AZ, ASG, DLQ
- **Performance:** cache, CloudFront, auto scaling
- **Cost:** budget, pause scripts, demo extras
- **Sustainability:** Graviton Lambda, scale to zero overnight

**Q42. If you started again, what would you do differently?**
Write the concurrency tests first, check the Free plan limits before designing, and set up Terraform from day one instead of adding it later.

---

## Part 4: Tips for answering

- **Start with the one-line answer**, then give one detail. Example: "Row locks. The second request waits, sees no copy, and joins the waitlist."
- **Point at the diagram** when you explain the request path or a failure.
- **If you don't know:** "I'm not sure, but I think it works like this…, and I would check the AWS docs to confirm." Don't guess numbers.
- **Turn limitations into design decisions:** the Free plan, the sandbox and cost all have a reason and a ready fix.
- **Know the demo URL** and have the CloudWatch dashboard open in a tab before you start.
- **Before the presentation:** run `.\resume.ps1 -Demo` (about 15–20 min), open the site, and purge the DLQ so the alarm is green.
