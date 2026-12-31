# Writing for ParkiWell

This guide covers every word a person reads or hears in the app: screens,
notifications, errors, accessibility labels, coaching, and generated reports.
Read it before you add or change text.

## Voice

ParkiWell sounds like a thoughtful person who knows the app well and respects
your time. The reader is an adult who may be tired or in pain, and who has used
many apps before this one. The text is calm, warm, and exact. It does not cheer,
teach, or apologize.

### Before you write

Ask three questions. If a text has no answer to the first one, leave it out.

1. What does the person want to know or do at this point?
2. What changes for them after they read this?
3. Which form is easiest to read: a label, a value, a list, or a sentence?

### Write about the person

Say what someone can do, what they did, or what will happen for them. The app is
the subject only when it acts on its own.

| Instead of | Write |
|---|---|
| Home starts with movement, after any dose you need to record. | (nothing) |
| Your scheduled doses will appear here so you can record them. | Add your medications to start tracking your daily doses. |
| This symptom entry hasn't been saved. | If you leave now, this entry will be lost. |
| The routine goes on with the next exercise. | You'll move on to the next exercise. |

### Explain only what changes a decision

Do not describe how a page is ordered, how data is stored, or why a rule exists,
unless the person needs it for the choice in front of them. Privacy, deletion,
cost, and medication safety always count as needed.

| Instead of | Write |
|---|---|
| Members can report and block each other, so each post needs an account. | An account is required to participate. |
| Earlier days keep the schedule they had. | Doses you've already recorded stay the same. |

### Say it the way people say it

Read the sentence aloud. If you would not say it to someone at a table, write it
again. Use contractions, everyday verbs, and one idea in each sentence. A short
text that sounds cut off is worse than a slightly longer one.

| Instead of | Write |
|---|---|
| Chair to hold | Chair for support |
| A place where your phone can stand safely | A safe place to set up your phone |
| Rate how much trouble you had with sleep. | How much trouble did you have with sleep? |
| Try another word or fewer filters. | Try a different search or remove some filters. |

"Cannot" stays in legal text, in consent, and on the pages that erase
everything.

### Say who did what

Name Motion Coach, the camera, or your phone when something did not work. A
person should never read that they failed.

| Instead of | Write |
|---|---|
| No complete repetitions were found. | Motion Coach couldn't count any completed repetitions. |
| Your repetitions were not clearly visible. | The camera couldn't see your repetitions clearly. |

Write "we" only for the people of ParkiWell. Never use it for the camera or for a
video, because nobody looks at them.

### Give each element one job

| Element | Job | Example |
|---|---|---|
| Page title | Names the place | Symptom history |
| Section heading | Names what is below | Recent symptoms |
| Row or option | What you get, in words people say | Past sessions and exercise reports |
| Description | One thing that the title does not say | You'll get a notification at each scheduled time. |
| Button | A verb and what it acts on | Stop tracking |
| Status | The state in two to four words | Backup incomplete |
| Question in a dialog | What you decide | Stop tracking Carbidopa-Levodopa? |
| Text in a dialog | What happens, then what stays | ParkiWell will remove its upcoming doses and reminders. Your previous dose records will remain in your history. |
| Error | What failed, whether anything is lost, what to do | Couldn't back up your records. They're still saved on this device. Try again in a few minutes. |
| Live coaching | The next movement | Raise your arms |

When you finish a page, read it from top to bottom. If two elements say the same
thing, remove one.

### Show data as data

Two or more facts of the same kind are labels and values, not a sentence.

| Instead of | Write |
|---|---|
| The latest score was 100/100, 27 points higher than the average of the 4 sessions before it (73/100). | Latest score: 100/100. Previous 4-session average: 73/100. 27 points higher. (three rows) |
| Every day at 7:00 AM, 11:30 AM, and 2:05 PM | Days: Every day. Times: 7:00 AM, 11:30 AM, 2:05 PM. (two rows) |

A sentence built from data is written out for zero, one, two, many, and unknown.
With one or two repetitions, say how few there are.

### Suggest, never order

A suggestion about a movement says that it is optional in the same sentence and
at the same size. On a page: "If it feels comfortable, raise your arms a little
higher." While someone exercises: "Raise your arms a little higher, if
comfortable."

