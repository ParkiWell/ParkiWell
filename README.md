<div align="center">

<img src="marketing/readme/mark.webp" alt="" width="104">

# ParkiWell

**Medications, symptoms, movement, and speech in one place,<br>for people living with Parkinson's.**

[Website](https://parkiwell.com) · [Motion Coach](#motion-coach) · [Health records](#health-records) · [Privacy](#data-and-privacy) · [Run it locally](#run-it-locally)

</div>

<p align="center">
  <img src="marketing/readme/overview.webp" alt="Four screens of ParkiWell: Home with the next dose, Motion Coach counting arm raises, an exercise report, and today's medications. Exercise video: National Institute on Aging, NIH." width="100%">
</p>

ParkiWell helps you keep track of medications and symptoms, exercise with
feedback from your phone's camera, and bring a clear summary to your next
appointment. It works offline and does not need an account.

ParkiWell is in development for iPhone and Android and is not in the app stores
yet.

## Motion Coach

Motion Coach uses the front camera to count repetitions and show how far you move
while you exercise. Place the phone in front of you, raise one hand when you are
ready, and follow one instruction at a time. You can take a break whenever you
need one.

<p align="center">
  <img src="marketing/readme/motion-coach.webp" alt="Motion Coach: the instructions for arm raises, the live count in a routine, the report with a suggestion, and the video beside the demonstration. Exercise video: National Institute on Aging, NIH." width="100%">
</p>

Afterward, a report shows how many repetitions you completed and how far you
moved compared with the demonstration and with your earlier sessions. It ends
with one suggestion for next time, and you can watch any repetition beside the
demonstration.

There are 17 seated and standing exercises and four routines. The camera can
follow 14 of the exercises, and you can do all of them without it. Images are
processed on the phone and are not uploaded. Motion Coach is not a medical
assessment.

## Health records

<p align="center">
  <img src="marketing/readme/records.webp" alt="Symptom history with entries by symptom, Practice with weekly goals, a health summary for an appointment, and the choice of what comes first on Home." width="100%">
</p>

### Medications

Set times for a medication, or choose "Once a day, at any time" or "As needed".
Record each dose as taken or skipped, for today or any earlier day, at the time
it was actually taken. You can correct a record, undo a change, and look back
through the dose history. Reminders follow the schedule and can hide medication
names on the lock screen.

### Symptoms

Log one or several symptoms at once, rate their severity, and add a note. You can
also add symptoms of your own. Trends show how often you logged each symptom and
how its severity varied, compared with the period before. The app does not draw
medical conclusions from them.

### Health summary

Choose a period and the records to include, then save, print, or share the
summary as a PDF. You can also export the records as a CSV file for a
spreadsheet.

### Practice

Watch movement and speech videos from Parkinson's organizations, and set weekly
goals if you want them. Completed sessions are added to your history. You can
also log other activities, such as a walk or an exercise class.

### Community

Read, post, and comment with an account. Resources, support groups, and urgent
help are open to everyone.

## Designed for Parkinson's

Tremor, slow movement, and low contrast sensitivity can make a phone hard to use.
ParkiWell takes them into account on every screen.

<p align="center">
  <img src="marketing/readme/setup.webp" alt="The welcome screen, the choice of what to see first on Home, Home with very large text, and Home in dark mode." width="100%">
</p>

- **Large controls.** Buttons have generous space around them. Anything that you
  can drag also has buttons that do the same.
- **Room for mistakes.** An accidental second tap on a new screen is ignored.
  You can undo a recorded dose, and deleting your data takes more than one tap.
- **Text at any size.** Layouts change for the largest text sizes, so the main
  action stays within reach.
- **Your phone's settings.** ParkiWell follows dark mode, Bold Text, Increase
  Contrast, and Reduce Motion, and has labels for VoiceOver and TalkBack.
- **A short setup.** Three screens lead to Home, where you decide what comes
  first. You can add everything else later.

## Data and privacy

| Topic | What ParkiWell does |
|---|---|
| **On your device** | Records are encrypted and stored on the device first, with or without an account. |
| **With an account** | After you agree, records are also stored in your account, and row-level security limits them to that account. Changes that you make offline are backed up when you reconnect. |
| **Camera** | Images and body positions are processed on the device and discarded. The recording of an exercise is deleted when its report closes. |
| **Files** | You can export all records to a backup file. Restoring it adds missing records and does not replace the ones you already have. Backup files and health summaries are not encrypted. |
| **Other companies** | There are no ads and no advertising or analytics SDKs, and ParkiWell does not sell data. Practice videos play through YouTube. Motion Coach's body position software sends performance, usage, and device data to Google, never images or video. AI session summaries are off by default and send scores and counts to Anthropic. |
| **Deletion** | You can delete your account and all records in the app, or delete the account and keep the records on your device. |

Read the full [Privacy Policy](https://parkiwell.com/privacy) and
[Terms of Service](https://parkiwell.com/terms), or visit
[Support](https://parkiwell.com/support).

## How it is built

ParkiWell is a Flutter app for iOS 15 and Android 7 or later.

| Part | What it does | Where |
|---|---|---|
| App | Screens, state, and encrypted storage on the device | [`lib/`](lib) |
| Body tracking | MediaPipe finds the joints in each camera image on the phone | [`ios/Runner/`](ios/Runner), [`android/app/`](android/app) |
| Motion engine | Counts repetitions, measures the movement, and writes the report. Pure Dart without a camera, network, or storage | [`packages/motion_engine/`](packages/motion_engine) |
| Backend | Optional accounts, sync, and community on Supabase. Row-level security separates the accounts | [`supabase/`](supabase) |

## Run it locally

You need Flutter 3.44.0, and Xcode or Android Studio. No account or backend is
necessary.

```bash
git clone https://github.com/ParkiWell/ParkiWell.git
cd ParkiWell
flutter pub get
flutter run -t tool/demo_app.dart   # with five weeks of sample records
flutter run                         # with an empty app
```

- [Local setup](docs/SETUP.md) lists the requirements for iOS and Android.
- [Backend setup](docs/BACKEND_SETUP.md) adds sign-in, sync, and community.
- [Contributing](CONTRIBUTING.md) explains the code, the checks, and pull
  requests.

## Medical disclaimer

ParkiWell is an organizational and educational tool. It is **not** a medical
device and does not provide medical advice, diagnosis, or treatment. Always
consult your care team about your health.

## License and credits

The source code is available to read under the
[ParkiWell Source-Available License](LICENSE). It is not an open source license.

The instructor videos in Motion Coach are from the National Institute on Aging,
NIH. Practice videos belong to their creators, who are listed in
[therapy video sources](docs/CONTENT_SOURCES.md). The typeface is Nunito Sans,
under the [SIL Open Font License](assets/fonts/NunitoSans-OFL.txt).
