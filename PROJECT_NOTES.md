# Munawar Institute apps: complete project notes

Last updated: 13 Dec 2026. This document describes everything built so far, how it works, the decisions made, and what is planned next. It is meant to be given to another AI model or developer as background.

> No passwords or secret keys are in this document. The Supabase "publishable" key below is public by design: it is already inside the app's code, and security comes from the database access rules.

---

## 1. The big picture

The owner runs **Munawar Institute** (a coaching/tuition institute, about 50–80 students, up to 150). The owner gets **55% of fee revenue** and the institute gets **45%**. The owner pays teachers' salaries out of their 55%.

There are **two separate web apps**, both in one GitHub repository and both hosted free on GitHub Pages:

| App | Link | Who uses it | Where data lives |
|---|---|---|---|
| **Student Directory** (private owner app) | https://abdullah271723-stack.github.io/App-for-institute-/ | Only the owner, on their own phone | Only on the owner's phone (encrypted, offline) |
| **Munawar Institute Portal** (online app with logins) | https://abdullah271723-stack.github.io/App-for-institute-/portal/ | Owner (admin), teachers, students | Online in Supabase |

- **GitHub repository:** `abdullah271723-stack/App-for-institute-` (public). The default branch `main` is what GitHub Pages publishes. Every push to `main` redeploys within 1–2 minutes.
- **Working branch used by Claude:** `claude/student-directory-v1-5-53y4yj`. Changes are committed there, tested, and pushed to `main` **only after the owner approves**.
- Both apps are plain HTML/CSS/JavaScript in single files. There is no build step and no framework.

---

## 2. App 1: Student Directory (current version 1.12)

### Files (top level of the repo)
- `index.html`: the whole app (about 108 KB).
- `sw.js`: service worker for offline use. **Bump `VERSION` whenever any app file changes**, so phones pick up updates. The current value is `students-v1.12`. It deliberately **ignores the `portal/` folder**, so it never caches the portal.
- `manifest.webmanifest`: install-as-app settings. **Must not be changed or deleted**, as the owner asked.
- `icon-192.png`, `icon-512.png`: app icons. **Note:** the owner wanted new "open-book" icons in v1.5, but those PNG files never arrived, so the **old icons are still in use**.