### What good text here looks like

A whole page, from top to bottom:

> **Medications**
> No medications yet
> Add your medications to start tracking your daily doses.
> [Add a medication]

> **Session paused**
> You've completed 2 repetitions. Keep ParkiWell open so you don't lose them.
> Recording is paused. After 2 minutes, the camera turns off and this video is
> deleted. Your repetitions still count.
> [Resume session] [End session and view results]

## Punctuation, numbers, and dates

- Use sentence case. Motion Coach, ParkiWell, Parkinson's, Apple, Google, and
  official program titles keep their capitals.
- Use numerals for counts, times, scores, and durations. Write a range as
  "3 to 5 repetitions".
- Join two plain facts with a middle dot through `MetadataLine`:
  "Seated · 3 to 5 repetitions". Show more facts as labels and values.
- Put a comma before "and" in a list of three or more.
- Dates: "Today, 7:29 PM", "Yesterday, 11:30 AM", "Sat, Dec 26, 6:45 PM", and
  "Monday, December 28" as a heading. Add the year for another year.
- Do not use em dashes, exclamation marks, or "please".
- Use straight apostrophes and quotation marks in every string.

## Headings and descriptions

A heading names the purpose of a screen or section: "Medication history", not
"Know what you took". Do not add a heading that repeats the navigation title.

A description tells the reader something that the heading and the control do
not. Leave it out when there is nothing to add. A screen, card, or setting does
not need a title, a description, and a button each time. Keep every line about
privacy, consequences, and data.

| Heading | Weak description | Useful description |
|---|---|---|
| Medication reminders | ParkiWell can remind you when it is time for your medication. | You'll get a notification at each scheduled time. |
| Weekly goals | Set goals for your weekly practice. | Choose how many movement and speech sessions you'd like to complete each week. |

## Empty states

Say what is missing, and offer one way to start: "No medications yet", then
"Add your medications to start tracking your daily doses." A cheerful headline
is not needed.

These situations differ, so give each its own words and action: nothing has been
recorded, nothing matches the filter, records are loading, records could not be
loaded, and the person is not signed in.

## Errors and status

An error message covers the parts that apply, in this order:

1. What happened.
2. Whether the person's information is safe.
3. What they can do next.

"149 changes haven't been backed up. They're still saved on this device." is
better than "Backup needs attention". Name the actual cause, and use different
words for different causes: camera access that is turned off is not a missing
camera. Do not guess at a fix, such as "Close other apps", when the cause is
unknown. When someone cancels an action, including a sign-in, do not show an
error.

## Questions about loss

A question in a dialog names what is lost and what stays before it offers an
answer. From three facts on, use a `DialogList` with a label, such as
"Permanently deleted:" and "Kept on this device:". Put a warning that must not
be missed in a `StatusCard` directly above the answers.

## Medications

The app records what the person reports. It does not know what they took or what
they should take.

- Buttons change a record: "Mark as taken", "Mark as skipped", "Edit dose
  record". Never write "Take".
- "Scheduled for 8:00 AM" and "Recorded as taken at 9:15 AM" are different
  facts. Show both when they differ.
- A dose of today without a record is "Not recorded yet", and an earlier one is
  "Not recorded". Never write "Missed".
- Write "Stop tracking" for a medication, never "Stop". The shorter form can be
  read as advice about treatment.
- "All doses recorded" includes skipped doses. "All doses taken" does not.
- Never suggest taking an additional dose. Recording one that was already taken
  is described as that.

## Accessibility labels

A label gives the name, the value, and the state in the order a person would
say them: "Moderate, severity 3 of 5", with the selected state set through
semantics and not in the text. A chart has a sentence with the same facts. An
icon that repeats its label is hidden from the screen reader. Show a score such
as "76/100" with `ScoreText`, which a screen reader reads as "76 out of 100".

## Vocabulary

