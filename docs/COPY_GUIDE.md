# Writing for ParkiWell

This guide covers every word a person reads or hears in the app: screens,
notifications, errors, accessibility labels, coaching, and generated reports.
Read it before you add or change text.

## Voice

Write for an adult who lives with Parkinson's and reads ordinary American
English. The text is calm, direct, and specific. It is warm because it is
considerate, not because it adds comfort or praise.

Clear does not mean as short or as simple as possible. A sentence that has been
cut down until it sounds stiff is harder to read than a slightly longer one that
sounds natural. Read each sentence aloud and ask whether a good product writer
would choose it.

- Say what something is or does. Leave out slogans, metaphors, and praise that
  carries no information.
- Use normal sentence construction: contractions, a subordinate clause where the
  ideas belong together, and words like "because", "so", and "until". A row of
  very short sentences reads as if it was written for a child.
- State a requirement directly instead of describing the mistake.
- Use the usual name for a thing. "Severity" is clearer than "how strong", and
  "Medication reminders" is clearer than "a nudge".
- Describe the app's functions, not a character. Home does not "put things
  first", and a recording does not "wait".
- Use "your" where it helps. A page of "Your ..." headings sounds unnatural.
- A welcome screen may be a little more expressive. Every other screen is
  practical.
- Do not replace good text for its own sake.

| Instead of | Write | Why |
|---|---|---|
| Email sent. Open the link in it to confirm your address. | Verification email sent. Open the link to confirm your email address. | "The link in it" is awkward |
| This password has fewer than 8 characters. | Use at least 8 characters. | States the requirement |
| Choose one or more areas to show first on Home. | Choose what you'd like to see first on Home. | The first reads like a manual |
| 6 sessions, goal met | 6 sessions completed · Goal reached | Too compressed |
| Set a weekly rhythm | Set your weekly goals | A metaphor for a plain function |
| Length not listed | Duration unavailable | The usual term |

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
  "3 to 5 repetitions".
- Join short facts with a middle dot through `MetadataLine`:
  "3 to 5 repetitions · Seated".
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
| Medication reminders | ParkiWell can remind you when it is time for your medication. | Get a notification at each scheduled dose time. |
| Weekly goals | Set goals for your weekly practice. | Choose how many movement and speech sessions you'd like to complete each week. |

## Empty states

Say what is missing, and offer one way to start: "No symptoms recorded yet",
then "Log a symptom whenever you'd like to keep a record of how you're
feeling." A cheerful headline is not needed.

These situations differ, so give each its own words and action: nothing has been
recorded, nothing matches the filter, records are loading, records could not be
loaded, and the person is not signed in.

## Errors and status

An error message covers the parts that apply, in this order:

1. What happened.
2. Whether the person's information is safe.
3. What they can do next.

"149 changes are still saved on this device but haven't been backed up." is
better than "Backup needs attention". Name the actual cause, and use different
words for different causes: camera access that is turned off is not a missing
camera. Do not guess at a fix, such as "Close other apps", when the cause is
unknown. When someone cancels an action,
including a sign-in, do not show an error.

## Medications

The app records what the person reports. It does not know what they took or what
they should take.

- Buttons change a record: "Mark as taken", "Mark as skipped", "Edit dose
  record". Never write "Take".
- "Scheduled for 8:00 AM" and "Recorded as taken at 9:15 AM" are different
  facts. Show both when they differ.