### How it stores data
- Everything is in the phone's **IndexedDB**. Every record is **AES-GCM encrypted** with a random data key.
- The data key is locked twice: once by a **4-digit PIN** and once by a **recovery code** shown at setup.
- Auto-lock after a time in the background. Backup/export to a JSON file and import.
- Settings ("meta") keys: `keys`, `fails`, `autolock`, `lastBackup`, `share` (owner's % share, default 55), `sign` (signature name used in WhatsApp messages).
- **Nothing is sent to the internet.** Because of this, the app can't share data with teachers. That is why the Portal (App 2) was created.

### Record types (one encrypted store)
- **Student** (no `kind`): `id, name, phones[{num,label,main}], phone, cls (class/batch), note, photo (small JPEG data URL), admDate, fee (monthly ₹), feeFrom, payments[{id, p:'YYYY-MM', amt, on:'YYYY-MM-DD'}], closed (true if the student left), created, updated`.
- **Enquiry** (`kind:'enq'`): name, parent, phones, interest, source, date, status (`new`/`follow`/`joined`/`lost`), follow-up date, joinedOn, notes.
- **Attendance day** (`kind:'att'`): `date, batch (class or "All"), who ('t' for teachers), present[ids], absent[ids]`, or `holiday:true`.
- **Teacher** (`kind:'tch'`): name, phones, subject, photo, note, `salary` (monthly ₹).

### Features
**Students tab**
- List, search, class filter chips, call buttons, multiple phone numbers per person (★ marks the main number).
- **Missing details** box (v1.8): "X students have no fee set / no admission date / no class or batch / no phone number". Tap a line to filter the list. Closed students are ignored.
- **Closed** tick box on the student form (v1.8): the student is hidden from attendance and missing-details counts, and shown faded with a "Closed" label.
- Backup reminder if there's no backup in 30 days.

**Fees tab**
- Fees fall due monthly on the admission day. "Count unpaid fees from" date.
- Overdue, due today and coming-up lists, with Paid buttons and WhatsApp reminders.
- **💰 My profit** (v1.9): pick a month and see fees collected (payments received in that month), the Munawar Institute share (45%), your share (55%, editable), minus each teacher's monthly salary, and **your profit**. Salaries use each teacher's *current* salary for every month (no salary history yet).
- **📅 All fees by month** (v1.10): any month from the past up to 12 months ahead. Every student's fee for that month shows Paid/Unpaid, with **Paid** / **Paid early** (advance payment) buttons, × to remove a payment (with Undo), All / Not paid / Paid filters, and a summary (Paid x/y, Received, Remaining).
- **Search** in All fees by month (v1.11): name, class, or 3+ digits of a phone number. The search stays while marking.
- Advance payments count in "Collected" and in profit for the month the money was **received**.
- **Closed students still appear in Fees if they have unpaid months.** The owner hasn't decided whether to change this.

**Enquiries tab:** follow-ups, statuses, WhatsApp message, notes.

**Attendance tab**
- Students and teachers attendance, monthly calendar, day view, holidays.
- Taking attendance uses **swipe cards** (right = present, left = absent) plus ✓/✗ buttons and **Skip** (v1.6). Undo is available.
- **Saves automatically after every mark** (v1.7), so leaving the screen never loses marks.
- On the review screen the **"Not marked" box is a button** (v1.7) that starts a card round of only the unmarked people. Tapping a person cycles Present → Absent → Not marked.
- **No repeat marking** (v1.8): if Class 10 was marked first, "All students" skips anyone already marked in another class that day, and the other way round.
- WhatsApp "absent" message to parents.

### Version history
1.5 (owner's upload: teachers attendance, multiple phone numbers) → 1.6 Skip → 1.7 autosave + Not-marked round → 1.8 missing details, Closed, no repeat marking → 1.9 My profit + teacher salary → 1.10 All fees by month / advance payments → 1.11 search in fees by month → 1.12 service-worker fix so it never caches the portal.

---

## 3. App 2: Munawar Institute Portal (current version 0.2)

### Files (`portal/` folder)
- `index.html`: the whole app.
- `setup.sql`: the complete database setup. It is **idempotent**: the owner pastes it into the Supabase SQL Editor and runs it, and it is safe to run again.
- `supabase.js`: the Supabase JavaScript library (v2.120), stored locally rather than loaded from a CDN.
- `pdfjs/`: PDF.js 4.10 "legacy" build (`pdf.min.mjs`, `pdf.worker.min.mjs`, LICENSE), so PDFs display inside the app on all phones.
- `manifest.webmanifest`: "Add to Home screen" settings. It reuses the main app's icons.
- No service worker: the portal needs internet.

### Supabase project (free plan)
- Project URL: `https://wpvrlnrngceysbnoezdt.supabase.co` (project code `wpvrlnrngceysbnoezdt`, region South Asia / Mumbai, project name "Munawar institute").
- Publishable (public) key: `sb_publishable_9ZOqxXA-qI0ZXu_AGRFu6w_6xqjqfXA`
- **Confirm email** is OFF (required, because logins use made-up email addresses).
- SQL Editor: https://supabase.com/dashboard/project/wpvrlnrngceysbnoezdt/sql/new
- The database password was once pasted in a chat, and the owner was advised to **reset it** (Project Settings → Database). The app never uses it.
- **Still to do before students log in together on one Wi-Fi:** raise Authentication → Rate Limits → "sign-ups and sign-ins" from 30 to about 150 per 5 minutes.
- Free plan limits (approximate): 50,000 monthly users, 500 MB database, 1 GB file storage, 5 GB downloads/month. The project pauses after about 7 days with no use.

### How logins work
- People log in with a **login ID + password**, not an email. The app turns the ID into a fake email: `ID@portal.munawar.app`. No email is ever sent.
- Roles are kept in `profiles.role`: `admin`, `teacher`, `student`, `pending`.
- The **very first account created becomes admin**. Every later sign-up starts as `pending`, with no access, until the admin makes it a teacher. The owner is currently the only admin.
- Teachers are created by the admin in the app (a temporary second Supabase client signs them up, so the admin stays logged in).
- Students get logins in bulk from the admin. A database function (`admin_create_login`) creates them directly, so there are no sign-up rate limits. The ID format is **firstname.class**, e.g. `ali.10`; duplicates become `ali2.10`. Passwords are 6 random characters, shown once to the admin to copy or send by WhatsApp.
- The admin can set new passwords (`admin_set_password`), turn teachers off, mark students "Left" (blocks login), and remove logins (`admin_delete_login`).
- Everyone can change their own password.

### Database tables (all with row-level security)
- `profiles(id → auth.users, login, name, role, active)`
- `classes(id, name)`
- `teacher_classes(teacher_id, class_id)`: which classes each teacher may mark.
- `students(id, name, class_id, active, user_id → profiles)`. The portal has **no fees and no phone numbers**; those stay in the Student Directory.
- `attendance(date, student_id, class_id, status 'p'/'a', marked_by, updated_at)`, one row per student per day. No row means not marked.
- `subjects(id, class_id, name, sort)`, `chapters(id, subject_id, name, sort)`, `items(id, chapter_id, kind 'pdf'/'video'/'text', title, body, url, file_path, file_size, sort)`.
- Storage bucket `library` (private, PDF only, 25 MB max). File path: `<class id>/<random>.pdf`.

### Access rules (enforced by the database, tested)
- **Admin:** everything.
- **Teacher:** sees only their own classes and active students, and can mark attendance only for those. No library, fees or other classes. Cannot change classes, students or their own role.
- **Student:** sees only their own class, their own student row and their own profile, plus the library for their class (subjects, chapters, items and PDFs). **Cannot see attendance** (the owner decided students should not see "My attendance"), other students, or other classes' files, even with the exact file path. Cannot upload or edit anything.
- **Not logged in:** nothing.
- Helper functions: `is_admin()`, `teaches(class)`, `is_student_of(class)`, `has_admin()` (the only one callable without login, used for the first-time setup screen).

### Features
**Admin**, with four tabs:
- **Attendance:** classes for a date, with counts and "Marked by".
- **Students:** classes, adding many students (one name per line), **🔑 Create logins**, edit, Left, password reset.
- **Library:** class → subject → chapter → items: **📄 PDF** upload, **🎥 Video** (paste an *unlisted* YouTube link; it plays inside the app via youtube-nocookie embed), **❓ Q&A** (typed important questions). Edit, delete and ▲▼ reorder.
- **Teachers:** add with ID and password, choose classes, turn off, new password.

**Teacher:** "My classes" → tap P or A per student, tap again to clear (for late-comers), **Not marked** filter, **Mark the rest present**. Every tap is saved straight away.

**Student:** Library only. Subject tiles → chapters → items, with **New** badges for 7 days. PDFs are drawn with PDF.js and **saved on the phone after the first open** (IndexedDB `munawar-portal-files`). The phone back button works.

### Testing approach used (owner agreed)
1. Build on the working branch and test locally with Playwright (headless Chromium) against the real Supabase project.
2. Use **temporary fake accounts and data**, named `zztest-*` and classes `ZZTest`/`ZZOther`. When an admin is needed, create a pending `zztest-admin` and have the owner promote it with one SQL line.
3. Run **direct database security checks**: try to read or write what each role must not reach.
4. Delete test files, give the owner a **clean-up SQL**, check that it's gone, then push to `main` **only after the owner says "live"**.
- **Not tested:** YouTube playback (the test machine can't reach YouTube). The owner should check one video on a phone.
- Realtime updates are not used: the admin sees teachers' marks on opening or refreshing the Attendance tab, or when returning to the app.

---

## 4. How the owner likes to work (important for any assistant)
- The owner uses a **phone**, is **not a programmer**, and likes **simple, step-by-step instructions with direct links**. Screenshots are how they report problems.
- **"Ask before you start, wait for my approval, let's have a conversation first"**: discuss and agree a plan before building. Ask before pushing anything live (to `main`).
- Prefers things **cheap or free**.
- Wants teachers and students to have their **own ID and password**.
- Earlier ideas that were discussed but **not chosen for now**: an Android APK / Play Store app (wrapping the portal; Play Store needs a $25 developer account, 12 testers for 14 days for personal accounts, a privacy policy, and a link-check file at the domain root), running their own server (VPS), and a home dashboard. The owner said to "forget" the APK for now and focus on a normal web app.

---

## 5. What's planned next: Doubts + Assignments (agreed in discussion, NOT built yet)

**Storage decision:** keep **Supabase** for logins and text (questions, replies, marks, comments, small previews). Store **files (photos, PDFs) in Google Drive** of a **new institute Gmail**, through a small **Google Apps Script** web app.
- The script checks the student's Supabase login token (by calling Supabase's `/auth/v1/user`) before saving or serving a file.
- Files are saved into folders like `Assignments/10th/Physics Ch 3/Ali Khan`, so the owner can also browse them in the Drive app.
- Reasons for this choice: cheapest (15 GB free, about ₹130/month for 100 GB), nothing to maintain, and one login for students.
- A separate new database or own server was considered and rejected: two logins, more maintenance, risk of data loss.

**Speed plan:**
1. Shrink photos on the phone before upload (to about 150–250 KB per page).
2. Keep tiny previews (about 15–20 KB) in Supabase, so lists load instantly.
3. Save opened files on the phone.
4. Upload in the background with retry.
5. Preload the next submission while the admin checks the current one.
6. A keep-awake timer for the Google script.
7. An "Open in Drive" button for the admin.

**Feature plan (suggested defaults; owner still to confirm):**
- **Build order:** Doubts first, then Assignments.
- **Doubts:** a student asks with text plus photos or a PDF; the admin replies with text plus a photo or PDF; the student sees "Answered ✓". Doubts are **private**, and the admin has a **"Share with class"** button.
- **Assignments:** the admin creates one in a chapter (instructions, optional PDF, **due date**). Students submit photos (several pages) or a PDF. The admin sees submitted / late / missing and gives **marks + a comment**. **Late submissions are allowed, marked "Late"**.
- Only the **admin** answers and checks for now; teachers maybe later.
- File types: **photos and PDFs**.
- Library PDFs stay in Supabase for now; they could move to Drive later.
- **Next step when the owner says "go":** a step-by-step guide to create the institute Gmail and deploy the Apps Script, then one more Supabase setup SQL, then build → test with fake data → owner approval → live.

### Other open items
- New "open-book" icon PNGs were never uploaded.
- Should Closed students be removed from fee reminders?
- Salary history by month (profit currently uses current salaries).
- Raise the Supabase login rate limit before class-wide logins.
- Owner to check YouTube playback on a phone.

---

## 6. A prompt template you can reuse

> You are helping me with my institute's two web apps (details in the attached project notes). I am not a programmer and use a phone, so explain simply, step by step, with direct links.
> Rules: talk with me first and wait for my approval before building; work on the branch `claude/student-directory-v1-5-53y4yj`; test with fake data (zztest accounts, ZZTest classes) and clean up afterwards; ask me before pushing anything to `main` (which makes it live); bump the version number (and `sw.js` VERSION for the Student Directory) on every change; never change `manifest.webmanifest`; keep fees, profit and phone numbers only in the private Student Directory app.
> Today I want to: **[describe the next feature, e.g. "build Doubts + Assignments with Google Drive storage as planned in section 5"]**.
