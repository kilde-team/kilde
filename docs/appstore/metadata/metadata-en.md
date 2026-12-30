# App Store metadata — English (en-US)

**Issue #160 (2026-09-26) update**: rewritten to lead with transcription and
summaries (0.8.1) and to drop third-party trademarks (meeting-service names,
audio-driver names) from the description and keywords. Subtitle now carries
"record & transcribe". The previous copy (system-audio-first, 0.4.0–0.6.0)
lives in git history and in the before-record in [metrics.md](metrics.md).

## App name (≤30)

```text
kilde: Screen & Voice Recorder
```

(em dash + spaces would be 31 chars, hence the colon — metadata README)

## Subtitle (≤30)

```text
System audio + meeting notes
```

(28 chars. 0.63.0 (issue #677): the differentiator "system audio" is back in the
indexed subtitle, joined by the main use case "meeting" and its output "notes"
(transcripts and minutes — the description names both). "transcribe" moved back
to the keywords as the noun "transcription". App name unchanged. Previous:
"Record & transcribe meetings")

## Description

```text
kilde records your screen and audio together — an open-source screen and audio recorder for macOS. It captures the system audio that the built-in screen recording can't, in one click, and can transcribe the recording right on your Mac when you turn transcription on (transcription requires macOS 26 or later and the speech data for the language).

Record online meetings, calls, interviews and lectures with the system audio and your microphone in a single file, then turn them into searchable transcripts and, on Macs with Apple Intelligence, draft meeting notes (summaries and minutes are Pro features; they must be turned on).

FOR MEETINGS
Record online meetings with the other participants' voices (system audio) and your own voice (microphone) mixed into a single file. Keep the sources as separate tracks and the transcript labels each speaker (you / the other side). Meeting windows can even be detected and recorded automatically (off by default).

TRANSCRIBE AND SUMMARIZE (MACOS 26 OR LATER)
When a recording finishes, kilde transcribes it entirely on this Mac and writes a Markdown transcript next to the file. On Macs with Apple Intelligence enabled it can also draft a meeting summary (Pro). Audio and transcripts never leave your device.

FIND ANY MOMENT
Transcripts are searchable in the recording library: search the full text and jump straight to the moment it was said — no more scrubbing through hour-long recordings. Recordings are also searchable from Spotlight, and transcripts export as text, Markdown, or subtitles (SRT / WebVTT). Audio and video files recorded with other tools can be imported and transcribed too.

MEETING NOTES, Q&A AND TRANSLATION (PRO, ONE-TIME PURCHASE)
Turn recordings into meeting minutes with action items, draft follow-up messages, ask questions about a transcript (or across your whole library), and translate transcripts — all processed on this Mac with Apple Intelligence (macOS 26 or later). Pro is a one-time purchase, not a subscription. Recording and transcription remain free.

FEATURES
- Screen + system audio with zero setup (native ScreenCaptureKit)
- Record a microphone or audio interfaces at the same time (mixed or separate tracks)
- Window capture — audio is scoped to that app
- Audio-only recording (M4A), no extra driver needed
- Start and stop with global hotkeys or the Shortcuts app
- Whether you stop recording or quit the app, your file is always finalized

PRIVACY
Your recordings and transcripts never leave your Mac. The developer only receives aggregated usage statistics such as launch counts, and crash reports when the app crashes — never the content of your recordings. See PRIVACY.md at github.com/kilde-team/kilde.

REQUIREMENTS
macOS 14 or later (Apple Silicon); transcription and summaries require macOS 26 or later. Recording and transcription are free. No ads, open source (MIT).

The GUI shares the same recording engine as the `kilde` command-line tool.
Learn more at https://github.com/kilde-team/kilde
```

(Section headers in caps; Apple renders the description as plain text.)

## Keywords (≤100)

```text
speech to text,microphone,capture,window,minutes,transcription,dictation,call,lecture,srt,interview
```

(99 chars / 99 bytes. 0.63.0 (issue #677) change: dropped "system audio" (now
indexed by the subtitle). The subtitle no longer carries "transcribe", so the
noun "transcription" — the form users search — replaces the near-duplicate
"transcript"; "summary" was swapped for "minutes" (the product's own term for
the meeting summary, and a stronger search phrase next to "meeting"); the
freed space went to "call" (call recording) and "interview" (recording use
cases the description now names). Previous (0.44.0): 94 chars.
0.44.0 record: per Apple's keyword guidance, dropped words already indexed
elsewhere — "transcription" (the noun "transcript" stayed in the field and the
verb "transcribe" was indexed by the subtitle), "screen" (name) and the
redundant phrases "screen capture" / "window capture" (single "capture" and
"window" combine with the name's "screen") — and used the freed space for
"transcript", "dictation", "lecture" (singular, per the no-plurals guidance)
and "srt" (export format). Review fix (issue #607): "summary" was swapped in
for the pre-existing "minutes". "speech to text" stays; spaces inside a phrase
are allowed.)

## What's New (0.6.0)

The only change from 0.5.0 is internal (crash reporting), so the copy stays
honest and short — do not pad it with feature claims.

```text
Stability and reliability improvements.
```

## What's New (0.8.1)

```text
Adds on-device recording transcription and summaries, Shortcuts support for starting and stopping recordings, and a recording library with full-text search and playback from the exact moment. Transcription now also survives changing the save destination mid-recording.
```

## What's New (0.8.2)

The only change since 0.8.1 is the App Store screenshots (issue #266); the app
itself is identical (build number only). Keep the copy honest and short.

```text
Updated the App Store product page. No changes to the app's features.
```

## What's New (0.8.3)

The only changes since 0.8.2 are internal telemetry: recording-completion
analytics and migrating the recordings lifetime counter off the MAS
review-prompt counter (issue #159). No user-visible feature changes — #283
(update-dialog release notes) is not in the MAS build, where
UpdaterCoordinator is compiled out with `#if !APPSTORE`. Keep the copy honest
and short.

```text
Internal improvements to the app. No changes to the app's features.
```

## What's New (0.8.4)

First user-visible changes since 0.8.2: Open Folder buttons on the completion
screen and the recent-recordings rows (issue #296 / PR #297), and detection of
capture interruptions — when ScreenCaptureKit stops the stream on its own
(e.g. after a display change on macOS 26), the recording is finalized up to
that point and the app notifies (issue #298 / PR #299, engine v0.8.2). UI
terms match Localizable.xcstrings (en).

```text
Adds Open Folder buttons to the recording completion screen and the recent recordings list. Also includes a stability improvement: if the capture is interrupted, kilde now detects it, saves the recording up to that point, and notifies you.
```

## What's New (template)

```text
Summarize this version's changes in 1–3 lines (fixes and new features).
```

## What's New (0.8.5)

One user-visible change since 0.8.4: the recording engine is updated to
kilde-cli-swift **v0.9.0**, which adds an **automatic restart** after capture
interruptions (kilde-cli-swift#73 / issue #304). When ScreenCaptureKit stops the
stream on its own (e.g. after a display reconfiguration), v0.8.2 finalized the
recording right there; the engine now resumes into the same file up to 3 times.
The GUI switches the notification to a "resumed automatically" wording via
`Summary.captureRestartCount`.

```text
Screen recording now resumes automatically after interruptions such as display connection or resolution changes, continuing into the same file. If the capture cannot be resumed, kilde still saves the recording up to that point and notifies you.
```

## What's New (0.9.0)

No functional change since 0.8.5: this submission aligns the App Store version
number with the direct-distribution release v0.9.0 (issue #307 / issue #310).
The automatic restart after capture interruptions (0.8.5) and the "Open Folder"
button (0.8.4) have already reached App Store users, so the What's New copy
simply states this is a maintenance release.

```text
This is a maintenance release. The version number is aligned with the direct-distribution build. There are no changes to the recording features.
```

## What's New (0.10.0)

Two user-visible changes since 0.9.0. Recordings made with transcription
disabled can now be transcribed — with optional meeting minutes (summary) —
right from the library window (issue #321). The engine is updated to
kilde-cli-swift **v0.10.0** (issue #316) with retuned default bitrates
(kilde-cli-swift#86), bringing the default mp4 recording down to roughly
200MB per hour. The "raise the bitrate in config.json" workaround from the
release notes does not apply to the sandboxed App Store build, so it is left
out of the copy.

```text
You can now create a transcript — or meeting minutes with a summary — after the fact, right from the recording library, even for recordings made with transcription off (transcription requires macOS 26 or later; summaries need Apple Intelligence). Default H.264 MP4 recordings are also much smaller now (about 200MB per hour).
```

## What's New (0.11.0)

One user-visible change since MAS 0.10.0: transcripts can now be exported as
a plain text file from the recording library (issue #329). The export always
renders the whole transcript in the same readable `[HH:MM:SS] text` format
whatever the sidecar format is, and saving goes through NSSavePanel, which
works unchanged under App Sandbox. No engine update (the pin stays at
kilde-cli-swift v0.10.0) and no new requirements.

```text
You can now export a recording's transcript as a plain text (.txt) file right from the recording library — handy for carrying meeting text into your notes or other tools.
```

## What's New (0.12.0)

One user-visible change since MAS 0.11.0: recordings can now be paused and
resumed from the menu bar panel (issue #338). While paused the elapsed time
freezes, and paused periods are excluded from both the recorded length and
the saved file. The engine behavior itself shipped in kilde-cli-swift
v0.10.0; no engine update (the pin stays at v0.10.0) and no new requirements.

```text
You can now pause and resume a recording from the menu bar panel. Paused periods are excluded from both the recording time and the saved file.
```

## What's New (0.13.0)

The headline change since MAS 0.12.0 is a **free-disk-space check before
recordings start** (the engine v0.13.0 preflight, adopted by moving the pin
from v0.10.0 to v0.14.0). Before recording, the estimated output size is
compared against the free space at the destination: tight space shows a
warning up front, and a clearly insufficient disk refuses to start. Engine
v0.14.0 is mostly CLI-facing improvements with no effect on GUI recording.
Also includes metrics instrumentation (issue #343) with no functional change.

```text
kilde now checks free disk space before a recording starts. You get a warning up front when space is tight, and recording won't start when it clearly isn't enough — so a long recording is far less likely to fill the disk midway.
```

## What's New (0.14.0)

This release focuses on internal improvements: the recording engine has
been updated as groundwork for upcoming features (issue #352). No changes
to recording operations in the GUI.

```text
We've updated the recording engine as groundwork for upcoming features.
```

## What's New (0.15.0)

The single user-visible change since MAS 0.14.0: the capture source
(screen / window / audio only), audio sources and devices, audio track
layout ("Mix into one track" / "Separate per source"), and transcription
settings chosen in the panel are now saved when a recording is started
from the panel (button or global hotkey) and restored on the next launch
(issue #345 / PR #359). The settings are saved only for panel-started
recordings: recordings started via Shortcuts or meeting auto-detection do
not save them (both override the capture target, and meeting auto-detection
also fixes the audio inputs to the meeting setup). "Make this audio &
save location selection the default" now also saves the capture source.
No engine update (the pin stays at kilde-cli-swift v0.15.0).

```text
When you start a recording from the panel, kilde now remembers the capture source, audio sources and devices, audio track layout, and transcription settings selected there, so the next launch starts with the same setup. "Make this audio & save location selection the default" now also saves the capture source.
```

## What's New (0.16.0)

The single user-visible change since MAS 0.15.0: picking a running app in the
popover now records only that app's audio (issue #364 / PR #366). The feature
is **available on macOS 15 or later** (the Audio Process Tap of engine
kilde-cli-swift v0.16.0 — the pin was updated in PR #366); on macOS 14.x the
"Choose app audio" UI is not shown at all. It can be combined with the
microphone, but app audio and system audio cannot be recorded at the same
time (picking an app turns system audio off). The selection is stored by
bundle ID when a recording starts from the panel (the save-as-default button
does the same) and carried over to the next launch (a not-running app shows
"(not running)" with guidance when you start recording).

```text
Pick a running app in the popover to record only that app's audio (requires macOS 15 or later). You can combine it with the microphone, but app audio and system audio can't be recorded at the same time. kilde remembers your selection when you start a recording and carries it over to the next launch.
```

## What's New (0.17.0)

No user-visible change since MAS 0.16.0. As an internal improvement, the
capture source (display / audio-only) saved when a recording starts is now
stored in the same settings file as the other recording settings (the
`defaultTarget` key of config.json — issue #372 / PR #373; engine
kilde-cli-swift v0.17.0, kilde-cli-swift#123). **The save timing is
unchanged — a recording start** (the panel's start button, or the global
hotkey; recordings started via Shortcuts or the meeting auto-recorder are
not saved; the "make this the default" button saves the same content without
starting a recording), and a window selection is still kept inside
the app because a window ID is reassigned per app launch (the existing
validated restore path is unchanged). What's New keeps the "what changed,
what did not" wording precise and short (stating that the save happens when
a recording starts — an ambiguous line that could read as "saved behind your
back" was flagged by cubic before).

```text
The capture source (display or audio-only) selected when you start a recording from the panel or the global hotkey is now saved to the same settings file as the other recording settings. The save timing is unchanged (when a recording starts) and recording behavior is unchanged.
```

## What's New (0.18.0)

Tips (the MAS portion of issue #171). Three consumable IAP products
(kilde.tip.small / kilde.tip.medium / kilde.tip.large) can be purchased from
the "Support this app" section at the bottom of the panel. The issue's
"do not degrade the free experience" policy is reflected in the UI: the
section is hidden entirely when the product list cannot be fetched, and a cancelled
purchase shows nothing and a failed purchase shows a single caption line, and
neither raises an alert. The amounts follow the proposal in the issue (¥160 / ¥480 / ¥1,200;
price tiers 1 / 3 / 8 in ASC). The direct-distribution (DMG) build shows
nothing — the "link to Sponsors" part of the issue stays unimplemented until
the GitHub Sponsors application (bank setup) is done, and will be added
separately afterwards (issue #171 is scoped here to "the MAS tips pass
review"). The What's New states explicitly that every feature stays free
(conveying both the addition and what remains unchanged).

```text
Added a "Support this app" section at the bottom of the panel where you can send a tip in three amounts (store version only). All recording and transcription features remain free of charge.
```

## What's New (0.19.0)

The Transcribe action on the recording-completed notification (issue #392):
a one-tap path from the success moment, enqueueing with the settings as of
the tap (format / locale; no summary). Recordings that were already
transcribed open the existing sidecar instead of creating a `-2` duplicate.
The notification carries a security-scoped bookmark, so tapping after
changing the destination and relaunching still processes the old folder's
recording. Unsupported Macs (below macOS 26) do not get the action at all.

```text
Added a "Transcription" action to the recording-completed notification. Start transcribing a finished recording right from the notification (transcription requires macOS 26 or later and the speech data for your language).
```
## What's New (0.20.0)

Calendar meeting names (issue #393): an opt-in sub-setting of meeting
auto-recording looks up the calendar ahead of the start and names the
recording `kilde-<timestamp>-<event title>` (engine kilde-cli-swift#132,
`RecordRequest.outputTitle`). The title is also used in the recording-started
notification and the transcript heading. Permission is requested when the
toggle is turned on, and again when the panel is opened with the toggle on
and the permission still unanswered (`requestFullAccessToEvents`, macOS 14+ —
macOS has no read-only calendar grant, so the request is for full access, but
the app only reads events). Denied permission, no overlapping event, or a
lookup that has not finished all fall back to the default file name.

```text
Meetings detected by auto-recording can now be named after your calendar events. Enable "Use calendar event names for recording file names" and the overlapping event's title is used for the recording file name, the recording-started notification, and the transcript heading. The calendar is only read for this feature on-device and your calendar content is never sent over the network (off by default).
```
## What's New (0.21.0)

Automatic transcription language (issue #409, engine kilde-cli-swift#131;
design in cli-swift SPIKE-NOTES F-Q). Adds "Automatic (detect from recording)"
to the transcription language setting (the default stays "Device language").
When selected, the first 30 seconds of **each audio track** are transcribed
with the candidate locales (device language, Japanese, English) and the
locale with the highest duration-weighted mean confidence wins. Separate-track
recordings get e.g. the peer's track in English and your microphone track in
Japanese. Undecided tracks (no speech in the head window / near tie) fall
back to the device language. No new permissions; audio and transcripts
never leave the device (missing language models are downloaded from Apple,
as with fixed languages).

```text
The transcription language setting gains "Automatic (detect from recording)". It detects the meeting language from the first 30 seconds of the recording (candidates: your device language, Japanese, English) and transcribes in it; with separated audio tracks, the peer's track and your own microphone track are transcribed each in their own language. When detection cannot decide, the device language is used as before. Transcription requires "Transcribe after recording" to be enabled and macOS 26 or later with the speech data (language model) for the language (the default setting is unchanged; audio and transcripts are never sent over the network — missing language models are downloaded from Apple — as with any network request, the download reaches Apple with your IP address).
```


## What's New (0.22.0)
Importing existing files (issue #416). The library window gains an
"Import Files…" picker (multiple selection) plus drag & drop, so audio/video
files recorded before kilde — or with other tools — can be transcribed
(the GUI counterpart of `kilde transcribe`; **transcription stays free**).
Files are **copied into the output folder** — under the App Store sandbox the
app cannot write a sidecar next to an arbitrary user-selected file — as
`kilde-<date>-<original name>`, then fed into the existing transcription
queue (language/format are snapshotted when the import starts; no summary).
A file with the same name and byte size already in the folder counts as
imported, so re-importing does not duplicate (a name+size heuristic — not a
guaranteed content identity).
No new permissions; recording and transcription remain free (no purchases
except the 0.18.0 tips).

```text
The library can now import existing audio/video files (MOV, MP4, M4V, M4A, MP3, WAV, AIF/AIFF, CAF, AAC). Pick a file or drop it onto the library window — recordings made before kilde or with other tools are copied into the output folder and transcribed on device (the original file stays untouched; a file whose name and size match an existing import is not copied again). Imported recordings become searchable in the library. Importing and transcription require macOS 26 or later plus the language's speech data. Also fixed: the menu bar panel could keep the compact height used during recording after the recording ended.
```

## What's New (0.23.0)

Maintenance release with no functional change (issue #426). Its purpose is to
register the App Store preview videos (ja / en, generated in kilde#399 and
measured at 1920×1080 / H.264 / 29.9 s) — version assets are locked while a
version is in review or released, so creating 0.23.0 (PREPARE_FOR_SUBMISSION)
is the first opportunity to attach them (see the 2026-10-24 comment on
issue #160). Everything merged since v0.22.0 is selftest hardening
(issue #424) with no user-visible change. Following the 0.9.0 precedent, the
What's New copy states plainly that this is a maintenance release.

```text
This is a maintenance release with no changes to recording or transcription. It ships alongside the new app preview video on the App Store product page.
```

## What's New (0.24.0)

Opt-out for usage statistics and crash reports (issue #435). A new "Privacy"
section in the panel settings; unchecking "Send app usage statistics and crash
reports" stops Analytics immediately and Crashlytics from the next launch (SDK
behavior — FIRCrashlytics.h); reports recorded while off are deleted on re-enable. When launched with the setting off the app never
calls `FirebaseApp.configure()`. **On by default** (what is collected does not
change — what changes is that it can be stopped). This is the release that lets
docs/launch/faq.md §2 ("Can I turn it off?") answer "Yes" before the launch
posts (#157). No engine change (pin v0.19.0). The measured elements
(description / keywords / subtitle / screenshots) are unchanged.

```text
New "Privacy" setting. Uncheck "Send app usage statistics and crash reports": usage statistics (Firebase Analytics) stop immediately, and crash reports (Firebase Crashlytics) are no longer collected from the next launch. When launched with the setting off, the app does not initialize the analytics SDK at all, and anything recorded while it was off is deleted rather than sent when you turn it back on. It is on by default and nothing new is collected; your recordings, transcripts, and file names are never sent, whatever the setting.
```

## What's New (0.25.0)

GitHub Sponsors link in the direct-download version's "Support this app"
section (the remainder of issue #171). With the Sponsors enrollment done, the
direct-download route deferred from 0.18.0 is added: a button that opens the
Sponsors page in the default browser — the app makes no new network call for
this action (existing traffic such as the update check and usage statistics
is unchanged). The repository also gets a FUNDING.yml so the Sponsor button
appears (same destination). No functional change in the App Store build —
the mirror image of 0.18.0 (which was App Store–only). **The What's New copy
(MAS-facing store text) does not mention Sponsors**: referencing an external
payment route would brush against App Store rules (3.1.1) and the issue's own
"no external-payment links in the MAS build", so the copy follows the 0.23.0
maintenance-release precedent. Recording and transcription stay free. No
engine change (pin v0.19.0).

```text
This is a maintenance release with no functional changes in the App Store version. All features remain free, as before.
```

## What's New (0.26.0)

```text
Meeting summaries are now a one-time Pro purchase (no subscription). Turn on "Summarize after recording" and key points, decisions, and action items are compiled after each recording, processed on-device with Apple Intelligence (macOS 26 or later). Recording and transcription are free today.
```

## What's New (0.27.0)

The only changes since 0.26.0 are internal telemetry: aggregated usage
events for the Pro purchase flow and the meeting-summary feature
(issue #456; bucketed values only, within the "Usage statistics" scope of
PRIVACY.md). No user-visible feature changes. Keep the copy honest
and short.

```text
Internal improvements to the app. No feature changes.
```

## What's New (0.28.0)

Second Pro feature: follow-up drafts (issue #464). Copy states only what
ships — included in the existing one-time Pro purchase, on-device, and
recording/transcription stay free.

```text
Follow-up drafts have been added to Pro. Generate a draft email or chat message to send to participants from each meeting summary (processed on-device with Apple Intelligence on macOS 26 or later). Already included if you own Pro — no extra purchase. Recording and transcription are free today.
```

## What's New (0.29.0)

Third Pro feature: custom instructions (issue #472). Copy states only what ships — included in the existing one-time Pro purchase, on-device, and recording/transcription stay free.

```text
Custom instructions have been added to Pro. Specify tone, recipients, a signature, and more to shape meeting summaries and follow-up drafts in your own style (processed on-device with Apple Intelligence on macOS 26 or later). Already included if you own Pro — no extra purchase. Recording and transcription are free today.
```

## What's New (0.30.0)

Panel reorganization and a new Settings window (issue #478). Copy states only what ships
(same policy as 0.28.0). No features were added or removed — the change is layout, so
the copy states that recording, transcription, and summaries are unchanged.

```text
The recording panel has been reorganized. The capture target, audio sources, the transcription toggle, and the destination are still in the panel. Settings you rarely change (hotkey, launch at login, meeting auto-recording, privacy, and more) and the transcription details (language, format, and more) are now grouped in a new Settings window, opened with the gear icon in the panel header. Recording, transcription, and summaries are unchanged.
```


## What's New (0.31.0)

Reducing transcription failures — the language list now follows the locales SpeechTranscriber
supports (issue #486). Copy states only what ships (same policy as 0.28.0). The macOS 26
condition and the «no transcription when undetermined» caveat are stated because the
detection is not guaranteed to succeed (cubic review — avoid copy that reads as guaranteed).

```text
Choosing a transcription language is easier (transcription requires macOS 26 or later). The language list in Settings now shows every language supported by on-device transcription on this Mac (Japanese and English first, and languages that still need to be downloaded are marked). If your Mac's language is not supported, the setting says so, and transcription detects the language from the recording. When it cannot, no transcription happens and you are asked to pick a supported language in Settings. Recording features are unchanged.
```

## What's New (0.32.0)

Taking transcripts out of the library — subtitle formats (SRT / WebVTT) join the export
menu, plus copy actions (issue #493). Copy states only what ships (same policy as 0.28.0).
The «approximate cue end times for text/Markdown transcripts» caveat states the fact that
those formats store no end times (avoid a reading of «just works» for every recording).

```text
Taking transcripts out of the recording library got easier. The export menu now offers SubRip (.srt) and WebVTT (.vtt) subtitle files in addition to plain text (.txt) — handy when a video platform needs subtitles (transcripts saved as text/Markdown store no end times, so their subtitle end times are approximate). A new “Copy All” action copies the whole transcript as “[time] text” lines, and right-clicking a transcript line copies just that line's text. Recording and transcription are unchanged.
```

## What's New (0.33.0)

Spotlight support for the recording library — recordings and transcripts are indexed with
CoreSpotlight, and a Spotlight result opens the library with that recording (issue #502).
Copy states only what ships (same policy as 0.28.0). «What kilde registers with the index stays on this Mac; kilde never sends it anywhere»
follows the corrected PRIVACY.md «Spotlight index» (scoped to what kilde itself registers
and sends — not Spotlight's own behavior).

«The first 100,000 characters» states the textContent cap (textContentLimit in SpotlightExporter.swift). The in-app full-text search covers the whole transcript.

```text
Find recordings from Spotlight. Search the library by name, date, and duration — and by the words in the transcript (the first 100,000 characters of a transcript are indexed). Choosing a Spotlight result opens the recording library with that recording selected (for recordings in the current save location). What kilde registers with the index stays on this Mac; kilde never sends it anywhere. It can be turned off under Settings > Recording library. Recording and transcription are unchanged.
```

## What's New (0.34.0)

Exporting a transcript summary's action items to Reminders (issue #509). Copy states only
what ships (same policy as 0.28.0). "kilde never sends it anywhere" follows the corrected
PRIVACY.md ("Reminders", scoped to kilde's own traffic — if the default list is an iCloud
reminders list, syncing to other devices is macOS-side and not kilde's). "Add to Reminders"
is the localized button text.

```text
You can now add the action items from a transcript summary to Reminders. Select a recording whose minutes (.md) include a summary in the library and press "Add to Reminders": the items go to your default Reminders list, with the source recording noted in each item's notes. The first press asks for Reminders access. kilde only adds items — it never reads or changes your existing reminders. What is added is assembled on this Mac; kilde never sends it anywhere. Recording, audio, and transcription are unchanged.
```

## What's New (0.35.0)

Preventing display idle sleep while recording (issue #516). Copy states only what ships
(same policy as 0.34.0). "Closing a laptop lid still puts the Mac to sleep" is the honest
statement of the IOPMAssertion limit (only idle sleep is prevented); the missing-frames
sentence describes the documented failure that disappears (ScreenCaptureKit produces no
frames while the display is off).

```text
While recording with video, your Mac's display no longer sleeps automatically. If you step away during a meeting recording, the display stays on, so a recording is much less likely to lose frames or end early because the display went dark. Stopping the recording restores the usual sleep behavior (in rare cases where the system call fails, sleep resumes at the next recording instead). Audio-only recordings behave as before. Closing a laptop lid still puts the Mac to sleep. Recording, audio, and transcription features are unchanged.
```

## What's New (0.36.0)

Moving recordings to the Trash from the library (issue #523). Copy states only what ships
(same policy as 0.35.0). The same-named transcript/minutes sentence and the other-recording
sentence both describe the implementation exactly (the delete side resolves which recording a
sidecar belongs to). The in-progress sentence is the honest statement of the disabled controls.

```text
Recordings can now be moved to the Trash from the recording library, so old meeting recordings can be cleaned up without opening Finder. Moving a recording also moves the transcript and minutes files that share its name. Transcripts that belong to another recording stay where they are. Trashed recordings can be restored from the Trash in Finder. Recordings that are being transcribed or recorded cannot be moved.
```

## What's New (0.37.0)

Renaming recordings from the library (issue #532). Copy states only what ships
(same policy as 0.36.0). The same-named files sentence, the other-recordings sentence,
and the conflict sentence (nothing is renamed and the app tells you) all describe the
implementation exactly. The "kilde-" prefix sentence is the honest statement of the
library's listing contract (LibraryStore.scan).

```text
Recordings can now be renamed from the recording library, so the auto-generated "kilde-" names (with the date and time) can become names that say what each meeting was (the leading "kilde-" stays). Renaming applies to the recording file and the transcript and minutes files that share its name; file extensions stay the same. Files of other recordings are not touched. If a file with the same name already exists, nothing is renamed and the app tells you. Recordings that are being transcribed or recorded cannot be renamed.
```

## What's New (0.38.0)

The fourth Pro feature, transcript Q&A (issue #540, engine kilde-cli-swift#141).
Copy states only what ships (same policy as 0.29.0). The "Ask" button (added to the
detail bar of recordings with a transcript) and the transcript lines the answer is
based on (returned by the extraction path) are exact descriptions of the
implementation. "No additional purchase" follows the single-product kilde.pro
contract, and "Recording and transcription are currently free" states the free/Pro
line-up honestly.

```text
Pro now includes "Q&A". Select a recording with a transcript in the library and ask from "Ask", and the app looks for the answer in that recording's transcript (you can ask things like "What was decided in this meeting?", and for long transcripts it also shows the transcript lines the answer is based on. On-device processing with Apple Intelligence; macOS 26 or later. Unavailable when Apple Intelligence is not enabled). If you already purchased Pro, it works with no additional purchase. Recording and transcription are currently free.
```

## What's New (0.39.0)

The fifth Pro feature, library-wide search and Q&A (issue #547, engine kilde-cli-swift#145).
Copy states only what ships (same policy as 0.38.0). The "Ask the Library" button (added
to the library window's search bar — enabled only when a transcribed recording exists),
the sources of the answer (which meeting and which lines — the "meeting: line" excerpts
returned by the engine), and "recordings containing your search terms are prioritized"
(the search box is passed as selection search terms) are exact descriptions of the
implementation. "No additional purchase" follows the single-product kilde.pro contract,
and "Recording and transcription are currently free" states the free/Pro line-up honestly.

```text
Pro now includes "Ask the Library". From "Ask the Library" in the recording library, the app looks for the answer across multiple transcribed recordings and also shows the sources of the answer (which meeting and which lines it is based on). You can ask things like "What was decided in these meetings?", and if you type words in the search box, recordings containing them are prioritized. On-device processing with Apple Intelligence; macOS 26 or later. Unavailable when Apple Intelligence is not enabled. If you already purchased Pro, it works with no additional purchase. Recording and transcription are currently free.
```

## What's New (0.40.0)

The sixth Pro feature, follow-up questions in the Q&A sheets (issue #556, engine kilde-cli-swift#147).
Copy states only what ships (same policy as 0.38.0 / 0.39.0). Asking follow-ups with the previous
questions and answers as context (the engine's `history` — `QATurn`), the history staying in the
sheet and disappearing when the sheet is closed (the conversation is not persisted), and "Copy"
targeting the latest answer and its sources (the "Ask again" label was removed in favor of
continuous asking) are exact descriptions of the implementation. "No additional purchase" follows
the single-product kilde.pro contract, and "Recording and transcription are currently free" states
the free/Pro line-up honestly.

```text
Pro now includes follow-up questions in the Q&A sheets. After an answer, you can ask a follow-up like "What was that amount?" — the previous questions and answers are passed along as context. They stay in the sheet as a history and disappear when you close it. "Copy" copies the latest answer and its sources. On-device processing with Apple Intelligence; macOS 26 or later. Unavailable when Apple Intelligence is not enabled. If you already purchased Pro, it works with no additional purchase. Recording and transcription are currently free.
```

## What's New (0.41.0)

The seventh Pro feature, transcript translation (issue #564, engine kilde-cli-swift#149).
Copy states only what ships (same policy as 0.38.0-0.40.0). Translating a meeting's transcript
into a chosen language from the Translate button on a recording (the transcript action bar —
issue #564 wiring), time markers staying as-is so lines read next to the original (the engine's
instruction — kilde-cli-swift#149), and the last used language becoming the default next time
(TranscriptTranslateSupport.lastLanguage — a UserDefaults-backed memory) are exact descriptions
of the implementation. "No additional purchase" follows the single-product kilde.pro contract,
and "Recording and transcription are currently free" states the free/Pro line-up honestly.

```text
Pro now includes transcript translation. From "Translate" on a recording with a transcript, translate the meeting's transcript into the language you choose (Japanese / English / Simplified Chinese / Korean / Spanish). Time markers stay as-is, so each translated line can be matched to the original. Copy the translation in full, and the last language you used becomes the default next time. On-device processing with Apple Intelligence; macOS 26 or later. Unavailable when Apple Intelligence is not enabled. If you already purchased Pro, it works with no additional purchase. Recording and transcription are currently free.
```

## What's New (0.42.0)

A fix-and-improvement release (issues #566, #571-#575). Copy states only what ships (same policy as 0.38.0-0.41.0). "The transcription is saved even when summary generation fails" (issue #575 — engine kilde-cli-swift#151 / PR #152 with kilde#577 wiring; previously a failed summary also meant no transcript file; "cancelling the transcription writes no transcript file — the recording itself is kept" follows the engine's DESIGN.md section 4 "no output file on cancellation" contract), "speaker names appear in the result" (issue #566 — the Ask, Translate, and Ask the Library paths; speaker labels appear for recordings captured with the microphone and system audio on separate tracks, other recordings unchanged), and the four library fixes (issues #571/#572/#573/#574 — PRs #582/#583/#584/#586) are exact descriptions. "Recording and transcription are currently free" is the same free/Pro line-up statement as 0.41.0. No new Pro feature, so no Pro wording is touched.

```text
This release improves recording and the library. When summary generation fails, the transcription is now saved (previously, a failed summary also meant no transcript file. Cancelling the transcription still writes no transcript file, as before — the recording itself is kept). "Ask", "Translate", and "Ask the Library" now show speaker names in their results, so questions about who said what — and translations whose lines read against the original — come out clearer (speaker names appear for transcripts of recordings captured with the microphone and system audio on separate tracks). Also fixed around the library: the wording when used in languages other than Japanese (search field, count, empty state), spaces not being accepted in the "Ask" field, and the volume slider overlapping the "Rename" and "Move to Trash" buttons. Recording and transcription are currently free.
```

## What's New (0.43.0)

A metadata-only maintenance release (issue #594 — issue #160 change 5, App Store
product page optimization). No code change from 0.42.0; the description on the
product page now reflects the current feature set (Pro features, library
exports, Spotlight, file import). What's New follows the 0.8.2 / 0.23.0
precedent: state plainly that the app itself is unchanged.

```text
This is a maintenance release. There are no changes to the recording or transcription features. The app description on the product page has been updated.
```

## What's New (0.44.0)

A metadata-only maintenance release (issue #605 — issue #607, App Store search
keyword optimization). No code change from 0.43.0; the search keywords on the
product page were reworked based on ASO research (dropping words already
indexed by the app name or subtitle, adding terms for recording, text output,
and use cases). What's New follows the 0.43.0 / 0.8.2 precedent: state plainly
that the app itself is unchanged.

```text
This is a maintenance release. There are no changes to the recording or transcription features. The search keywords on the product page have been updated.
```

## What's New (0.45.0)

Review-and-rating flow improvements (issue #612 — a step on investigation issue #597's top finding 3, "zero MAS reviews leave no social proof"). Copy states only what ships (same policy as previous releases). "Asks right after the transcription finishes successfully" is the new hook on successful transcription completion (transcription.onCompletion → noteTranscriptionCompleted) — previously the request was only considered right after the recording ended, so it was carried over to a later recording whenever transcription was still running; recordings without transcription are judged right after the recording ends, as before. "Never shown again within 90 days" is ReviewPromptPolicy.minimumDaysBetweenRequests; "the system's frequency limits" is the StoreKit (AppStore.requestReview) display cap. "Rate kilde on the App Store" is the permanent entry in Settings → "Support this app" (SettingsPaneView.reviewSection, the macappstore:// write-review URL opened by the user's own tap). MAS build only. "Recording and transcription are currently free" is the established free/Pro line-up statement.

```text
It is now easier to leave a review. When a recording's transcription finishes successfully, kilde now asks for an App Store review when the timing is right — recordings made without transcription are judged right after the recording ends, and with summaries enabled, right after the summary is generated. Previously the request was only considered right after the recording ended, so it was carried over to a later recording whenever transcription was still running. Requests are never shown again within 90 days and follow the system's frequency limits. Settings → "Support this app" now includes "Rate kilde on the App Store", which opens the review page any time. Recording and transcription are currently free.
```

## What's New (0.46.0)

Idempotent and more reliable MAS submission workflow (issue #615). **The app
features and code are unchanged from 0.45.0** — this release only touches the
release infrastructure (workflow idempotency, a stall watchdog, judging by the
actual ASC state). What's New follows the 0.43.0 / 0.44.0 precedent: state
plainly that the app itself is unchanged.

```text
This is a maintenance release. There are no changes to the recording or transcription features.
```

## What's New (0.47.0)

Engine-side display fix (kilde-cli-swift#154 — the GUI counterpart shipped in
kilde#585). `TranscriptionRun.summaryFailureReason(of:)` now splits on
`isNewline`. The previous `split(separator: "\n")` could not split CRLF
(`\r\n`) error descriptions (e.g. Windows-originated), so the whole
multi-line description could reach the GUI note and the CLI warning line.
The GUI note ("The summary could not be generated (…)", per
Localizable.xcstrings) stays on one line. Recording, transcription, and
summary generation are unchanged — the copy states only what is implemented
and does not use the internal term CRLF in the user-facing text.

```text
The reason shown when summary generation fails is now trimmed to one line more reliably. Depending on the line-break style of the error description, the description could previously appear across multiple lines. Recording, transcription, and summary generation are unchanged.
```

## What's New (0.48.0)

Maintenance release (kilde#623). **Features and code are unchanged from
0.47.0** — the engine (kilde-cli-swift v0.27.2) only rewords two code
comments to match the actual split behavior (kilde-cli-swift#156 — behavior
and tests unchanged), and the recording, transcription, and summary
implementations are unchanged. What's New follows the 0.46.0 precedent:
state plainly that the app itself is unchanged.

```text
This is a maintenance release. There are no changes to the recording or transcription features.
```

## What's New (0.49.0)

Reliability improvement (kilde#629 — adopting the engine's TranscriptStash,
kilde-cli-swift#153, in the GUI summary path). Summary generation (the
on-device LLM map-reduce) is the longest stretch between "transcription
finished" and "sidecar written"; if the app quit inside that stretch, the
finished transcript was nowhere to be found. The GUI summary path
(TranscriptionCoordinator) does not go through the engine's TranscriptionRun,
so it had the same window — this release adopts the engine's TranscriptStash
to close it. The finished transcript is written to a hidden stash file
before the summary starts, and a stash left behind by a crash is recovered
the next time the summary runs for the same recording. The "cancel writes
no final file" contract is unchanged (a cancellation leaves neither stash
nor final). Recording, transcription, and summary generation themselves are
unchanged. Write only what the implementation does (house style). Keep
"stash" and "sidecar" out of the customer-facing text.

```text
If the app quits while a summary is being generated, the completed transcript is no longer lost. It is recovered automatically the next time you run the summary for the same recording. Recording, transcription, and summary generation themselves are unchanged.
```

## What's New (0.50.0)

Maintenance release (kilde#633 — reliability work on the MAS submission
pipeline, related to issue #470). What changes in this version is the
**submission infrastructure only** (a preflight step before archiving in
the release workflow); the MAS app itself (recording, transcription,
summary, settings) has no behavior change and no new features. Because
there is no user-visible change, the store copy stays at "maintenance for
stability". Do not advertise anything the implementation does not do —
listing fixes would be false since the app itself did not change (house
style).

```text
A maintenance release for stability and reliability. Recording, transcription, and other app features are unchanged.
```

## What's New (0.51.0)

Maintenance release (kilde#635 — revenue measurement ledger work). What changes
in this version is the **measurement ledger in the repository only**
(the monthly IAP sales ledger in docs/metrics.md); the app itself (recording,
transcription, summary, settings, Pro) is identical to 0.50.0. Because there
is no user-visible change, the store copy stays at "product page refresh
only" (0.8.2 precedent). Do not advertise anything the implementation does
not do — listing fixes would be false since the app itself did not change
(house style).

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.52.0)

Maintenance release (kilde#639 — new monthly close checklist). What changes
in this version is the **measurement ledger work in the repository only**
(the monthly close checklist and the #161 decision-entry template in
docs/metrics.md); the app itself (recording, transcription, summary,
settings, Pro) is identical to 0.51.0. Because there is no user-visible
change, the store copy stays at "product page refresh only" (0.51.0
precedent). Do not advertise anything the implementation does not do —
listing fixes would be false since the app itself did not change (house
style).

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.53.0)

Maintenance release (kilde#642 — 2026-11 monthly rows in the metric
ledgers). What changes in this version is the **measurement ledger work in
the repository only** (the 2026-11 rows and entry templates in
docs/metrics.md and docs/appstore/metadata/metrics.md, plus the concretized
#161 / #174 decision columns); the app itself is identical to 0.52.0. As in
0.51.0 / 0.52.0, there is no user-visible change, so the store copy stays at
"product page refresh only". Do not advertise anything the implementation
does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.54.0)

Maintenance release (kilde#646 — metric definition audit across the ledgers and the 0.53.0 approval record).
What changes in this version is **measurement ledger work in the repository only** —
in docs/metrics.md (kilde#646): the new metric definition table, the format / kind
constraints, and the 2026-11 finalization procedure; in
docs/appstore/metadata/metrics.md (kilde#646): the 0.53.0 approval record. The app
itself is identical to 0.53.0. As in 0.51.0–0.53.0, there is no user-visible change,
so the store copy stays at "product page refresh only" (as in 0.53.0). Do not
advertise anything the implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.55.0)

Maintenance release (kilde#649 — the 0.54.0 approval record and a pre-run check of the 2026-11 monthly review).
What changes in this version is **measurement ledger and procedure work in the repository only** —
the 0.54.0 approval record in docs/appstore/metadata/metrics.md, and the monthly review dry run
plus the weekly sheet generation steps in docs/metrics.md (both kilde#649). The app itself is
identical to 0.54.0. As in 0.51.0–0.54.0, there is no user-visible change, so the store copy
stays at "product page refresh only" (as in 0.54.0). Do not advertise anything the
implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.56.0)

Maintenance release (kilde#653 — the 0.55.0 approval record and the final preparation for running the 2026-11 monthly review).
What changes in this version is **measurement ledger and procedure work in the repository only** —
the 0.55.0 approval record in docs/appstore/metadata/metrics.md, and the final preparation for
the monthly review in docs/metrics.md (the source and availability table for the closing values,
and the weekly sheet regeneration; both kilde#653). The app itself is identical to 0.55.0.
As in 0.51.0–0.55.0, there is no user-visible change, so the store copy stays at "product page
refresh only" (as in 0.55.0). Do not advertise anything the implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.57.0)

Maintenance release (kilde#656 — the 0.56.0 approval record and stage 1 of running the 2026-11 monthly review).
What changes in this version is **measurement ledger work in the repository only** —
the 0.56.0 approval record in docs/appstore/metadata/metrics.md, and stage 1 of the monthly
review in docs/metrics.md (the final values that are already available, recorded with their
sources, while undetermined items such as the GA4 final values stay marked as undetermined;
kilde#656). The app itself is identical to 0.56.0. As in 0.51.0–0.56.0, there is no
user-visible change, so the store copy stays at "product page refresh only" (as in 0.56.0).
Do not advertise anything the implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.58.0)

Maintenance release (kilde#659 — the 0.57.0 approval record and stage 2 of running the 2026-11 monthly review: recording the final values of the items that were undetermined, and refreshing the #161 / #174 progress material).
What changes in this version is **measurement ledger work in the repository only** —
the 0.57.0 approval record in docs/appstore/metadata/metrics.md, and stage 2 of the monthly
review in docs/metrics.md (the Sales Report data for 11-30 and the GA4 final values that were
undetermined in stage 1 are now recorded with their sources as final values, while the items
whose source is owner work stay unrecorded; kilde#659). The app itself is identical to 0.57.0. As in 0.51.0–0.57.0, there is no
user-visible change, so the store copy stays at "product page refresh only" (as in 0.57.0).
Do not advertise anything the implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.59.0)

Maintenance release (kilde#663 — the 0.58.0 approval record, post-release measurement start record, and #161 / #174 progress material update).
What changes in this version is **measurement ledger work in the repository only** —
the 0.58.0 approval record (issue #662) in docs/appstore/metadata/metrics.md, and the post-0.58.0
measurement start record and #161 / #174 progress material update in docs/metrics.md (while items
whose source is owner work remain unrecorded and undetermined; kilde#663). The app itself is identical to 0.58.0. As in 0.51.0–0.58.0, there is no
user-visible change, so the store copy stays at "product page refresh only" (as in 0.58.0).
Do not advertise anything the implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.60.0)

Maintenance release (kilde#666 — the 0.59.0 approval record, post-release measurement start record, and #161 / #174 progress material update).
What changes in this version is **measurement ledger work in the repository only** —
the 0.59.0 approval record (issue #666 — no MAS watch issue was filed for this round) in docs/appstore/metadata/metrics.md, and the post-0.59.0
measurement start record and #161 / #174 progress material update (issue #666) in docs/metrics.md (while items
whose source is owner work remain unrecorded and undetermined; kilde#666). The app itself is identical to 0.59.0. As in 0.51.0–0.59.0, there is no
user-visible change, so the store copy stays at "product page refresh only" (as in 0.59.0).
Do not advertise anything the implementation does not do.

```text
This update refreshes the product page. Recording, transcription, and other app features are unchanged.
```

## What's New (0.61.0)

A stronger path from a finished recording to transcription (issue #671). The panel shown
right after a recording ends (below "Saved") now carries a **button to start transcription**,
so there is no need to find the icon-only action at the end of the "Recent Recordings" row
(its meaning is in the tooltip only). Recording and saving behave as before, and so does the
automatic transcription that runs when "Transcribe after recording" is on (the engine pin
stays at v0.28.0).
Write only what the implementation does (the standing copy policy). Do not mention starting
with a summary — that only concerns users who turned "Summarize transcript after recording"
on — and do not claim transcription accuracy.

```text
Adds a button to start transcription to the panel shown after a recording ends. On macOS 26 or later with speech data for a supported language, you can start transcription right from the panel.
```

## What's New (0.62.0)

A Pro value preview on the transcription completion view (issue #674 / epic #174). When a
transcription finishes, the panel shows — only while Pro is not purchased — a **single
muted line** ("Pro can also create summaries and answer questions" + "See an example") right
below the completion row. "See an example" expands a static **sample of the output** (labelled
as not being this recording's content), and "About Pro" opens the existing purchase sheet.
Recording and transcription stay free; prices and the purchase flow are unchanged (the engine
pin stays at v0.28.0). Summaries and Q&A require macOS 26 or later and Apple Intelligence,
and the preview appears only while Pro is not purchased and summaries are supported.
Write only what the implementation does (the standing copy policy). Do not claim the accuracy
or the content of summaries / answers. Do not mention that the preview only appears in the
App Store build while Pro is not purchased (the direct-distribution build never shows it).

```text
After a transcription finishes, the panel now shows a small notice with an example of what Pro can add (summaries and Q&A). It appears only when Pro is not purchased and summaries are supported (summaries and Q&A require macOS 26 or later and Apple Intelligence). Recording and transcription are currently free.
```

## What's New (0.63.0)

A metadata-only maintenance release (issue #677 — ASO review). No code change
from 0.62.0; the description, search keywords and subtitle on the product page
were reworked (the app itself is identical to 0.62.0, and the engine pin stays
at v0.28.0). What's New follows the 0.43.0 / 0.44.0 precedent: state plainly
that the app itself is unchanged. Do not promise better search visibility.

```text
This is a maintenance release. There are no changes to the recording or transcription features. The description, search keywords and subtitle on the product page have been updated.
```

## What's New (0.64.0)

Localization fix for transcripts and summaries (issue #681). With a transcription language
other than Japanese (such as English) selected, the headings of the minutes (.md sidecar)
and the automatic summary were written in Japanese (the engine pin moves from v0.28.0 to
v0.29.0; behavior with Japanese selected is unchanged). Copy states only what ships (the
standing copy policy). With a non-Japanese language the output is **English** — do not write
that the output is "in the selected language" (Korean, Spanish and Chinese also get English).
Do not touch the accuracy or the content of summaries.

```text
Fixed an issue where the headings of the minutes (.md) and the automatic summary were written in Japanese when a language other than Japanese (such as English) was selected as the transcription language. When a language other than Japanese is selected, the headings and the summary are now written in English. Automatic summaries require macOS 26 or later with Apple Intelligence and are processed on the device. They are created only when “Summarize transcript after recording” is turned on; otherwise the transcript is saved without a summary. The same applies when the language is detected automatically from the recording and resolves to a language other than Japanese.
```

## What's New (0.65.0)

Transcript and summary output languages extended to the five supported locales (issue #688, the
remaining part of #681). Up to 0.64.0, selecting Korean, Spanish or Chinese (Simplified) still
produced English headings in the minutes (.md) and an English automatic summary (engine pin moves
from v0.29.0 to v0.30.0). Japanese and English behavior is unchanged. Copy states only what ships
(the standing copy policy). Do not touch the accuracy or the content of summaries. Traditional
Chinese is not covered (still English): write "Simplified Chinese", not just "Chinese".

```text
Fixed an issue where the headings of the minutes and the automatic summary were written in English when Korean, Spanish, or Chinese (Simplified) was selected as the transcription language. With these languages, the headings of the minutes are now written in the selected language even when “Summarize transcript after recording” is off, and the automatic summary is written in the selected language when that setting is on. The behavior with Japanese and English is unchanged. Recording requires macOS 14 or later, and transcription requires macOS 26 or later with the speech data for the selected language. Automatic summaries require macOS 26 or later with Apple Intelligence and are processed on the device. They are created only when “Summarize transcript after recording” is turned on. Where summaries are not available, the transcript is saved without one. The same applies when the language detected automatically from the recording is one of these languages.
```

## What's New (0.66.0)

Metadata-only maintenance release (issue #693). No code change since 0.65.0. The Japanese App
Store name and subtitle were changed so that the app's purpose is clear at a glance (the other
locales already had descriptive names and are unchanged). State only what ships; do not present
it as a feature addition.

```text
The Japanese App Store name and subtitle now make the app's purpose clearer at a glance. There are no changes to the app's features.
```

## What's New (0.67.0)

When transcription fails because the device language is not supported, the failure message now
lets you choose a supported language and retry (issue #697). Previously "Retry" re-ran the same
job with the same language, so it failed again for the same reason until the setting was changed.
The chosen language is used for that retry only and is not saved to the setting. State only what
ships; the effect on the failure count is not measured yet, so do not claim it.

```text
When transcription fails because the device language is not supported and the language could not be detected from the recording, you can now choose a supported language from the failure message and try again. Transcription requires macOS 26 or later with the speech data for the selected language. The chosen language is used for that retry only; the language setting is unchanged.
```

## What's New (0.68.0)

Strengthens the Pro value preview shown right after a transcription completes (0.62.0) (issue #701 / epic
#174). In 0.62.0 only people who pressed "See an example" saw it, so the example is now shown expanded
from the start, laid out as a worked example (part of the transcript → summary → Q&A). The sample is fixed
text and never reads your transcripts. The free scope, price and purchase flow are unchanged. The effect
(more purchase starts) is not measured yet, so do not claim it.

```text
Right after a transcription finishes, examples of the Pro summary and Q&A are now shown expanded. You can see, from part of a transcript, how the summary (key points, decisions, actions) and Q&A turn out. The examples are samples; nothing from your recording is used. You can close them at any time.
The examples appear only when Pro is not purchased and the Mac can transcribe (macOS 26 or later with the speech data for the language) and summarize (Apple Intelligence).
```

## What's New (0.69.0)

Makes copying and exporting a transcript one click away from the transcription-complete message (issue #706).
Copy and export lived only in the recording library's detail view, and nothing on the completion message
pointed there. The completion message now has "Copy or export", which opens the recording library with that
recording selected. No new export format. The free scope, price and purchase flow are unchanged. The effect
(more copies and exports) is not measured yet, so do not claim it.

```text
When a transcription finishes and the recording is directly in the current save folder, the completion message now has "Copy or export". It opens the recording library with that recording selected, so you can copy the full text or save it as text (.txt) or subtitles (.srt / .vtt) right away.
Transcription requires macOS 26 or later and the speech data for the language.
```

## What's New (0.70.0)

Fixes the recording library not selecting the recording when it is opened on a specific recording (a Spotlight
result, or "Copy or export" on the transcription-complete message) while the save folder is reached through a
symbolic link (issue #708). The default save folder was not affected. No new features. The free scope, price and
purchase flow are unchanged.

```text
Fixed an issue where opening the recording library from a Spotlight result or from "Copy or export" on the transcription-complete message did not select the recording when the save folder is reached through a symbolic link.
```

## What's New (0.71.0)

Records the kind of cause when a recording does not complete (permission, device, disk space, writing, and other
predefined categories) in the anonymous usage statistics, to improve recording reliability (issue #715). A
recording you stop yourself while it is still preparing is not counted as a failure. The recording's content,
file name, save location and error text are not sent, and usage statistics can be turned off in Settings. No new
features. The free scope, price and purchase flow are unchanged.

```text
When a recording fails, Kilde now records the kind of cause (such as permissions, the device, or free disk space) in its anonymous usage statistics, to help improve recording reliability in future updates. The recording's content, file name and save location are not sent. You can turn usage statistics off in Settings at any time.
```

## What's New (0.72.0)

When a recording fails, the panel and the notification now explain what to do next based on the kind of failure, and the
panel adds buttons for it (issue #720): a button that opens the relevant System Settings pane for a missing permission, a button to choose
the window, display or input device again, a button to change the save location for save-location problems, and,
when a retry can help, a button to record again right away (the notification carries the text only). The guidance is localized in all 5 locales (previously the technical text was
shown in Japanese regardless of language). Recordings you stop yourself while preparing look the same as before.
Analytics, the free scope, price and purchase flow are unchanged.

```text
When a recording fails, Kilde now tells you what to do next based on the cause. If a permission is missing, you can open the right pane in System Settings; if the window, display or input device can't be found, you can choose it again; if there's a problem with the save location, you can change it — right from the panel. When trying again can help, you can record again right away.
```

## What's New (0.73.0)

The screenshots on the App Store product page now match the current app screens (including the "Copy or export" link
after a transcription completes and the "Transcribe" button after a recording) (issue #728).
**No app functionality changed.** Price, free scope, settings and analytics are unchanged.

```text
The screenshots on the App Store product page have been updated to match the current app. There are no changes to the app itself.
```
