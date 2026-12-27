# Repaso — Practice mode (big screen + voice) — Design

Date: 2026-12-23
Builds on A–I. Status: **design for review; MVP test first, full build after.**

## 1. Intent

**The situation.** A practice session: the phone is on a table or in a pocket, the video is on a TV, and both your hands are busy dancing. Today, every pause, rewind or slow-down means walking to the phone and tapping.

**The goal.** Control playback with a few short spoken words, while the video plays big on a TV. Every command should feel instant, and loud bachata (often with Spanish lyrics) must not trigger commands by itself.

**What the owner said:**
- Wants AirPlay to a screen.
- Wants short voice commands: pause, back and forward "a few steps".
- Won't use AirPods, so the phone's own microphone does the listening.
- Wants the design done thoroughly first, then an MVP test.
- Videos may come from Instagram.

**Assumptions** *(Claude's call, to confirm)*:
- The TV is reached by AirPlay, either Screen Mirroring to an Apple TV / AirPlay TV or plain video AirPlay. The design handles both.
- Commands are in English, even when the music isn't.
- One person controls it; it's not a group class tool.

**Success means:**
1. Each command works on the first try at least 9 times out of 10.
2. A song with lyrics playing at practice volume causes at most 1 false command per 10 minutes.
3. A spoken command takes effect within 0.7s of the word ending.
4. The TV shows only the video and a short confirmation of each command; no phone chrome.

## 2. Phases

| Phase | What | Why this order |
|---|---|---|
| **0. Safety fixes** | Versioned SwiftData schema + migration plan; launch clean-up can't delete a file being imported | Practice mode adds model fields; without a migration plan the next schema change can lose the library |
| **1. MVP test** | Voice commands + TV output in the Player, with a test overlay and log | Proves (or disproves) voice in a real room before building the rest |
| **2. Practice mode** | Polished version: settings, mirror flip, TV view polish | Built after the MVP shows what works |
| **3. Sessions** | Practice playlists, reps per clip, spoken count-in | Valuable, but independent of voice |

Phase 0 and phase 1 are specified in detail here; phases 2–3 are outlined, and get their own spec after the MVP.

## 3. Phase 0 — Safety fixes

### 3.1 Versioned schema
- Wrap today's models in `RepasoSchemaV1: VersionedSchema` (current models, unchanged), and add `RepasoMigrationPlan: SchemaMigrationPlan` with no stages yet.
- `makeContainer` passes the migration plan. Every later field change adds `V2` and a lightweight stage.
- If opening the store still fails at launch, show a recovery screen instead of `fatalError`: "Repaso couldn't open your library", with **Try again** and **Export videos to Files**. Never delete the store automatically.
- Tests:
  - Create a V1 on-disk store in a temp folder and reopen it through the migration plan.
  - A corrupt store file reaches the recovery path, not a crash.

### 3.2 Clean-up vs import race
- `VideoStore.sweepOrphans(keeping:olderThan:)` only deletes unreferenced files whose modification date is more than 10 minutes old. Files from an import in flight are seconds old.
- Test: a fresh unreferenced file survives the sweep; an old one is removed.

## 4. Phase 1 — MVP test (detailed)

### 4.1 What the owner does
1. Mirror the phone to the TV from Control Center → Screen Mirroring. (Or start plain AirPlay from the Player's AirPlay button.)
2. Open a clip in the Player and tap the new **mic button** in the top bar. It turns green with a pulsing ring: *listening*.
3. The TV now shows only the video. The phone shows the normal Player plus a **voice strip**: the live transcript, the last command recognised, and a counter.
4. Say a command. The action happens, and a large glass chip flashes on both the TV and the phone (e.g. `◀︎ 2s`, `0.5×`, `Paused`) for 0.8s.
5. Tap the mic again, or close the Player, to stop listening.

### 4.2 Command vocabulary
Short, distinct English words. Each command has synonyms, because people say different things mid-dance.

| Command | Say | Does |
|---|---|---|
| Pause | "stop", "pause", "wait" | Pause |
| Play | "play", "go", "continue" | Play |
| Back | "back", "rewind" | Back **2s** (clamped to the clip start). Saying it again within 1.5s adds another 2s |
| Forward | "forward", "skip" | Forward 2s |
| Again | "again", "repeat", "restart", "from the top" | Jump to the clip start and play |
| Slower | "slower", "slow" | One speed step down (1 → 0.75 → 0.5) |
| Faster | "faster" | One speed step up |
| Normal | "normal", "full speed" | 1× |
| Next / Previous | "next", "previous" | Next or previous clip in the queue |

- **"A few steps".** In bachata, one 8-count is about 4s at typical tempo, so 2s is roughly half a count of 8. The step size is a setting in phase 2 (1s / 2s / 4s). The MVP logs how often "back" is said twice in a row to tune the default.
- **Optional wake word "Repaso"** ("Repaso back"), off by default. It's switchable in the MVP so both modes can be measured.
- **Not in the MVP:** numbers ("back five"), loop A–B by voice, and non-English commands.

### 4.3 How listening works
- **Recognition:** on the phone only, nothing sent to a server. `SFSpeechRecognizer(locale: en-US)` with `requiresOnDeviceRecognition = true`, `shouldReportPartialResults = true`, and `contextualStrings` set to the vocabulary.
  - Behind a `CommandListener` protocol, so the MVP can also try iOS 26's `SpeechAnalyzer` with volatile results, and compare the latency of the two.
- **Acting fast:** commands fire on *partial* results. The parser looks only at words new since the last partial, so a word isn't fired twice as partials grow.
  - A per-command debounce stops repeated fires: 0.6s, except "back"/"forward", which stack.
- **Long sessions:** a recognition task is restarted about every 50s and after silence (Apple's limit is about 1 minute per request). The restart overlaps by a few hundred ms so no word is lost.
- **Audio session while listening:** `.playAndRecord` with options `[.defaultToSpeaker, .allowAirPlay, .allowBluetoothA2DP]`, mode `.default`. Playback keeps its pitch correction.
- **Echo cancellation:** Voice Processing (`inputNode.setVoiceProcessingEnabled(true)`) removes the app's own sound from the mic when audio plays from the phone. Whether it helps when audio plays from the TV is an MVP question, so it's a test toggle.
- **Permissions:** microphone and speech recognition, asked the first time the mic button is tapped, with one plain sentence each.
  - New Info.plist keys: `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`.
  - If either is denied, the mic button shows a slash, and tapping it explains how to allow it in Settings.
- **Privacy:** no audio is stored. The MVP log stores only transcripts' last words and timings, on the device, and is deleted with the test toggle.

### 4.4 TV output
- **Screen Mirroring (primary):** the app adds an external-display scene (`UISceneSession.Role.windowExternalDisplayNonInteractive`). It hosts a SwiftUI `TVPlayerView` with a second `AVPlayerLayer` on the **same `AVPlayer`**, full screen, black, aspect-fit. Over it goes the confirmation chip, plus a small clip name and speed in a corner that fades after 3s.
  - The phone keeps its full Player.
  - Video is rendered on the phone, so 0.5×, loop, pause-before-repeat and frame steps are exact on the TV.
  - `player.usesExternalPlaybackWhileExternalScreenIsActive = false`, so mirroring uses our scene rather than handing off to AirPlay video.
- **Plain video AirPlay (fallback):** today's AirPlay button. The Apple TV decodes the video itself. Play, pause, seek and speed work; frame steps and the chip don't show on the TV. The phone shows "Playing on <TV name>" in place of the video. The MVP checks how well speed and seek behave this way.
- **No TV:** everything works on the phone alone.
- Not in the MVP: zoom/pan mirrored to the TV (it shows unzoomed), and mirror flip (phase 2, but tiny; it could be pulled into the MVP if wanted).

### 4.5 MVP test overlay and log
- A **Voice test** switch in a debug section (DEBUG and TestFlight builds only) shows the voice strip with:
  - Live transcript.
  - Last matched command, and its latency from the partial result to the action.
  - Counters: commands, undos, restarts.
  - Toggles: wake word, echo cancellation, recognizer (SFSpeech / SpeechAnalyzer).
- **Undo-as-signal:** a tap on the strip right after an action marks it as a false trigger, and undoes it.
- **Log:** a local JSON lines file per session with `{t, partialText, command, latencyMs, falseTrigger, settings}`. **Share log** exports it, so the results can be read back here and turned into numbers.

### 4.6 Code layout
- **`RepasoCore` (pure, unit-tested):**
  - `VoiceCommand` (enum).
  - `VoiceVocabulary` (words → command, synonyms, wake word).
  - `CommandParser`: takes a stream of partial transcripts, emits commands. Handles: new-words-only, debounce, stacking "back", wake word gating, case/punctuation, and words embedded in phrases ("ok go", "stop stop").
  - `StepJump.target(current:range:seconds:)` (clamped seek target).
- **App:**
  - `CommandListener` protocol with an `SFSpeechCommandListener` and a `SpeechAnalyzerCommandListener` (MVP comparison).
  - `VoiceController` (`@Observable`): owns permissions, listener lifecycle and the audio-session switch, and maps commands onto `PlayerModel` (`togglePlay`/`play`/`pause`/a new `seek(by:)`, `speed`, `restart()`, queue next/previous).
  - `TVSceneDelegate` + `TVPlayerView`.
  - `VoiceStrip`, `CommandChip`.
  - `VoiceTestLog`.
- `PlayerModel` gains `seek(by:)` and `restart()`; no other change.

### 4.7 Tests
- **Unit:**
  - The parser: each synonym; repeated partials don't refire; "back back" stacks to 4s; debounce; the wake word on and off; mixed-case and punctuation.
  - Lyric-like noise doesn't match. A fixture of common Spanish bachata words ("baby", "corazón", "te quiero", "no", "amor", "solo"…) yields no commands. "No" is not a command for this reason.
  - The `StepJump` clamp.
- **UI:** a fake listener (launch argument `-fakeVoice`) injects transcripts. Check that "stop" pauses and shows the chip, "back" moves the playhead back, and "slower" moves the speed pill.
- **The real test (owner, ~20 minutes):**
  1. **Quiet room:** say each command 5 times → hit rate and latency.
  2. **Music at practice volume from the TV, no speaking, 5 minutes** → false triggers.
  3. **Same music, dancing, using commands naturally, 10 minutes** → hit rate, false triggers, and the feel.
  4. Repeat 2–3 with the wake word on, and with echo cancellation off/on.
  5. **Plain AirPlay instead of mirroring, 2 minutes** → do speed and seek work?

  Share the log → Claude summarises the numbers against §1's success bars and proposes the phase 2 choices.

### 4.8 Risks and fallbacks

| Risk | Sign in the MVP | Fallback |
|---|---|---|
| Music from the TV drowns the voice or triggers commands | Hit rate < 90% or > 1 false/10 min | Wake word on by default; stand-in remote such as a **big-button phone screen**, or an Apple Watch remote (phase 2 option) |
| Recognition too slow on partials | Latency > 0.7s | Switch recognizer; shorter, more distinct words |
| `.playAndRecord` changes the AirPlay route or audio quality | Sound drops or switches to the phone during the test | Only switch the session while listening; plain AirPlay without the mic |
| A mirrored display is letterboxed or shows the phone UI | TV shows the phone screen | Check the scene role and Info.plist scene config; fall back to plain AirPlay |
| Battery drain from listening | > 15% per 30 min | Auto-stop listening after 5 min with no commands, with a chip saying so |

## 5. Phase 2 — Practice mode (outline)
- **Practice mode switch** in the Player: turns on listening and TV view together, and keeps the screen awake.
- **Settings:** back/forward step (1s, 2s, 4s), wake word on/off, chime on a recognised command (off by default).
- **Mirror flip** (Player and TV), remembered per clip.
- A **remote layout** on the phone while mirroring: huge pause, back and forward buttons, usable at arm's length. This is the fallback if voice is shaky.
- A bigger, tidier TV chip and info corner.

## 6. Phase 3 — Practice sessions (outline)
- A **session** is an ordered list of clips (pick from folders or Favorites).
- It plays each clip N times (default 3) with an optional pause between reps, then advances.
- An optional spoken **count-in** ("5, 6, 7, 8") before each loop, timed to a tempo set per clip.
- Voice adds "next clip", "one more" (an extra rep) and "end session".
- A summary at the end: clips practised, reps, and clips marked learned.

## 7. Videos from Instagram
- Instagram's share button sends a link, not the video file. Downloading from that link is against Instagram's terms, so Repaso won't do it.
- Supported route: save the reel to Photos (Instagram's own Save to device where the creator allows it, or a screen recording), then import from Photos or the share sheet as today.
- Phase 2 widens the share extension to accept any movie file from any app (Files, WhatsApp, etc.).

## 8. Out of scope
- Non-English commands.
- Custom vocabulary editing.
- Cloud speech.
- Controlling from a second phone.
- Casting to Chromecast or Android TV.

## 9. As built (MVP, after on-device testing, 2026-12-23)

The owner tested on an iPhone 16 Pro; the design changed as follows.

- **Schema versioning was tried and rolled back (§3.1).** Wrapping the models in a `VersionedSchema` made Arrange lose clip order in the running app, for a reason not yet found. The store stays unversioned; SwiftData migrates simple additions on its own. The recovery screen (no `fatalError`, never deletes the store) and the safe orphan sweep (§3.2) shipped.
- **Vocabulary (replaces §4.2):**

  | Say | Does |
  |---|---|
  | stop · pause · wait · hold | Pause (always acts, even if the app thinks it's paused) |
  | play · go · continue · resume | Play |
  | next · forward · frame / back · previous | One frame forward / back; each repeat is one more frame |
  | frame by frame · step by step | Keep stepping a frame every 0.1s until another command |
  | reverse · backwards | Play backwards at the current speed; in frame-by-frame mode, step backwards |
  | go back 5 seconds · forward 10 · rewind · skip | Jump that many seconds (rewind/skip alone: 5s) |
  | 0.75x · 0.5x · 1x · half speed · normal · slower · faster | Set or step the speed |
  | again · restart · from the top · start over | Back to the start, playing |
  | mic off / mic on (or "Repaso off/on") | Ignore everything except "mic on" (talking to a partner) |
  | oops · undo · cancel | Undo the last command |

  Voice never changes the clip; practice stays on one video.
- **Recognizer behaviour found in device logs**, each with a test replaying the log:
  1. The first guess for a word is corrected a moment later ("paws" → "pause"), so every partial is re-read in full.
  2. After a pause the iPhone starts a fresh sentence inside the same task, so a changed first word resets the parser.
  3. The phone re-sends the same text many times a second, so quiet gaps can't mark sentences.
  4. "point five X" is corrected to "point five 1x", so "1x" after a speed is its unit.
  5. A fresh recognition task starts after every command.
- **Words that may grow wait about 0.6s** ("back" → "back 5 seconds", "next" → "next frame", "frame" → "frame by frame"). "stop" and "play" never wait.
- **Auto mic-off** after 20 minutes without a command.
- **Not built:** the SpeechAnalyzer comparison (§4.3).
- **Test strip and log (2026-12-27):** only with the launch argument `-voiceTest` (§4.5). Without it, nothing heard is written down and logs from earlier versions are deleted at launch; listening shows a one-line hint until the first command.
