# Video demo: detailed step-by-step directions

The video tells **one story**: a day at the CST library. It keeps moving between the app and AWS:

```
🟦 APP: do something  ──►  🟧 AWS: the service that did it  ──►  🟦 APP: the result  ──►  🟧 AWS ...
```

Every numbered step below tells you:

| Label | Meaning |
|---|---|
| **📍 Where** | which window or tab to switch to |
| **🖱️ Do** | exactly what to click or type (button names are written **exactly as they appear on screen**) |
| **👀 You'll see** | what should appear. If it doesn't, check the *Problems* table at the end |
| **🎙️ Say** | what to say out loud (your own words are fine; speak slowly and calmly) |
| 🔎 | hold the mouse still here for 2 seconds; you'll zoom in later while editing |
| ▶️ / ⏹️ | start / stop recording in OBS |

---

## Names and values used everywhere

| Thing | Value |
|---|---|
| Website | `https://d2cv9uchj7nxsw.cloudfront.net` |
| AWS region | **Asia Pacific (Mumbai)**, shown at the top right of the console |
| Inbox for every demo email | `02230297.cst@rub.edu.bt`, opened in **Outlook web** |
| 🧑‍🎓 **Tashi** (Student A) | `02230297.cst+studenta@rub.edu.bt`, signs up **live** in Chapter 2 |
| 🧑‍🎓 **Karma** (Student B) | `02230297.cst+studentb@rub.edu.bt` |
| 🧪 **Test Student** | `test.user@cst.edu.bt` (fake address, never gets email) |
| 👩‍💼 **Librarian** | `librarian@cst.edu.bt` |
| Demo book | **Clean Code**, 1 copy, shelf SE-A1 |
| Walk-in book | **The Pragmatic Programmer**, 3 copies |
| Book to add | ISBN `9781491950357` |

**The app's top menu** (so you can find things quickly):

| Logged in as | Top menu items (left to right) | Top right |
|---|---|---|
| nobody | **Catalogue** | **Sign in** · **Join** |
| student | **Catalogue** · **My Library** | 🔔 bell · your name ▾ (menu: My Library, Notifications, **Account settings**, **Sign out**) |
| librarian | **Catalogue** · **My Library** · **Dashboard** · **Circulation** · **Books** · **Members** · **Emails** | 🔔 bell · name ▾ |

---

# PART 1: Get ready (about 1.5 hours, the day before)

## Step 1: Install and set up OBS (15 min)

**1.1** Go to `https://obsproject.com` → click **Windows** → run the installer → **Next** through every screen → **Finish**.
**1.2** Open OBS. If the **Auto-Configuration Wizard** opens: choose **Optimize just for recording** → **Next** → **Next** → **Apply Settings**.
**1.3** Menu **File → Settings** → left side **Video**:
- **Base (Canvas) Resolution** `1920x1080`
- **Output (Scaled) Resolution** `1920x1080`
- **Common FPS Values** `30`

**1.4** Left side **Output** → in the **Recording** area:
- **Recording Path** → **Browse** → Desktop → **New folder** `demo-video` → **Select Folder**
- **Recording Format** `MPEG-4 (.mp4)`

→ **Apply** → **OK**.
**1.5** Main window, bottom left box **Sources** → **+** → **Display Capture** → name `Screen` → **OK** → Display: your monitor → **OK**. Your desktop now appears in the OBS preview.
**1.6** Bottom middle **Audio Mixer** → speak normally → the **Mic/Aux** bar should reach the **yellow** part, never red. Drag its slider if needed.
**1.7** Test: bottom right **Start Recording** → say "testing, one, two, three" → **Stop Recording** → open `Desktop\demo-video` → play the file. The text must be sharp and your voice clear.
**1.8** Windows **Start → Settings → System → Notifications** → turn **Do not disturb** **On**. Close WhatsApp, Teams, Discord and similar apps.

## Step 2: Check the system is running (5 min)

**2.1** Start → type `PowerShell` → open **Windows PowerShell** → paste:
```powershell
cd "C:\Users\HP\OneDrive\Desktop\aws-final-application\infra"
terraform plan "-var-file=terraform.tfvars"
```
👀 The last lines say **"No changes. Your infrastructure matches the configuration."**

**2.2** Paste:
```powershell
curl.exe -s https://d2cv9uchj7nxsw.cloudfront.net/api/health
```
👀 `{"status":"ok","db":"up",...}`. If not, stop and fix this first.

## Step 3: Create the demo users (10 min)

**3.1** Open Chrome → go to the website → top right **Join**.
**3.2** Fill in: **Full name** `Karma Tenzin` · **Email** `02230297.cst+studentb@rub.edu.bt` · **Password** (write it down) · **I am a** `Student` · **Department** `Electronics & Communication` → **Create account**.
👀 You're logged in, and *Karma Tenzin* shows at the top right.
**3.3** Top right **Karma Tenzin ▾** → **Sign out**.
**3.4** Repeat 3.1–3.3 for `Test Student` / `test.user@cst.edu.bt`.
**3.5** **Don't create Tashi.** Tashi signs up live in the video.
⚠️ If you already used `02230297.cst+studenta@rub.edu.bt` during testing, use `02230297.cst+studenta2@rub.edu.bt` for Tashi instead, and verify it now:
- AWS console → top search bar type `SES` → click **Amazon Simple Email Service**
- left menu **Configuration → Identities** → orange **Create identity**
- choose **Email address** → type the address → **Create identity**
- open Outlook → the email from *Amazon Web Services* → click the link
- back in SES → refresh → **Identity status: Verified**

