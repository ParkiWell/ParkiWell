<div align="center">

<img src="images/parkiwell_mark.svg" alt="" width="72">

# ParkiWell

**Medication and symptom records, guided practice, and movement feedback for people with Parkinson's.**

ParkiWell helps people living with Parkinson's track medications and symptoms,
practice movement and speech exercises, and review their records in one place.
It works offline and does not need an account.

[**parkiwell.com**](https://parkiwell.com)

</div>

---

<p align="center">
  <img src="marketing/readme/home.jpg" alt="Home with the dose to record" width="19%">
  <img src="marketing/readme/health.jpg" alt="Health with today's medications" width="19%">
  <img src="marketing/readme/symptoms.jpg" alt="Symptom trends" width="19%">
  <img src="marketing/readme/practice.jpg" alt="Practice with the weekly goals" width="19%">
  <img src="marketing/readme/motion-coach.jpg" alt="Motion Coach with a suggested exercise" width="19%">
</p>

Setup takes three short screens, and creating an account is optional.

<p align="center">
  <img src="marketing/readme/welcome.jpg" alt="Welcome" width="19%">
  <img src="marketing/readme/focus.jpg" alt="Setup: choosing what to see first on Home" width="19%">
  <img src="marketing/readme/create-account.jpg" alt="Create an account" width="19%">
  <img src="marketing/readme/sign-in.jpg" alt="Sign in" width="19%">
  <img src="marketing/readme/ready.jpg" alt="Home before the first record" width="19%">
</p>

The app is still changing, so these screenshots will be updated again.

## What it does

### Home

Home shows your next dose at the top, followed by the area you chose to see first
during setup: medications, symptoms, movement, or speech. The rest of the page
shows your day and your week.

### Medications

Set times for a medication, or choose "Once a day, at any time" or "As needed".
Record each dose as taken or skipped, for today or any earlier day, at the time
it was actually taken. You can correct a record, undo a change, and look back
through the dose history. When you stop tracking a medication, its history
stays, and you can resume tracking later. Reminders follow the schedule and can
hide medication names on the lock screen.

### Symptoms

Log one or several symptoms at once, including symptoms that you add yourself. You
can rate the severity of each one and add a note. Trends show how often you logged
each symptom and how its severity varied, for the selected period and the one
before it. The app does not draw medical conclusions from them.

### Motion Coach

Follow a seated or standing exercise in front of the phone. Raise one hand when
you are ready to start, and take a break whenever you need one. Motion Coach shows
one instruction at a time, counts repetitions, compares your movement with a
demonstration, and offers suggestions. Afterward, a report shows what you
completed, how your movement compared with the demonstration and with your earlier
sessions, and one suggestion for next time. A short tutorial explains how it
works, and you can do every exercise without the camera. Motion Coach is not a
medical assessment.

<p align="center">
  <img src="marketing/readme/exercise.jpg" alt="An exercise with its demonstration" width="19%">
  <img src="marketing/readme/session.jpg" alt="Counting repetitions during an exercise" width="19%">
  <img src="marketing/readme/report.jpg" alt="Exercise report" width="19%">
  <img src="marketing/readme/suggestion.jpg" alt="A suggestion with a picture" width="19%">
  <img src="marketing/readme/comparison.jpg" alt="Video comparison in the report" width="19%">
</p>

The instructor videos are from the National Institute on Aging, NIH.

### Practice

Browse movement and speech videos from Parkinson's programs, set weekly goals
if you want them, and keep a history of completed sessions. You can also log
other activities, such as a walk or an exercise class.

### Community

Post, comment, and find resources, support groups, and urgent help. Community is
optional and needs an account. Resources are open to everyone.

## Data and privacy

- **On the device:** records are encrypted and stored on the device first, with
  or without an account. Changes made offline are backed up when you reconnect.
- **With an account:** records are also stored in the account, after you agree
  to it. Row-level security limits them to that account.
- **Backup file and health summary:** you can export all records to a file and
  restore them later. Restoring a file adds missing records without replacing the
  ones you already have. You can also save, share, or print a health summary as a
  PDF, or export it as a CSV file for a spreadsheet, with the period and the
  records that you choose. None of these files is encrypted.
- **Camera:** images and body positions are processed on the device and
  discarded. The recording of an exercise is deleted when its report closes.
- **Other companies:** ParkiWell shows no ads, contains no advertising or
  analytics SDKs, and does not sell data. Practice videos play through YouTube.
  Motion Coach's body position software sends performance, usage, and device data
  to Google, never images or video. AI session summaries are off by default and
  send scores and counts to Anthropic.
- **Deletion:** you can delete your account and all records in the app, or delete
  the account and keep the records on your device.

Read the full [Privacy Policy](https://parkiwell.com/privacy) and
[Terms of Service](https://parkiwell.com/terms), or visit
[Support](https://parkiwell.com/support).

## Medical disclaimer

ParkiWell is an organizational and educational tool. It is **not** a medical
device and does not provide medical advice, diagnosis, or treatment. Always
consult your care team about your health.

## For developers

ParkiWell runs in local-only mode from a public checkout. Set up Flutter,
install the dependencies, and run the app on Android or iOS. Supabase is
optional for testing sign-in, sync, and community. [Local setup](docs/SETUP.md)

The contribution guide explains how to run checks and submit changes.
The source is available under the ParkiWell Source-Available License.
[Contributing](CONTRIBUTING.md) · [License](LICENSE) · [Therapy video sources](docs/CONTENT_SOURCES.md)
