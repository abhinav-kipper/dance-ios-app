# Repaso — Camera practice (record along, compare, hologram) — Design

Date: 2026-12-24
Builds on: A–I, and practice mode (voice + TV, `2026-12-23-repaso-practice-mode-design.md`).

## 1. Intent

**What the owner wants:**
- Record yourselves (leader and follower) dancing a clip, inside Repaso.
- See the recording next to the teacher's clip, side by side and overlaid.
- See a "hologram" of the teacher's leader and follower on the camera view, so you can stand in the right place before you start.

**Decisions with the owner:**
- The phone is AirPlayed to the TV with Screen Mirroring while recording. The TV is landscape, so it holds the side-by-side view.
- The side-by-side view is live *while recording* (teacher | you, plus the hologram), so you can position yourselves on the TV before and during the take.
- The countdown is longer than "5, 6, 7, 8", with time to get in place.

**Assumptions** *(Claude's call)*:
- One couple, one clip per take.
- Takes stay on the phone; sharing uses the existing share sheet.
- Feedback means *seeing* differences, not scores or grades.
- The phone stands landscape on a tripod or shelf 2–3 m away, back camera facing you. Its screen works as a remote; you watch the TV.

**Success means:**
1. From a clip: tap **Practice with camera**, get in place watching the TV, and record a take that is automatically in sync with the teacher's clip. No manual alignment.
2. Compare a take side by side or overlaid. Both videos play, slow down, step frames and loop together, by touch and by voice.
3. Phase 2: the hologram shows where each dancer stands on the camera, so you can stand in their place.
4. Nothing in the existing library changes or is lost when takes are added.

## 2. Phases

| Phase | What | Notes |
|---|---|---|
| **1. Record along + compare** | Camera screen, TV split view, countdown, synced recording, takes list, compare (side by side, overlay, mirror) | No AI. The core of the feature. |
| **2. Hologram** | Teacher silhouettes from the clip's first frame drawn on the live camera; live body detection; "in place" check; optional auto-start | Uses Apple's on-device Vision framework. Needs a real test with the owner's videos. |
| **3. Pose feedback** | Stick figures over both videos, scaled to match; automatic timing alignment; a bar marking where poses differ most | Experimental; its own spec after phase 2. |

Phase 1 is specified in full here, phase 2 in outline (enough to keep phase 1 compatible), and phase 3 only as a direction.

## 3. Phase 1 — Record along + compare

### 3.1 Flow

1. In the Player (or a clip's menu), the owner taps **Practice with camera** (new `camera.fill` button in the panel).
2. **Camera screen, getting ready:**
   - *Phone (a remote):*
     - Big **Record** button.
     - Countdown length: 5 / 10 / 15 / 20 s, default **10 s**, remembered.
     - Speed: 0.5× / 0.75× / 1×, shared with the Player.
     - Front/back camera switch, default back.
     - **Takes (N)** button.
     - **Close**.
   - *TV, live, landscape:*
     - **Left:** the teacher's clip, paused on its first frame, full height.
     - **Right:** the live camera, mirrored by default like a mirror.
     - **Mirroring (owner, 2026-12-24):** one **Mirror** switch flips both sides together, on by default and remembered. The teacher and you are always both mirrored or both not, so standing where the teacher appears puts you in the teacher's place. (With only you mirrored, the owner couldn't line up with the teacher.) Each take saves the setting, and Compare opens it the same way; Compare's own toggles still change each side.
     - A small status line: "Get in place · say “record” or tap Record".
3. **Record** (or voice: "record"):
   - The countdown runs: big numbers on the TV, a soft tick each second.
   - The last four seconds are spoken "5, 6, 7, 8" in the clip's rhythm (one per second in phase 1).
   - At zero, **the teacher's clip starts playing and the recording starts on the same frame.**
4. **During the take:**
   - The TV keeps the side-by-side view, with a red ● REC and the elapsed time on the right.
   - The teacher's clip plays once at the chosen speed. Recording stops automatically 1 s after it ends, or on "stop" / tap.
5. **After the take:**
   - The take is saved under the clip, and **Compare** opens straight away on it.
   - From Compare: **Again** records a new take, keeping all takes. **Delete** asks first.

### 3.1a Recording slowly (owner, 2026-12-24)

- **Record-along speeds:** the teacher plays at 0.5×, 0.75× or 1× while you dance, so you can sync with the teacher slowly. It's picked on the phone remote or by voice ("0.5x", "slower").
  - The speed is shared with the Player, and stored on each take as `recordedSpeed`.
  - The live camera is never slowed: you are recorded in real time.
- **Count-in:** the countdown stays in seconds. If phase 3 adds a tempo per clip, the spoken "5, 6, 7, 8" can follow that tempo times the recording speed.
- **Compare a slow take** in one of two ways, switched on the phone:
  - **Your pace** (default): your take plays as recorded, and the teacher plays at the same slowed speed, so moves line up as you danced them.
  - **Teacher's pace:** both play at the teacher's real speed; your take is sped up by 1 ÷ `recordedSpeed`, which shows how the move would look at full speed. Sped-up takes play without sound.
- `TakeTimeline` already maps both cases: `teacherRate(forPlaybackRate:)` for your pace, and playback rate ÷ `recordedSpeed` for the take in teacher's pace.

### 3.2 Compare

- **TV (landscape)**, with three layouts switched from the phone:
  - **Side by side:** teacher | you, both full height.
  - **Overlay:** you full size, with the teacher on top at 40% opacity, centred and scaled to the same height. The opacity slider runs 0–100%.
  - **You only:** your take full screen.
- **Mirror** toggles for each side, remembered per take. Recordings are stored unmirrored; Compare first shows a take the way the camera screen showed it (both sides mirrored, or neither), so it looks like what you saw.
- **Synced playback:** play/pause, speed, loop, frame step, ±seconds and scrubbing move both videos together, through one timeline (§3.4).
- **Phone screen:** the same controls as the Player panel, plus the layout switch, an opacity slider, a takes strip (date and time, length, delete) and **Again**.
- **Voice:** every practice-mode command works in Compare and drives both videos: stop, play, back/next frame, frame by frame, reverse, seconds, speeds, again. New words: **"record"** (start a take from the camera screen), **"compare"**, **"overlay"** and **"side by side"** (layouts).
- **No TV:** the phone shows the layouts itself, stacked (teacher on top, you below) in side-by-side, and overlaid in overlay.

### 3.3 Recording

- **Capture:** `AVCaptureSession` with video and audio data outputs, written with `AVAssetWriter` (H.264 or HEVC, 1080p, 30 fps), not `AVCaptureMovieFileOutput`. The frames are also needed for phase 2's live body detection, and the writer gives exact timestamps for syncing.
- **Orientation:** the UI stays portrait (the app is portrait-only). `AVCaptureDevice.RotationCoordinator` rotates the capture to the phone's physical orientation, so a phone standing landscape records a landscape video.
- **Sync:**
  - At countdown zero, the camera's next frame is captured at host time `T0`. The writer starts its session at that frame.
  - The teacher's clip is started with `AVPlayer.setRate(speed, time: clipStart, atHostTime: T0)`, so the take's time 0 is the clip's start.
  - The take stores `clipOffset` (normally 0, kept for phase 3's automatic alignment) and `recordedSpeed`.
- **Audio:** the microphone is recorded, so music and counts are audible in the take. While recording, the audio session is `.playAndRecord`; voice listening shares it.
- **Files:** `Documents/Takes/<uuid>.mov` through a second `VideoStore`. The launch orphan sweep covers this folder too, with the same 10-minute safety window.
- **Permissions:** camera and microphone (`NSCameraUsageDescription` is new). If denied, the screen explains how to allow them in Settings.
- **Interruptions:** a phone call or the app going to the background stops the take and keeps what was recorded, if at least 1 s.

### 3.4 Timeline (pure, in RepasoCore)

`TakeTimeline` maps time in the take to time in the clip:

`clipTime(takeTime) = clip.start + (takeTime − clipOffset) × recordedSpeed`, clamped to the clip.

Compare drives the **take player as the master**:
- On every play, seek or rate change, it re-cues the teacher's player at the mapped time.
- The teacher's player rate is `rate × recordedSpeed`, using `setRate(_:time:atHostTime:)` on a shared host time, so both start on the same frame.
- A drift check every 0.5 s re-syncs the teacher if they differ by more than one frame.

Frame steps step the take by one frame and seek the teacher to the mapped time.

### 3.5 Data model

New `Take` model:
- `id`, `fileName`, `createdAt`, `duration`
- `clipOffset: Double = 0`, `recordedSpeed: Double = 1`
- `mirrorTake: Bool = true`, `mirrorTeacher: Bool = false`
- `clip: Clip?`

`Clip` gains `@Relationship(deleteRule: .cascade, inverse: \Take.clip) var takes: [Take] = []`.

**Migration safety:** the change is purely additive (a new type, plus a to-many with a default), which SwiftData migrates automatically without a `VersionedSchema`.
- *Before* adding `Take`, plan Task 1 saves a store file made by the current model as a **test fixture**.
- A core test opens that fixture with the new model and checks every folder, recording and clip is intact.
- If that test fails, versioning becomes part of this work.

`LibraryService` additions:
- `addTake(to:fileName:duration:recordedSpeed:)`
- `deleteTake(_:)`, which removes the file after saving
- `setTakeMirrors(_:take:teacher:)`

Deleting a clip or recording removes its take files through the existing cleanup callback.

### 3.6 TV scene

`TVPlayerView` becomes a small router on `env.tvMode`:
- `.player`: today's behaviour.
- `.cameraSetup` / `.recording`: teacher | live camera.
- `.compare(layout)`.

The live camera reaches the TV through `AVCaptureVideoPreviewLayer`. One capture session can feed both the phone's small preview and the TV's large one.

### 3.7 Countdown

`CountdownPlan` (pure) builds the tick schedule for a length:
- every second shows its number;
- the last four seconds also speak "5", "6", "7", "8";
- at zero comes "go".

It's spoken with `AVSpeechSynthesizer` (en-US, slightly faster than default) through the playback session. Voice listening is paused during the countdown, so the app doesn't hear itself counting.

## 4. Phase 2 — Hologram

**MVP detection result (2026-12-24):**
- Vision was run on the owner's class video, at the first frame of four demo clips. It used person instance masks and body pose.
- It's fast enough: about 20 ms a frame on a Mac once loaded.
- Telling the two dancers apart automatically isn't reliable on festival footage. Only one clip of four came out right:
  - one start merged the couple into one mask;
  - one start missed the follower;
  - one start took in a bystander with the follower.
- Bystanders show up as extra people.

**Owner's decision:** tap to pick.

- **Picking (per clip):**
  - The Hologram sheet shows the clip's first frame. Every person Vision finds (`VNGeneratePersonInstanceMaskRequest`) gets a thin outline.
  - You tap the dancers to place: yours, and your partner's if you practise together. Each tap picks the person under your finger. A tap near a person counts too, since fingers miss. Tapping a picked dancer again unpicks them. Two at most.
  - A merged mask gives one outline for both. Picked outlines are coloured left to right, cyan then rose.
  - The picks are saved per clip with the frame time they came from. If the clip's start changes, they're picked again.
  - If no one is found, the sheet says so.
- **Hologram on the live view:**
  - The picked outlines are drawn as a soft glow on the camera, on the phone and the TV, whenever the camera is on, recording included (owner decision in §1). They're fainter while recording.
  - They're placed so each dancer's share of the frame height and position from centre match the class video. Pixel proportions are kept whatever the two videos' shapes.
  - On the phone, a pinch resizes the hologram and a drag moves it, both remembered per clip. "Reset size and position" is in the sheet.
  - Mirror flips the hologram with the camera, so it lines up with the mirrored teacher.
  - The sheet's "Show on camera" switch (per clip) hides the hologram without losing the picks.
- **Light version (owner, 2026-12-24):**
  - No live detection on camera frames. You judge "in place" by eye: you stand in the outline.
  - So no green outlines, no "You're in place" status, and no auto-start.
  - This keeps the practice screen's load as it was. Vision runs once per clip, when you pick.
  - Live in-place detection can be added on top later if it's missed. It would run full-body detection about 10 times a second, with each outline matched to a body whose centre is within 8% of frame width and height within 15%.

## 5. Phase 3 — Pose feedback (direction only)

- Skeletons for both videos at about 10 fps, stored per take.
- Overlay skeletons normalised by body height and hip centre.
- Automatic `clipOffset` by cross-correlating motion energy, for takes started late.
- A timeline bar coloured by pose difference, to jump to the worst moments.

## 6. Error handling

| Case | Behaviour |
|---|---|
| Camera or microphone denied | The camera screen shows a short explanation with **Open Settings**. Compare still works for existing takes. |
| No TV | Everything works on the phone (stacked layouts). A hint says mirroring gives the big split view. |
| Disk full while recording | Stop, keep what was written, toast "Storage full: take saved up to here". |
| Interruption (call, background) | Stop and keep the take if ≥ 1 s. |
| Teacher clip file missing | Practice with camera is disabled, with the existing missing-file message. |
| Store migration fails | The existing recovery screen; nothing deleted. |

## 7. Testing

- **Core (Swift Testing):**
  - `TakeTimeline` mapping (speeds, offsets, clamping, frame step).
  - `CountdownPlan` schedules.
  - `LibraryService` take operations, and the cascade on clip/recording delete with file cleanup.
  - **Opening the pre-`Take` store fixture.**
  - Phase 2's placement maths, store and outlining, as pure functions.
- **UI:** the simulator has no camera, so `-fakeCamera` feeds a bundled test video as the camera.
  - Record a take with a 3 s countdown.
  - Compare opens.
  - Switch layouts and mirror.
  - Voice "stop", "back" and "overlay" drive both videos.
  - Delete a take.
- **Device (owner):**
  - Record along with the TV mirrored and check the sync by eye (a clap at the start lines up).
  - Overlay at 0.5×.
  - Check the countdown length.

## 8. Out of scope

- Cloud and sharing beyond the share sheet.
- Scores and grades.
- More than two dancers.
- Landscape UI on the phone.
- Recording several angles.
- Editing takes.