- A past dose without a record is "Not recorded", never "Missed".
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
| movement match score, "76/100" | How closely a movement matched the reference | movement score, mark, points out of |
| Exercise report | The page about one exercise, with its recording | Session results |
| Motion Coach results | The list of sessions with their scores and reports | Motion Coach history |
| Spoken feedback | The setting for the coach's voice | Coach voice |
| weekly goal | Sessions a person wants each week: "2 of 4 sessions completed", "6 sessions completed · Goal reached", "No goal set" | rhythm, pace, target |
| medication, dose | The drug, and one scheduled occurrence | pill |
| Scheduled for 8:00 AM | A dose with a time | Was due, Due |
| Not recorded | No record for that dose | Missed, Not recorded yet |
| Taken at 8:02 AM, Skipped | What the person recorded | Done |
| Mark as taken | Records the dose now | Take, Taken (as a button) |
| Taken earlier or skipped | Opens the other ways to record a dose | Other recording options |
| Clear dose record | Removes the person's answer about a dose | Mark as not recorded |
| Dose history | All recorded and unrecorded doses by day | Medication log |
| Taken at another time, Edit time taken | Records or corrects the actual time | |
| Record an earlier dose | Records a dose of another day or time | |
| Record another dose | A separate record of a dose already taken | Take another |
| Additional dose | A dose recorded beside the scheduled ones of its day | Extra dose |
| Keep one record | Says that a dose is the one already recorded | Merge |
| Stop this medication, Stopped, Start again | Ends a medication without deleting it, and brings it back | Archive, pause, discontinue |
| Log a symptom, symptom entry | Record a symptom, and one record | 26 symptoms |
| severity: very mild, mild, moderate, severe, very severe | The person's own rating | strength |
| health priorities | What Home shows first, and which shortcuts and weekly rows come right after it | what matters to you |
| movement video, speech video | A guided video of the two libraries | class, lesson |
| Suggested videos | One video of each kind on Practice, without a personal reason | More sessions to explore |
| Other movement | A walk, a class, or another movement that the person names | activity |
| You're in view | The camera can see enough | Good. Stay right there |
| back up (verb), backup (noun) | Copy to the account | sync, upload |
| restore | Bring records back from a backup file | import |
| practice history | The list of completed sessions | your results |
| System | The theme option that follows the device | Automatic |
| backup file | A file exported by the person | your own copy |
| create an account, sign in (verb), sign-in (noun) | | add an account, log in |
| display name, alias | The name shown in Community | private name |
| in view | Visible to the camera | in the picture |
| Move farther from the phone, Come back into view | How to get into view, without a step backward | Move back, Step back |
| device | Where data is stored | this phone |
| phone | The object someone positions | |

## What the app may claim

The app knows what was recorded, and nothing more.

- "Tremor was the most frequently recorded symptom", never "you had tremor most
  often".
- "Not recorded" does not mean that a dose was missed.
- A higher movement match score is a closer match to the reference movement. It says
  nothing about health, progress of the disease, or recovery.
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
| Consent | Setup asks for agreement to the Terms. An account also needs consent to store health data, before any sign-in button appears. Motion Coach and AI summaries each ask separately. Every consent can be withdrawn in Profile. The documents and the app name ParkiWell, not a person. |
| With an account | Records are also stored in the account. Records made as a guest are transferred when someone creates an account. |
| Signing out | Removes all records from the device. Backed-up records return after sign-in. Changes that were not backed up are lost. |
| Backup file | The person can export one and restore from it, with or without an account. |
| Health summary | A text file, not encrypted, made on the device from the records the person selects, and shared only through the system share sheet. |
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

- "1 repetition", "2 repetitions", "No doses recorded", "1 change has not been
  backed up".
- Say each fact once. A heading, its card, and the details under it must not
  repeat the same observation.
- When there is not enough data, say so plainly.
- On a small screen, a heading with two or three short facts is easier to read
  than one dense sentence: "Last 14 days", then "10 symptom entries", "Recorded
  on 10 days", and "Most frequently recorded: Tremor".
- Show how many entries a statement rests on. Do not combine the severity of
  different symptoms into one number.
- A day without an entry is a day without data. It does not mean a day without
  symptoms.
- Two things recorded on the same day are not cause and effect. Without enough
  days to compare, write "There aren't enough
  comparable records to show a meaningful pattern yet."

## Spoken lines

Live feedback names what changed ("Your range of motion increased."). When
nothing specific was measured, it states the fact ("Repetition counted.")
instead of praising. The engine compares how far each side moves. It does not
compare their timing, so no line says that both sides moved together. An
instruction starts with its verb, without "Let's". It never asks for a step
backward, which makes a fall more likely.

The coach has a recording for each sentence in
`lib/motion_coach/motion_voice_lines.dart`. After you change one, run
`scripts/build-coach-voice.py`, or the phone's own voice reads it.
