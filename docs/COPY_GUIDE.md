# Writing for ParkiWell

This guide covers every word a person reads or hears in the app: screens,
notifications, errors, accessibility labels, coaching, and generated reports.
Read it before you add or change text.

## Voice

Write for an adult who lives with Parkinson's and has a normal vocabulary. The
text is calm, direct, and specific, in ordinary American English with natural
contractions.

- Say what something is or does. Leave out slogans, metaphors, and praise that
  carries no information.
- Describe the app's functions, not a character. Home does not "put things
  first", and a recording does not "wait".
- Use the usual name for a thing. "Severity" is clearer than "how strong", and
  "Medication reminders" is clearer than "a nudge".
- Let sentences flow. A row of very short sentences reads as if it was written
  for a child.
- Leave a line out when it repeats the heading, explains a familiar control, or
  only fills space. Keep every line about privacy, consequences, and data.
- Use "your" where it helps. A page of "Your ..." headings sounds unnatural.
- Do not replace good text for its own sake.

## Form

| Kind of text | Form | Example |
|---|---|---|
| Page title | Noun phrase, sentence case | Symptom history |
| Section heading | Names the content under it | Today's medications |
| Button | Verb and object, says what happens | Mark as taken |
| Status | States the fact, no period | Backup incomplete |
| Description | Complete sentence with a period | Completed sessions will appear here. |
| Error | What failed, then what to do | Couldn't load the video. Check your connection and try again. |
| Live coaching | A few words, readable from 2 meters | Follow the guide |

- Use sentence case. Motion Coach, ParkiWell, Parkinson's, Apple, Google, and
  official program titles keep their capitals.
- Use numerals for counts, times, scores, and durations. Write a range as
  "3–5 repetitions".
- Join short facts with a middle dot through `MetadataLine`:
  "3–5 repetitions · Seated".
- Put a comma before "and" in a list of three or more.
- Dates: "Today, 7:29 PM", "Yesterday, 11:30 AM", "Sat, Dec 26, 6:45 PM", and
  "Monday, December 28" as a heading. Add the year for another year.
- Do not use em dashes, exclamation marks, or "please".
- Use straight apostrophes and quotation marks in every string.

## Vocabulary

Use one word for one thing, and repeat it.

| Term | Meaning | Not |
|---|---|---|
| Health, Practice | The second and third tab | Manage, Recovery |
| Motion Coach | The camera feature | Motion coach, the coach, your coach |
| exercise | One physical exercise | movement |
| repetition, or rep in tight places | One execution of an exercise | movement, count |
| session | One completed or guided practice activity | practice, one |
| routine | Several exercises in sequence | longer routine, plan |
| guide | The moving reference on screen during a session | example, teacher |
| reference movement, reference video | What a report compares with | the size in the video |
| range of motion | How far a movement goes | size, how big |
| movement score, "50/100" | The score of Motion Coach | mark, points out of |
| weekly goal | Sessions a person wants each week | rhythm, pace, target |
| medication, dose | The drug, and one scheduled occurrence | pill |
| Scheduled for 8:00 AM | A dose with a time | Was due, Due |
| Not recorded | No record for that dose | Missed, Not recorded yet |
| Taken at 8:02 AM, Skipped | What the person recorded | Done |
| Mark as taken | Records the dose now | Take, Taken (as a button) |
| Other recording options | Opens the ways to record a dose | Record dose |
| Log a symptom, symptom entry | Record a symptom, and one record | 26 symptoms |
| severity: very mild, mild, moderate, severe, very severe | The person's own rating | strength |
| health priorities | What Home shows first | what matters to you |
| back up (verb), backup (noun) | Copy to the account | sync, upload |
| backup file | A file exported by the person | your own copy |
| create an account, sign in (verb), sign-in (noun) | | add an account, log in |
| display name, alias | The name shown in Community | private name |
| in view | Visible to the camera | in the picture |
| device | Where data is stored | this phone |
| phone | The object someone positions | |

## What the app may claim

The app knows what was recorded, and nothing more.

- "Tremor was the most frequently recorded symptom", never "you had tremor most
  often".
- "Not recorded" does not mean that a dose was missed.
- A higher movement score is a closer match to the reference movement. It says
  nothing about health, progress of the disease, or recovery.
- Suggestions stay optional: "If comfortable, ...". Do not suggest that everyone
  should move more or further.
- A weekly goal is a personal choice, not a recommendation.

The legal documents in `legal/` rest on the same facts, so change both together.

These facts were checked in the code on December 28, 2026. Check them again
before you change a sentence that depends on them.

| Topic | Fact |
|---|---|
| Without an account | Records are encrypted and stored on the device only. The app contacts the server for feature flags and loads YouTube preview pictures, without an account or records. |
| Consent | Setup asks for agreement to the Terms. An account also needs consent to store health data, before any sign-in button appears. Motion Coach and AI summaries each ask separately. Every consent can be withdrawn in Settings. The documents and the app name ParkiWell, not a person. |
| With an account | Records are also stored in the account. Records made as a guest are transferred when someone creates an account. |
| Signing out | Removes all records from the device. Backed-up records return after sign-in. Changes that were not backed up are lost. |
| Backup file | The person can export one and restore from it, with or without an account. |
| Live camera frames, body positions | Processed on the device and discarded. |
| Motion Coach recording | A single exercise is recorded on the device for its report and deleted when the report closes. A routine is not recorded. |
| Video chosen from the library | The person's original is never deleted. |
| Session player recording | Stays on the device and is deleted when the page closes. |
| Motion Coach results | Scores, repetition counts, joint angles, timing, and feedback are stored on the device. They are backed up only when someone is signed in, has given consent, and result backup is on. |
| Google MediaPipe | Runs on the device. Sends software performance and usage data to Google and can contact it for updates. Never sends images, video, or body positions. |
| AI session summary | Off by default. Sends the scores and the number of exercises and repetitions of a backed-up routine to Anthropic, never a name, image, or video. |
| YouTube | Session videos are embedded from YouTube, which may collect data when a video loads. |
| Ads, analytics, crash reporting | None. Because of MediaPipe and YouTube, do not write "no tracking" or "nothing leaves your device". |

## Text built from data

Write whole sentences with values in them. Do not join fragments. Check each
one with zero, one, two, many, a missing value, and a tie, and with a long
medication or exercise name.

- "1 repetition", "2 repetitions", "No doses recorded", "1 change has not been
  backed up".
- Say each fact once. A heading, its card, and the details under it must not
  repeat the same observation.
- When there is not enough data, say so plainly.

## Spoken lines

Live feedback names what changed ("Your range of motion increased."). When
nothing specific was measured, it states the fact ("Repetition counted.")
instead of praising. An instruction starts with its verb, without "Let's".

The coach has a recording for each sentence in
`lib/motion_coach/motion_voice_lines.dart`. After you change one, run
`scripts/build-coach-voice.py`, or the phone's own voice reads it.