| Term | Meaning | Not |
|---|---|---|
| log (a symptom, an activity) | What a person does to add something to a history | record, complete |
| record (a dose), recorded dose | An answer about a dose: taken or skipped | log |
| symptom entry | One symptom at one time | record, symptom record |
| dose, scheduled dose, unscheduled dose | One occurrence of a medication | additional dose, extra dose |
| Not recorded yet | A dose of today without an answer | |
| Not recorded | A dose of an earlier day without an answer | Missed, not taken |
| Unknown | In a health summary: ParkiWell does not have the medication's full schedule for the period, so it cannot count the doses without an answer | 0, none |
| Stop tracking, Resume tracking | End and restart a schedule in the app | Stop, start again |
| Inactive medications | Medications that are not tracked | Stopped medications |
| Remove dose record | Take back an answer | Clear |
| your focus | The choice of setup and of the row in Profile. The legal texts say "focus areas" | health priorities, first choice, focus areas |
| exercise | One guided movement | movement, activity |
| repetition, "rep" in tight places | One full movement and back | count, movement |
| routine | Several exercises with rests | plan |
| session | One time that someone practiced | practice, one |
| activity | Anything in the practice history | entry, movement |
| Motion Coach | The camera feature, and the actor in every sentence about the camera | we, the app, the coach |
| guide | The movement on screen, and what results are compared with | reference, reference movement, reference range, example |
| instructor | Only the person in a filmed video | guide, for a drawing |
| match score | How close a session was to the guide, 0 to 100 | movement match score, reference match score |
| suggestion | An optional tip about a movement | correction, adjustment, focus |
| exercise report | The result of one exercise | session results |
| Motion Coach results | All reports and scores | |
| recording | Camera footage only | a health record |
| video | A file from the library, or a video session | |
| health summary | The report for the person and their doctor or care team | summary, text, export |
| medication list | In a health summary: the names, strengths, and schedules | medication schedules |
| backup, back up | Records in the account | sync, copy, transfer |
| backup file | The file that can be restored | export |
| Stored only on this device | Records without a backup | Saved only on this device |
| educational video | A video without exercises | talk |
| other physical activity | A walk or a class that someone adds | other movement |
| works with Motion Coach | Label of a session | Motion Coach available, compatible |
| Health, Practice | The second and third tab | Manage, Recovery |
| Mark as taken, Mark as skipped | Record a dose now | Take, Taken (as a button) |
| severity: very mild, mild, moderate, severe, very severe | The person's own rating | strength |
| weekly goal | Sessions a person wants each week | rhythm, pace, target |
| spoken feedback | The setting for the coach's voice. Only its button in a session says "Voice", because the long name does not fit there | coach voice |
| Delete account and keep records | Withdraws the consent to store health data online | Stop storing health data online |
| restore | Bring records back from a backup file | import |
| create an account, sign in (verb), sign-in (noun) | | add an account, log in |
| display name, alias | The name shown in Community | private name |
| in view | Visible to the camera | in the picture |
| device | Where data is stored | this phone |
| phone | The object that someone positions | |

## What the app may claim

The app knows what was recorded, and nothing more.

- "Most recorded symptom: Tremor", never "you had tremor most often".
- "Most often rated mild" and "In the 30 days before that: 6 entries, most often
  moderate", never that a symptom is better, worse, or improved. The app gives
  both facts without an arrow, and the person compares them. It names a most
  frequent rating only from three rated entries on, and the period before only
  when the records reach back over all of it. When some entries of that period
  have no level, the line says how many have one: "10 entries, 3 rated, most
  often mild".
- "Not recorded" does not mean that a dose was missed.
- A higher match score is a closer match to the guide. It says nothing about
  health, progress of the disease, or recovery.
- Suggestions stay optional: "If comfortable, ...". Do not suggest that everyone
  should move more or further.
- Every exercise names the same reasons to stop: "pain, dizziness, or shortness
  of breath".
- A weekly goal is a personal choice, not a recommendation.

The legal documents in `legal/` rest on the same facts, so change both together.

These facts were checked in the code on December 28, 2026. Check them again
before you change a sentence that depends on them.