## Step 4: Reset the demo data (10 min)

**4.1** Website → **Sign in** as the librarian.
**4.2** Top menu **Circulation**. There are 5 tabs: **Ready for pickup · Active loans · Overdue · Waitlists · Recently returned**. On each of the first four, type `Clean Code` in the search box:
- a row in **Active loans** or **Overdue** → click **Check in**
- a row in **Ready for pickup** or **Waitlists** → click the 🗑️ icon → **Cancel reservation**

**4.3** Top menu **Catalogue** → search `Clean Code` → open it.
👀 It shows **1 of 1 available** and the button **Reserve a copy**.
**4.4** Also check **Catalogue** → search `Building Microservices` → **no results** (you'll add it in Chapter 5). If it exists: **Books** → 🗑️ delete it.
**4.5** Top right → **Sign out**.

## Step 5: Reset AWS (5 min)

**5.1** AWS console → search bar `SQS` → **Simple Queue Service** → **Queues** list → click **library-notifications-dlq** → top right **Purge** → type `purge` → **Purge**.
**5.2** Console search `CloudWatch` → left menu **Alarms → All alarms**.
👀 Every alarm shows **OK**. If one is *In alarm*, wait 5–10 minutes and refresh.

## Step 6: Files and terminal (5 min)

**6.1** Download any book cover picture (JPG or PNG, under 2 MB) → save it to the **Desktop** as `cover.jpg`.
**6.2** Start → **Git Bash** → paste:
```bash
cd "/c/Users/HP/OneDrive/Desktop/aws-final-application"
npm install
```
**6.3** Make the text bigger: right-click the Git Bash title bar → **Options… → Text → Font: Select…** → size **18** → **OK** → **Save**.

## Step 7: Open every window and tab (15 min, right before recording)

**7.1 W1: Tashi (logged out).** Chrome → website. **Don't sign in.** Press **Ctrl** and **+** until zoom shows **110 %**.
**7.2 W2: Librarian.** Chrome → **Ctrl + Shift + N** (Incognito) → website → **Sign in** → librarian → zoom 110 %.
**7.3 W3: Karma.** Open **Microsoft Edge** → website → **Sign in** → Karma → zoom 110 %.
**7.4 W4: Inbox.** In W1, open a new tab (**Ctrl + T**) → `https://outlook.office.com` → sign in with `02230297.cst@rub.edu.bt`. Then click back to the website tab.
**7.5 W5: AWS.** Chrome → **Ctrl + N** (a new normal window) → sign in to the AWS console → top right region **Asia Pacific (Mumbai)**.
⚠️ Never click the account name at the top right while recording: it shows the account ID.

**7.6** In **W5**, open these **17 tabs in exactly this order**. For each one: **Ctrl + T** → `console.aws.amazon.com` → type the service in the top **search bar** → click it → follow the path.

| Tab | Service | Click path after opening the service |
|---|---|---|
| **T1** | CloudFront | left **Distributions** → click the ID whose domain is `d2cv9uchj7nxsw.cloudfront.net` |
| **T2** | CloudWatch | left **Logs → Log groups** → search box `web.stdout` → click `/aws/elasticbeanstalk/cst-library-prod/var/log/web.stdout.log` |
| **T3** | Secrets Manager | click **library/db** (⚠️ never click **Retrieve secret value**) |
| **T4** | RDS | left **Databases** → **library-db** → **Configuration** tab |
| **T5** | SQS | **library-notifications** → **Lambda triggers** tab |
| **T6** | CloudWatch | **Logs → Log groups** → search `library-notifier` → click `/aws/lambda/library-notifier` |
| **T7** | Amazon SES | left **Account dashboard** |
| **T8** | S3 | **General purpose buckets** → click `library-covers-…` → open the **covers/** folder |
| **T9** | CloudWatch | left **Logs → Logs Insights** |
| **T10** | Amazon EventBridge | left **Scheduler → Schedules** → click **library-daily** |
| **T11** | Lambda | **Functions** → **library-daily-reminders** → **Test** tab |
| **T12** | RDS | **Databases → library-db → Monitoring** tab |
| **T13** | SQS | **library-notifications-dlq** |
| **T14** | CloudWatch | left **Alarms → All alarms** |
| **T15** | EC2 | left **Instances** |
| **T16** | WAF & Shield | left **Web ACLs** → region dropdown at the top: **Global (CloudFront)** → **library-cdn** |
| **T17** | CloudWatch | left **Dashboards** → **cst-library** |

Zoom every tab to **110 %**. During recording you only press **Ctrl + Tab** to go to the next tab on the right.

**7.7 W6: Git Bash**, already in the project folder.
**7.8** Press **Win + Tab** and check you can see W1–W6. Switch between them with **Alt + Tab**.

## Step 8: Practise once, then reset (40 min)

**8.1** Do **Chapters 2, 3 and 4 without recording**. Sign up a `Practice Student` with a made-up email instead of Tashi.
**8.2** Read the 🎙️ lines out loud. Change words you trip over.
**8.3** Reset: repeat **Step 4** and **Step 5**, then librarian → **Members** → `Practice Student` → **Deactivate**. Make sure **W1 is signed out**.

---

# PART 2: Record the 10 chapters

Two rules:
1. **Logs** appear within 5–20 seconds, so show them right away.
2. **Graphs** appear 2–5 minutes later, so they're all in the finale (Chapter 10).

Record **one chapter = one clip**. If a chapter goes wrong, **record only that chapter again**.

---

## 🎬 Chapter 1: "Welcome to the library" (≈ 45 s)

**1.1** 📍 **W1** (home page, logged out). ▶️ **Start Recording**.

**1.2** 🎙️ *"Hello, I'm [name], student ID [number]. This is the CST Library Reservation System, my AWS final project. Students can find books, reserve a copy, join a waitlist and get an email when it's their turn. Librarians run the circulation desk."*

**1.3** 🖱️ Scroll down slowly with the mouse wheel through **Most in demand**, **New arrivals** and **Browse by subject**, then scroll back to the top.
🎙️ *"Before we use it, where does this page actually come from?"*

**1.4** 📍 **Alt + Tab → W5**, tab **T1 CloudFront**.
👀 The distribution page with **Distribution domain name** `d2cv9uchj7nxsw.cloudfront.net`.
🖱️ Point the mouse at the domain name. 🔎
🎙️ *"The site is delivered by **Amazon CloudFront**, AWS's global content network, over HTTPS. Every page and every API call goes through it."*

**1.5** 📍 **Alt + Tab → W1**. 🖱️ Point at the address bar. 🔎
🎙️ *"The same address. So let's meet our first student."*

**1.6** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 2: "Tashi joins and finds a book" (≈ 2 min)

**2.1** 📍 **W1**. ▶️ **Start Recording**.

**2.2** 🖱️ Top right **Join**.
👀 The **Create your account** form.
🖱️ Type: **Full name** `Tashi Dema` · **Email** `02230297.cst+studenta@rub.edu.bt` · **Password** *(you'll cut this part out)* · **I am a** `Student` · **Department** `Information Technology` → **Create account**.
👀 The home page, with **Tashi Dema** at the top right.
🎙️ *"Tashi creates an account. The password is stored hashed with bcrypt, and the login is a signed JWT token."*

**2.3** 🎙️ *"That request went to our application servers. Here's the proof."*
📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T2** (the `web.stdout.log` log group).
🖱️ Top right of the log group page: **Search log group** → in the **Filter events** box type `register` → **Enter**.
👀 A line containing `POST /api/auth/register` and `201`. 🔎
🎙️ *"This is the server log in **Amazon CloudWatch Logs**. The sign-up arrived at our servers on **AWS Elastic Beanstalk**, and the account was created: status 201."*

**2.4** 📍 **Alt + Tab → W1**.
🖱️ Top menu **Catalogue** → search box (*Title, author, ISBN or subject*) type `Martin` → choose the subject **Software Engineering** → **Sort**: Title.
👀 *Clean Code* in the results.
🎙️ *"Tashi searches by author, filters by subject, and sorts."*

**2.5** 🖱️ Click **Clean Code**.
👀 Author, publisher, year, **ISBN**, **Shelf SE-A1**, **About this book**, **1 of 1 available**, and the button **Reserve a copy**.
🖱️ Point at the shelf and the availability. 🔎
🎙️ *"One copy left, on shelf SE-A1. But where does this information live?"*

**2.6** 📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T3 Secrets Manager** (`library/db`).
🖱️ Point at the secret name and description. ⚠️ Don't click anything else.
🎙️ *"Our servers get the database password from **AWS Secrets Manager**. It's never written in the code."*

**2.7** **Ctrl + Tab** to **T4 RDS** (`library-db` → **Configuration**).
🖱️ Point at **Engine: PostgreSQL** and the **Publicly accessible: No** row (in the **Connectivity & security** tab if it isn't on this one). 🔎
🎙️ *"…and the data itself is in **Amazon RDS for PostgreSQL**, in a private subnet. It can't be reached from the internet."*

**2.8** 📍 **Alt + Tab → W1** (the Clean Code page). 🖱️ Point at **Reserve a copy**.
🎙️ *"Tashi wants this book. Let's reserve it."*

**2.9** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 3: "Reserve, and the email arrives" ⭐ (≈ 2 min)

⚠️ Do this chapter without pausing: the logs are live.

**3.1** 📍 **W1** (Clean Code page). ▶️ **Start Recording**.

**3.2** 🖱️ Click **Reserve a copy**.
👀 A green message that the copy is held, the pickup deadline, and **"A copy is held for you."** on the page. 🔎
🎙️ *"Reserved instantly. In one database transaction, the server locked this book's row so nobody else could take the copy, created the hold, and put an email message on a queue. Let's follow that message."*

**3.3** 📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T5 SQS** (`library-notifications` → **Lambda triggers**).
👀 The function `library-notifier` with state **Enabled**. 🔎
🎙️ *"The message went into **Amazon SQS**, a message queue. The queue is connected to an **AWS Lambda** function, which runs automatically for every message."*

**3.4** **Ctrl + Tab** to **T6** (`/aws/lambda/library-notifier`).
🖱️ Middle of the page: **Log streams** tab → click the **first** stream in the list (the newest) → in the **Filter events** box at the top type `email_sent` → **Enter**.
👀 `{"level":"info","event":"email_sent","notificationId":…,"type":"…","sesMessageId":"…"}`. 🖱️ Click the line to expand it. 🔎
🎙️ *"Here's Lambda's log from a few seconds ago. The email was sent through **Amazon SES**, and this is the SES message ID."*

**3.5** 📍 **Alt + Tab → W2** (Librarian).
🖱️ Top menu **Emails**.
👀 The newest row at the top: recipient Tashi, status **Sent** (if it says *In SQS*, press **F5** after 5 seconds). 🔎
🎙️ *"The librarian's email log shows the same email: sent."*

**3.6** 📍 **Alt + Tab → W1**, the **Outlook** tab → press **F5**.
👀 A new email from `02230297.cst@rub.edu.bt`, to `…+studenta@…`. 🖱️ Open it and point at the book name and pickup deadline. 🔎 (Not there? Check **Junk Email**.)
🎙️ *"And here it is in Tashi's inbox."*

**3.7** 🖱️ Click the website tab → 🔔 **bell icon** (top right, now showing a red number) → the notification.
🖱️ Top menu **My Library**.
👀 *Clean Code* under **Ready for pickup**, with the deadline.
🎙️ *"Tashi also sees it inside the app. Notice the website never waited for the email: if SES were slow, the message would just wait in the queue and be retried."*

**3.8** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 4: "One copy, two students" ⭐ (≈ 3 min)

**4.1** 📍 **W3** (Edge, Karma). ▶️ **Start Recording**.

**4.2** 🖱️ **Catalogue** → search `Clean Code` → open it.
👀 **0 of 1 available** and the button **Join the waitlist**.
🖱️ Click **Join the waitlist**.
👀 A green message: you're **#1** on the waitlist. 🔎
🎙️ *"Karma wants the same book, but there's no copy left. So Karma joins the waitlist, as number one."*

**4.3** 📍 **Alt + Tab → W2** (Librarian) → top menu **Circulation** → tab **Ready for pickup**.
👀 The row *Tashi Dema – Clean Code* with its **Pickup deadline**.
🖱️ Click **Check out** on that row.
👀 A green message with the **due date**. 🔎
🎙️ *"Tashi comes to the desk and collects the book. The librarian checks it out."*

**4.4** 📍 **Alt + Tab → W5**, **T6** (notifier log) → button **Refresh** (or **F5**) → Filter `email_sent`.
👀 A new line. 🎙️ *"Behind the scenes, the same pipeline sends Tashi a receipt…"*
📍 **W1 → Outlook** tab → **F5** → the new *checked out / due date* email. 🔎
🎙️ *"…and here it is."*

**4.5** 📍 **W1** → website tab → **My Library**.
👀 *Clean Code* under **On loan**. The **Renew** button is **greyed out**.
🖱️ Hold the mouse over **Renew** for 2 seconds.
👀 The tooltip **"Others are waiting for this book"**. 🔎
🎙️ *"Tashi would like to renew, but can't: Karma is waiting. The server enforces the same rule, so it's fair for everyone."*

**4.6** 📍 **Alt + Tab → W2** → **Circulation** → tab **Active loans** → the *Tashi Dema – Clean Code* row → **Check in**.
👀 A green message saying the book is **now held for Karma Tenzin**. 🔎
🎙️ *"Tashi returns the book. Now watch what happens to Karma."*

**4.7** 📍 **Alt + Tab → W3** (Karma) → press **F5**.
👀 The 🔔 bell shows a red number. 🖱️ Click it.
👀 **Now available: Clean Code**. 🔎
🖱️ Top menu **My Library**.
👀 *Clean Code* under **Ready for pickup**, with a new deadline.
🎙️ *"Karma was moved up automatically, and the copy is now held for Karma. The librarian didn't have to do anything. And the email…"*

**4.8** 📍 **Alt + Tab → W5**, **T6** → **Refresh** → the new `email_sent` line.
📍 **W1 → Outlook** → **F5** → the email **Now available: Clean Code** sent to `…+studentb@…`. 🔎
📍 **W5**, **Ctrl + Tab** to **T7 SES Account dashboard**.
👀 The sending statistics (emails sent, deliveries, bounce rate).
🎙️ *"…was delivered by **Amazon SES**. Here are today's sending statistics, with no bounces."*

**4.9** 📍 **Alt + Tab → W3** (Karma) → **My Library** → *Clean Code* → red **Cancel** → in the dialog *"Cancel reservation?"* click **Cancel reservation**.
👀 A green message that the reservation is cancelled.
🖱️ **Catalogue** → **Clean Code** → **1 of 1 available**.
🎙️ *"If Karma changes their mind, the copy goes straight back on the shelf. Now let's see the librarian's side."*

**4.10** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 5: "A new book arrives" ⭐ (≈ 2 min)

**5.1** 📍 **W2** (Librarian). ▶️ **Start Recording**.

**5.2** 🖱️ Top menu **Dashboard**.
👀 The stat cards, the activity chart, the most-demanded books, **Collection by subject**, **Recent activity** (it lists Tashi's and Karma's actions), and the **System** card.
🖱️ Point at **Recent activity**. 🔎
🎙️ *"The librarian's dashboard already shows everything Tashi and Karma just did."*

**5.3** 🖱️ Top menu **Books** → top right **Add book**.
👀 The add-book form.
🖱️ In **ISBN** type `9781491950357` → click **Auto-fill** (✨ button next to it).
👀 Title, author, publisher and year fill in by themselves. 🔎
🎙️ *"A new book arrives. The librarian types the ISBN, and the details fill in automatically."*

**5.4** 🖱️ **Shelf location** `CL-B2` · **Total copies** `2` · **Subject** `Cloud & DevOps` → on the right, **Upload cover** → Desktop → `cover.jpg` → **Open**.
👀 The cover preview, and the file name under the button.
🖱️ Bottom **Add book**.
👀 A green message: *Added "…" to the catalogue*.
🎙️ *"And uploads a cover photo. Where did that photo go?"*

**5.5** 📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T8 S3** (`covers/` folder) → click the 🔄 refresh button.
👀 A new object at the top. Its **Last modified** is just now. 🔎
🎙️ *"Into a **private Amazon S3 bucket**. Nobody on the internet can open this bucket directly."*

**5.6** 📍 **Alt + Tab → W2** → **Catalogue** → search `Building Microservices` → open it.
👀 The book page with your cover.
🖱️ Press **F12** → the **Network** tab → press **F5** → in the DevTools filter box type `amazonaws` → click the image row → **Headers** → **Request URL**.
👀 A long URL containing `X-Amz-Expires=3600` and `X-Amz-Signature=…`. 🔎
🎙️ *"So how is the cover shown here? The server gives the browser a **presigned URL**: a temporary signed link that expires after an hour. Here's the signature."*

**5.7** 🖱️ **F12** (to close DevTools) → **Books** → find the book → ✏️ edit → **Total copies** `3` → **Save changes** → then 🗑️ → confirm **Delete**.
👀 The book disappears from the list.
🎙️ *"Books can be edited and removed too."*

**5.8** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 6: "At the circulation desk" (≈ 2 min)

**6.1** 📍 **W2**. ▶️ **Start Recording**.

**6.2** 🖱️ **Circulation** → top right **Walk-in checkout**.
👀 A form with a member search (*Name, email or student ID*) and a book search (*Title, author or ISBN*).
🖱️ Member: type `Karma` → choose **Karma Tenzin** · Book: type `Pragmatic` → choose **The Pragmatic Programmer** → **Check out**.
👀 A green message; the loan appears under **Active loans**.
🖱️ **Catalogue** → **The Pragmatic Programmer** → **2 of 3 available**. 🔎
🎙️ *"A student without a reservation borrows a book straight from the desk."*

**6.3** 🖱️ Top menu **Members** → search `Test Student` → on its row, **Deactivate**.
👀 The status changes to inactive.
🎙️ *"The librarian can deactivate an account…"*

**6.4** 📍 **Alt + Tab → W3** (Edge) → top right **Karma Tenzin ▾ → Sign out** → **Sign in** → `test.user@cst.edu.bt` + its password → **Sign in**.
👀 The red error **"This account has been deactivated. Please contact the library."** 🔎
🎙️ *"…and that person can't sign in anymore."*
🖱️ Sign in again as **Karma**.
📍 **W2** → **Members** → Test Student → **Reactivate**.

**6.5** 🎙️ *"Every one of these actions was recorded on the servers. Let's search them."*
📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T9 Logs Insights**.
🖱️ **Select log groups** box → type `web.stdout` → tick `/aws/elasticbeanstalk/cst-library-prod/var/log/web.stdout.log` → time range at the top right **1h** → delete the sample query and paste:
```
fields @timestamp, @message
| filter @message like /api\/(auth|reservations|loans|books)/
| sort @timestamp desc
| limit 30
```
→ orange **Run query**.
👀 A list of requests with times (sign-up, reservations, loans, book changes). 🔎
🎙️ *"With **CloudWatch Logs Insights** I can search the logs of both servers at once: every sign-up, reservation, loan and book change from this demo, with the exact time."*

**6.6** 📍 **Alt + Tab → W2** → top menu **Emails** → scroll slowly through the list.
👀 Every row **Sent**.
🎙️ *"And in the app, the email log shows every message the library sent today."*

**6.7** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 7: "Every morning at 8 AM" (≈ 1 min 30 s)

**7.1** 📍 **W2** → **Dashboard**. ▶️ **Start Recording**.

**7.2** 🖱️ Top right **Run daily jobs now**.
👀 A green message with the result (reminders sent, holds expired).
🎙️ *"Every day the library sends due-date reminders and overdue notices, and releases holds that nobody collected. Here I run it by hand, but at 8 AM nobody presses this button. AWS does."*

**7.3** 📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T10 EventBridge** (`library-daily`).
👀 **Schedule expression** `cron(0 8 * * ? *)`, **Time zone** `Asia/Thimphu`, **Target** `library-daily-reminders`.
🖱️ Point at each of the three. 🔎
🎙️ *"**Amazon EventBridge Scheduler** triggers it every morning at 8 AM Bhutan time…"*

**7.4** **Ctrl + Tab** to **T11 Lambda** (`library-daily-reminders` → **Test** tab).
🖱️ **Create new event** → **Event name** `demo` → **Event JSON** delete everything and type `{}` → orange **Test**.
👀 A green box **Executing function: succeeded** → click **Details** to expand → the log output. 🔎
🎙️ *"…by running this **Lambda** function, which calls the app's protected internal API. I've just run it by hand: succeeded."*

**7.5** 📍 **Alt + Tab → W2** → **Emails** → any new reminder rows (or **Dashboard → Recent activity**).
🎙️ *"Any reminders it creates show up here and go out by email, like before."*

**7.6** ⏹️ **Stop Recording**.

---

## 🎬 Chapter 8: "30 students, one copy, and a failure" ⭐ (≈ 3 min, 2 parts)

### Part A: the race

**8.1** 📍 **W6** (Git Bash). Type this line **without pressing Enter** (put your real librarian password between the quotes; you'll cut it out later):
```bash
API_URL=https://d2cv9uchj7nxsw.cloudfront.net STUDENTS=30 LIB_PASSWORD='YOUR-LIBRARIAN-PASSWORD' npm run test:concurrency
```

**8.2** ▶️ **Start Recording**.
🎙️ *"What happens if 30 students press Reserve on the same last copy at exactly the same moment?"*

**8.3** 🖱️ Press **Enter**. Wait for it to finish (10–30 seconds).
👀 *Created test book… with 1 copy*, then the result: **1 reserved, 29 waitlisted, positions 1…29 in order**. 🔎
🎙️ *"Exactly one student got the copy, and the other 29 are queued in perfect order. No double booking."*

**8.4** 📍 **Alt + Tab → W2** → **Circulation** → tab **Waitlists** → search `Concurrency`.
👀 The test students with **Position** 1, 2, 3, …
🎙️ *"And the waitlist in the app shows the same."*

**8.5** 📍 **Alt + Tab → W5**, **Ctrl + Tab** to **T12 RDS Monitoring**.
👀 *DB connections* / *CPU*. The spike may take 2–3 minutes to appear; if it isn't there yet, just point at the graphs and show the spike in Chapter 10.
🎙️ *"The database handled all 30 at once, because every reservation locks the book row inside a transaction."*

**8.6** ⏹️ **Stop Recording**.

⏳ **Wait 5–10 minutes (not recorded).** The 30 test students have fake email addresses, so SES rejects their emails. Lambda retries 3 times, then the messages move to the dead-letter queue, and the alarm fires.

### Part B: the failure is caught

**8.7** 📍 **W5**, **T6** (notifier log). ▶️ **Start Recording**.
🎙️ *"Those 30 test students had fake email addresses. So what happens when an email fails?"*
🖱️ **Refresh** → Filter `email_failed` → **Enter**.
👀 Lines with **"Email address is not verified"**. 🔎
🎙️ *"SES refused them, and Lambda retried each one three times…"*

**8.8** **Ctrl + Tab** until **T13 SQS** (`library-notifications-dlq`) → **F5**.
👀 **Messages available** more than 0.
🖱️ Top right **Send and receive messages** → scroll down → **Poll for messages** → click one message ID → **Body** tab. 🔎
🎙️ *"…then SQS moved them to a **dead-letter queue**. Nothing is lost silently: I can open and inspect every failed message."*

**8.9** **Ctrl + Tab** to **T14 Alarms** → **F5**.
👀 **library-email-dlq** with state **In alarm** (red). 🔎
📍 **W1 → Outlook** → **F5** → the email **ALARM: "library-email-dlq" in Asia Pacific (Mumbai)** from AWS Notifications. 🔎
🎙️ *"A **CloudWatch alarm** spotted it, and **Amazon SNS** emailed me within minutes."*

**8.10** 📍 **W1** → website tab → **Catalogue** → any available book → **Reserve a copy**.
👀 It works as normal.
🎙️ *"Most importantly, for real students the library kept working the whole time. One part failing didn't stop the rest."*

**8.11** ⏹️ **Stop Recording**.

**8.12 Clean up (not recorded):**
- **T13** → **Purge** → type `purge` → **Purge**
- **W2** → **Books** → search `Concurrency Test Book` → 🗑️ delete
- **W1** → **My Library** → **Cancel** the hold from 8.10

---

## 🎬 Chapter 9: "Safe and always on" (≈ 2 min)

**9.1** Arrange the screen: click **W6 (Git Bash)** → press **Win + ←** (left half). Click **W5**, tab **T15 EC2 Instances** → press **Win + →** (right half).
**9.2** In Git Bash, paste and press Enter:
```bash
while true; do echo "$(date +%T) $(curl -s -o /dev/null -w '%{http_code}' https://d2cv9uchj7nxsw.cloudfront.net/api/health)"; sleep 1; done
```
👀 One line every second, like `14:02:11 200`.

**9.3** ▶️ **Start Recording**.
📍 **T15 EC2**. 🖱️ Point at the two `cst-library-prod` instances: the **Availability Zone** column (`ap-south-1a`, `ap-south-1b`) and the empty **Public IPv4 address** column. 🔎
🎙️ *"The app runs on two servers in two different Availability Zones (separate data centres), with no public IP addresses. On the left, this probe checks the website every second. Now I'll switch one server off."*

**9.4** 🖱️ Tick the checkbox of **one** instance → top **Instance state ▾** → **Terminate (delete) instance** → orange **Terminate (delete)**.
👀 Its state changes to *Shutting-down*.
👀 **Git Bash keeps printing 200.** Let it run for about 30 seconds. 🔎
🎙️ *"Still 200. The load balancer just sends everyone to the healthy server."*
🖱️ Click Git Bash → **Ctrl + C**.

**9.5** 📍 **W1** → website → open any book.
👀 It loads normally.
🎙️ *"For students, nothing happened."*

**9.6** 📍 **W5**, **Ctrl + Tab** to **T16 WAF** (`library-cdn`).
🖱️ **Traffic overview** tab (allowed vs blocked) → **Rules** tab: `block-internal-without-token`, `rate-limit-per-ip`, `aws-common`, `aws-sqli`. 🔎
🎙️ *"Every request first passes through **AWS WAF**. It blocks common attacks, SQL injection and floods of requests, and anyone trying to call the internal API…"*

**9.7** 📍 **W6** (Git Bash) → paste → **Enter**:
```bash
curl -s -o /dev/null -w "internal API without token: %{http_code}\n" -X POST https://d2cv9uchj7nxsw.cloudfront.net/api/internal/jobs/daily
```
👀 `internal API without token: 403`. 🔎
🎙️ *"…like this: blocked, 403."*

**9.8** ⏹️ **Stop Recording**.

**9.9** ⏳ **About 5 minutes later**, a short extra clip:
▶️ 📍 **T15 EC2** → left menu **Auto Scaling groups** → the group named `awseb-…` → **Activity** tab.
👀 *Terminating EC2 instance…* and *Launching a new EC2 instance…*. 🔎
🎙️ *"And Auto Scaling has already replaced the lost server automatically."* ⏹️

---

## 🎬 Chapter 10: Finale: "the whole day on one screen" (≈ 1 min 30 s)

Record this **last**, at least 10 minutes after Chapter 8, so every graph has data and the alarm is OK again.

**10.1** 📍 **W5**, **T17 CloudWatch Dashboard** (`cst-library`) → time range at the top right **1h** → 🔄 refresh. ▶️ **Start Recording**.

**10.2** 🖱️ Scroll slowly. Point at each graph's spike as you name it. 🔎
🎙️ *"This is today's demo, seen from AWS. Requests: our students and librarian. This database spike: the 30-student test. SQS messages and Lambda invocations: every email. And these Lambda errors: the fake addresses, caught by the dead-letter queue."*

**10.3** **Ctrl + Tab** to **T14 Alarms** → **F5**.
👀 All **OK**.
🎙️ *"And all the alarms are back to OK."*

**10.4** 📍 **Alt + Tab → W1** → top left logo (back to the home page).
🎙️ *"So everything a student or librarian does in the app is handled by AWS: **CloudFront** and **WAF** at the front, **Elastic Beanstalk** with **Auto Scaling** across two zones, data in **RDS**, secrets in **Secrets Manager**, covers in **S3**, reliable emails with **SQS, Lambda and SES**, daily jobs from **EventBridge**, and everything watched by **CloudWatch** and **SNS**. Thank you for watching."*

**10.5** ⏹️ **Stop Recording**.

---

# PART 3: Edit the video in Clipchamp (1–2 hours)

**E.1** Start → type `Clipchamp` → open → **Create a new video**.
**E.2** **Import media** → `Desktop\demo-video` → select all the clips → **Open** → drag them onto the timeline **in chapter order** (1, 2, 3, … 9, the 9-extra clip, 10).
**E.3 Opening title (4 s):** left menu **Text** → drag a title style to the very start → type: *CST Library Reservation System: live on AWS* / your name · student ID · module.
**E.4 Chapter cards (2 s each)** before every chapter: *Chapter 1: Welcome to the library*, *Chapter 2: Tashi joins and finds a book*, …
**E.5 App/AWS corner label.** This is what makes the flow clear. **Text** → a small plain text style → place it at the top-left corner, over each part:
- 🟦 `In the app` over app parts
- 🟧 `In AWS: Amazon SQS` (the right service name) over console parts

**E.6 Transitions:** left menu **Transitions** → **Cross fade** → drop it on every cut between app and AWS (length 0.3–0.5 s).
**E.7 Zoom on every 🔎 moment:** click the clip → **Split** (scissors) just before and just after → select the middle piece → drag the corner handles on the preview to about 150 %, centred on the log line, message or email.
**E.8 Cut out:**
- passwords being typed (Chapter 2 sign-up, Chapter 8 command)
- silences, waiting and mistakes (select → **Split** → **Delete**)

**E.9 Speed up** slow bits (loading, waiting for logs): select → **Speed** → **2x–4x**.
**E.10 Blur anything private:** **Effects** → **Blur** on that piece, or put a black **Shape** over it.
**E.11 Music (optional):** **Music & SFX** → a calm track → under the timeline → **Volume 10 %**.
**E.12 End card (4 s):** *AWS services used: CloudFront · WAF · Elastic Beanstalk · EC2 Auto Scaling · ALB · RDS PostgreSQL · Secrets Manager · S3 · SQS · Lambda · SES · EventBridge Scheduler · CloudWatch · SNS · Terraform*, then *Thank you*.
**E.13** Watch the whole video once from start to end. Check the sound, that nothing private shows, and that each ⭐ moment is clear.
**E.14** Top right **Export** → **1080p** → the file saves to **Downloads**.

# PART 4: Upload and hand in (15 min)

**U.1 YouTube:** `youtube.com` → **Create → Upload video** → choose the file → title *CST Library Reservation System: AWS Final Project Demo* → **Visibility: Unlisted** → paste the chapters into the description (change the times to match your video):
```
0:00 Welcome to the library
0:45 Tashi joins and finds a book
2:45 Reserve, and the email arrives
4:45 One copy, two students
7:45 A new book arrives
9:45 At the circulation desk
11:45 Every morning at 8 AM
13:15 30 students, one copy, and a failure
16:15 Safe and always on
18:15 The whole day on one screen
```
**or Google Drive:** upload → right-click → **Share** → **General access: Anyone with the link (Viewer)** → **Copy link**.
**U.2** Open the link in an **Incognito** window to check it plays for others.
**U.3** Paste the link into your report (the Demonstration section) and your submission.

# PART 5: Clean up afterwards (5 min)

**C.1** **SQS → library-notifications-dlq → Purge**. **CloudWatch → Alarms**: all OK.
**C.2** Librarian: **Books**: no test books left · **Members**: Test Student active, Practice Student deactivated.
**C.3** If you switched on `demo.tfvars`, switch it off:
```powershell
cd "C:\Users\HP\OneDrive\Desktop\aws-final-application\infra"
terraform plan "-var-file=terraform.tfvars" "-out=tfplan"
terraform apply tfplan
```

---

# Problems while recording

| Problem | What to do |
|---|---|
| **Emails** row stays **In SQS** | The recipient isn't verified in SES. Use only Tashi (`+studenta`) and Karma (`+studentb`). |
| Email not in Outlook | Look in **Junk Email**. Show the Lambda `email_sent` line instead. |
| No **Reserve a copy** button (you see *Join the waitlist*) | Clean Code is already held or on loan. Repeat Step 4. |
| **Renew** isn't greyed out | Karma isn't on the waitlist. Do 4.2 first. |
| "Too many attempts" when signing in | The sign-in rate limit: wait 15 minutes. Don't sign in and out repeatedly. |
| Log line not there yet | Wait 10 seconds → **Refresh**. Make sure you opened the **newest** log stream. |
| A graph is empty | Wait 3–5 minutes, set **1h**, and refresh. |
| The alarm isn't red yet | Wait a few more minutes, then record Chapter 8 Part B. |
| The load test fails to log in | Wrong `LIB_PASSWORD`. Check the librarian password. |
| Elastic Beanstalk console: *"The quota has been exceeded"* | Refresh, or open `https://ap-south-1.console.aws.amazon.com/elasticbeanstalk/home?region=ap-south-1#/environments`. |
| A chapter goes wrong | Reset what it changed and record **only that chapter** again. |

---

# Checklist: the app → AWS → app flow in every chapter

| ☐ | Chapter | 🟦 In the app | 🟧 In AWS | 🟦 Back in the app |
|---|---|---|---|---|
| ☐ | 1 Welcome | home page | CloudFront | same URL |
| ☐ | 2 Joins & finds | **Join**, search | CloudWatch log, Secrets Manager, RDS | **Reserve a copy** button |
| ☐ | 3 Reserve | **Reserve a copy** | SQS trigger → Lambda `email_sent` | **Emails: Sent**, inbox, bell, My Library |
| ☐ | 4 Two students | waitlist #1, check out, Renew greyed, check in | Lambda logs, SES stats | **Karma promoted** + email, cancel |
| ☐ | 5 New book | **Add book** + **Auto-fill** + **Upload cover** | **S3 object** | **presigned URL**, edit, delete |
| ☐ | 6 Desk | **Walk-in checkout**, **Deactivate** | Logs Insights | **Emails** list |
| ☐ | 7 8 AM | **Run daily jobs now** | EventBridge + Lambda test | Emails / activity |
| ☐ | 8 Pressure | **1 reserved, 29 waitlisted** | RDS, `email_failed`, **DLQ**, **alarm**, **SNS email** | app still works |
| ☐ | 9 Always on | probe | **terminate EC2**, WAF | still 200, 403, Auto Scaling |
| ☐ | 10 Finale | – | dashboard, alarms OK | home page + summary |
| ☐ | – | no account ID, passwords or secret values visible | | |
