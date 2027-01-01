<div align="center">

<img src="marketing/readme/mark.webp" alt="" width="104">

# ParkiWell

**Medication and symptom tracking, real-time exercise feedback, and guided speech practice<br>for people living with Parkinson's.**

[Website](https://parkiwell.com) · [Motion Coach](#motion-coach) · [Health records](#health-records) · [Privacy](#data-and-privacy) · [Run it locally](#run-it-locally)

</div>

<p align="center">
  <img src="marketing/readme/overview.webp" alt="Four screens of ParkiWell: Home with the next dose, Motion Coach counting arm raises, an exercise report, and today's medications. Exercise video: National Institute on Aging, NIH." width="100%">
</p>

ParkiWell helps you keep track of medications and symptoms, exercise with
feedback from your phone's camera, and prepare a clear summary for your next
appointment. It works offline and does not require an account.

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

The library has 17 seated and standing exercises and four routines. Motion Coach
provides camera-based feedback for 14 of the 17 exercises. All 17 can also be
practiced without the camera. Camera images are processed on the phone and are
never uploaded. Motion Coach is not a medical assessment.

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

Log multiple symptoms at once, rate their severity, and add a note. You can also
add custom symptoms. Trends show how often you logged each symptom and how its
severity varied, alongside the previous period. ParkiWell does not draw medical
conclusions from them.

### Health summary

Choose a period and the records to include, then save, print, or share the
summary as a PDF. You can also export the records as a CSV file for a
spreadsheet.

### Practice

Watch movement and speech videos from Parkinson's organizations, and set weekly
goals if you want them. Completed sessions are added to your history. You can
also log other activities, such as a walk or an exercise class.

### Community

With an account, you can read posts, ask questions, and share your experience
with other members. Resources, support groups, and crisis lines are available
without one.

## Designed for Parkinson's

Tremor, slowness, and reduced contrast sensitivity can make a phone difficult to
use. ParkiWell's interface is designed with them in mind.

<p align="center">
  <img src="marketing/readme/setup.webp" alt="The welcome screen, the choice of what to see first on Home, Home with very large text, and Home in dark mode." width="100%">
</p>

- **Large touch targets.** Buttons are large and well spaced. Controls that
  support dragging also provide button alternatives.
- **Undo and confirmations.** You can undo a recorded dose, and deleting your
  data requires confirmation. Accidental double taps are ignored when a new
  screen opens.
- **Large text.** Layouts adapt to the largest text sizes and keep the main
  action within reach.
- **System accessibility settings.** ParkiWell supports dark mode, Bold Text,
  Increase Contrast, and Reduce Motion, and provides labels for VoiceOver and
  TalkBack.
- **Quick setup.** Setup takes three short screens. You choose what appears first
  on Home and can add everything else later.

## Data and privacy

| Topic | What ParkiWell does |
|---|---|
| **On your device** | Records are encrypted and stored on the device first, with or without an account. |
| **With an account** | After you agree, records are also stored in your account, and row-level security limits them to that account. Changes that you make offline are backed up when you reconnect. |
| **Camera** | Images and body positions are processed on the device and discarded. The recording of an exercise is deleted when its report closes. |
| **Files** | You can export all records to a backup file. Restoring it adds missing records and does not replace the ones you already have. Backup files and health summaries are not encrypted. |
| **Other companies** | There are no ads and no advertising or analytics SDKs, and ParkiWell does not sell data. Practice videos play through YouTube. Google MediaPipe, which estimates body position for Motion Coach, sends performance, usage, and device data to Google, never images or video. AI session summaries are off by default and send scores and counts to Anthropic. |
| **Deletion** | You can delete your account and all records in the app, or delete the account and keep the records on your device. |

Read the full [Privacy Policy](https://parkiwell.com/privacy) and
[Terms of Service](https://parkiwell.com/terms), or visit
[Support](https://parkiwell.com/support).

## How it is built

ParkiWell is a Flutter app for iOS 15 and Android 7 or later.

| Part | What it does | Where |
|---|---|---|
| App | User interface, state management, and encrypted local storage | [`lib/`](lib) |
| Body tracking | MediaPipe estimates body landmarks from camera frames on the device | [`ios/Runner/`](ios/Runner), [`android/app/`](android/app) |
| Motion engine | Counts repetitions, analyzes movement, and generates exercise results. Implemented in pure Dart, independently of camera, networking, and storage APIs | [`packages/motion_engine/`](packages/motion_engine) |
| Backend | Optional accounts, sync, and community features on Supabase, with row-level security on user data | [`supabase/`](supabase) |

## Run it locally

You need Flutter 3.44.0 and either Xcode or Android Studio. The app runs without
an account or backend.

```bash
git clone https://github.com/ParkiWell/ParkiWell.git
cd ParkiWell
flutter pub get
flutter run -t tool/demo_app.dart   # with five weeks of sample records
flutter run                         # with an empty app
```

- [Local setup](docs/SETUP.md) covers the iOS and Android requirements.
- [Backend setup](docs/BACKEND_SETUP.md) covers sign-in, sync, and community.
- [Contributing](CONTRIBUTING.md) covers code structure, checks, and pull
  requests.

## Medical disclaimer

ParkiWell is an organizational and educational tool. It is **not** a medical
device and does not provide medical advice, diagnosis, or treatment. Always
consult your care team about your health.

## License and credits

The source code is published under the
[ParkiWell Source-Available License](LICENSE), which is not an open source
license.

The instructor videos in Motion Coach are from the National Institute on Aging,
NIH. Practice videos belong to their respective creators, listed in
[therapy video sources](docs/CONTENT_SOURCES.md). The typeface is Nunito Sans,
under the [SIL Open Font License](assets/fonts/NunitoSans-OFL.txt).