| Topic | Fact |
|---|---|
| Without an account | Records are encrypted and stored on the device only. The app contacts the server for feature flags and loads YouTube preview pictures, without an account or records. |
| Consent | Setup asks for agreement to the Terms. An account also needs consent to store health data, before any sign-in button appears. Motion Coach and AI summaries each ask separately. Every consent can be withdrawn in Profile. Withdrawing the one for health data deletes the account with its records, posts, and comments, after the records were copied to the device. The documents and the app name ParkiWell, not a person. |
| With an account | Records are also stored in the account. Records made as a guest are added to it, and they also stay on the device. |
| Signing out | Removes all records from the device. Backed-up records return after sign-in. Changes that were not backed up are lost, and so are weekly goals, focus areas, the photo, community drafts, and custom symptoms that no entry uses. Reminders are turned off. |
| Backup file | The person can export one and restore from it, with or without an account. It is not encrypted. It has no photo, focus areas, or app settings. |
| Health summary | A PDF, and a CSV file on request, made on the device from the period and the kinds of records that the person selects. At first, the name, notes, and Motion Coach results are off. The list of medications with their strengths and schedules is on, and each part can be turned off. The strength beside a name is the one that the person entered at the start of "Dose and instructions", as it is now. It is left out whenever the text could mean something else, such as a range, two strengths, or minutes. A kind without records in the period is not in the report. The PDF has room for about 80,000 letters of notes with emoji or in another script, the latest first, and says how many older notes it leaves out. The CSV file has no name and no medication list. Neither file is encrypted. The app opens the dialogs of the system to save, share, or print, and sends nothing itself. It says "saved" only after the system confirms it, and never says that a file was sent or printed. |
| Lock | The app has no lock of its own. Anyone who can unlock the device can open it and see the records. |
| Reminders | Name a medication on the lock screen only if the person allows it. |
| Drafts in Community | Encrypted on the device until they are sent, deleted, or the person signs out. |
| An unfinished symptom entry | Encrypted on the device when the app goes to the background, and offered once when the form is opened again. Continuing, starting a new entry, and signing out remove it. |
| Live camera frames, body positions | Processed on the device and discarded. |
| Motion Coach recording | A single exercise is recorded on the device for its report and deleted when the report closes. A routine is not recorded. |
| Video chosen from the library | The person's original is never deleted. |
| Session player recording | Stays on the device and is deleted when the page closes. |
| Motion Coach results | Scores, repetition counts, joint angles, timing, and feedback are stored on the device. They are backed up only when someone is signed in, has given consent, and result backup is on. |
| Google MediaPipe | Runs on the device. Sends software performance and usage data to Google and can contact it for updates. Never sends images, video, or body positions. |
| AI session summary | Off by default. Sends the scores, the number of exercises and repetitions, and the previous score of a backed-up routine to Anthropic, never a name, image, or video. Each sentence is checked against the measurements, and the app shows its own text when one does not match. |
| YouTube | Session videos are embedded from YouTube, which may collect data when a video loads. |
| Ads, analytics, crash reporting | None. Because of MediaPipe and YouTube, do not write "no tracking" or "nothing leaves your device". |

## Text built from data

Write whole sentences with values in them. Do not join fragments. Check each
one with zero, one, two, many, a missing value, and a tie, and with a long
medication or exercise name.

- "1 repetition", "2 repetitions", "No doses recorded", "1 change hasn't been
  backed up".
- Say each fact once. A heading, its card, and the details under it must not
  repeat the same observation.
- When there is not enough data, say so plainly.
- On a small screen, a heading with two or three short facts is easier to read
  than one dense sentence: "Last 14 days", then "10 symptom entries", "Symptoms
  recorded on 10 days", and "Most recorded symptom: Tremor".
- Show how many entries a statement rests on. Do not combine the severity of
  different symptoms into one number.
- A day without an entry is a day without data. It does not mean a day without
  symptoms.
- Two things recorded on the same day are not cause and effect. Without enough
  days to compare, write "There aren't enough entries yet to show a pattern."

## Spoken lines

Live feedback names what changed ("You moved a little farther that time."). When
nothing specific was measured, it states the fact ("Repetition counted.")
instead of praising. The engine compares how far each side moves. It does not
compare their timing, so no line says that both sides moved together. An
instruction starts with its verb, without "Let's". It never asks for a step
backward, which makes a fall more likely.

The coach has a recording for each sentence in
`lib/motion_coach/motion_voice_lines.dart`. After you change one, run
`scripts/build-coach-voice.py`, or the phone's own voice reads it.
