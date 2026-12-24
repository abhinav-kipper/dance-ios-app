# Camera practice, phase 1 (record along + compare) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Record a take of yourselves in sync with a clip, watching a live teacher | you split view on the mirrored TV, then compare the take side by side or overlaid, by touch and voice.

**Architecture:**
- Pure logic goes in `RepasoCore` and is unit-tested: the `Take` model and library operations, the `TakeTimeline` sync maths, and the `CountdownPlan` schedule.
- The app adds four pieces:
  - a `CaptureEngine` (`AVCaptureSession` → `AVAssetWriter`, with a fake source for the simulator);
  - a `CameraPracticeModel` and screen;
  - a `CompareModel` that drives two `AVPlayer`s from one timeline;
  - TV layouts selected by `env.tvMode`.

**Tech Stack:** Swift 6, SwiftUI (iOS 26), SwiftData, AVFoundation (capture, `AVAssetWriter`, `AVPlayer` host-time sync), `AVSpeechSynthesizer`, Swift Testing, XCUITest.

**Spec:** `docs/superpowers/specs/2026-12-24-repaso-camera-practice-design.md`

## Global Constraints

- iOS 26 deployment target, iPhone, portrait UI. Capture follows the phone's physical orientation through `AVCaptureDevice.RotationCoordinator`.
- No third-party dependencies. Swift 6 strict concurrency, zero warnings.
- **The store schema stays unversioned.** Adding `Take` must pass the pre-`Take` fixture test (Task 1) before anything else builds on it.
- Takes live in `Documents/Takes/`. The orphan sweep keeps files under 10 minutes old.
- Countdown lengths are 5 / 10 / 15 / 20 s, default 10 s. The last four seconds speak "5, 6, 7, 8"; then "go".
- **Playback rule:** recordings are stored unmirrored. The live preview is mirrored by default, and so is the take in Compare (`mirrorTake = true`).
- Touch targets ≥ 44 pt and accessibility labels on every icon button, as in the rest of the app.
- Commands are prefixed with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` when `xcode-select` isn't set.
- **Git:** commit only when the owner asks. End each task at a checkpoint (`git status`, `git diff --stat`).

## Review Focus

1. **Existing library after the update:** a store made before `Take` opens with every folder, recording and clip intact. Test: `preTakeStoreOpens` (Task 1).
2. **Deleting a clip or recording that has takes:** take files are removed after the save, not before. Test: `deletingClipRemovesTakeFiles` (Task 1).
3. **A take recorded at 0.5×:** in Compare, the teacher lines up at every point, not only at the start. Test: `halfSpeedTakeMapsLinearly` (Task 2).
4. **Stopping before the countdown ends** saves no take and leaves no file behind. Test: `cancelDuringCountdownLeavesNoFile` (Task 5).
5. **Voice in Compare:** "back" steps both videos, not just one. UI test step in Task 9.

---

## File map

```
Packages/RepasoCore/
  Sources/RepasoCore/Model/Take.swift                    (new)
  Sources/RepasoCore/Model/Clip.swift                    (+ takes relationship)
  Sources/RepasoCore/Model/RepasoSchema.swift            (+ Take.self)
  Sources/RepasoCore/Library/LibraryService.swift        (+ take operations; cascade cleanup)
  Sources/RepasoCore/Practice/TakeTimeline.swift         (new)
  Sources/RepasoCore/Practice/CountdownPlan.swift        (new)
  Sources/RepasoCore/Voice/VoiceCommand.swift            (+ record, compare, overlay, sideBySide)
  Tests/RepasoCoreTests/Fixtures/pre-take.store(+ -shm/-wal)   (new, Task 1 step 1)
  Tests/RepasoCoreTests/TakeTests.swift                  (new)
  Tests/RepasoCoreTests/PracticeTimingTests.swift        (new)
  Package.swift                                          (+ test resources)
Repaso/
  Camera/CaptureEngine.swift          (new: session, writer, rotation, host-time start)
  Camera/FakeCaptureSource.swift      (new: -fakeCamera plays a bundled video as frames)
  Camera/CameraPracticeModel.swift    (new: countdown, recording, saving)
  Camera/CameraPracticeView.swift     (new: phone remote)
  Camera/CountdownSpeaker.swift       (new: AVSpeechSynthesizer for CountdownPlan)
  Compare/CompareModel.swift          (new: two players, one timeline)
  Compare/CompareView.swift           (new: phone remote + no-TV layouts)
  Compare/DualVideoLayout.swift       (new: side-by-side / overlay / take-only, shared by phone and TV)
  TV/TVPlayerView.swift               (router on env.tvMode)
  App/AppEnvironment.swift            (+ takes VideoStore, tvMode, capture preview hookup)
  App/RepasoApp.swift                 (sweep Takes folder)
  Player/PlayerView.swift             (+ Practice with camera button)
  Voice/VoiceController.swift         (route commands to the active target)
  Resources/test-camera.mov           (new: fake camera feed for UI tests)
project.yml                           (+ NSCameraUsageDescription, test-camera.mov resource)
RepasoUITests/CameraPracticeUITests.swift   (new)
```

---

### Task 1: `Take` model, library operations, migration safety

**Files:**
- Create: `Model/Take.swift`, `Tests/RepasoCoreTests/TakeTests.swift`, `Tests/RepasoCoreTests/Fixtures/pre-take.store*`
- Modify: `Model/Clip.swift`, `Model/RepasoSchema.swift`, `Library/LibraryService.swift`, `Package.swift`

**Interfaces — Produces:**
- `@Model Take(fileName: String, duration: Double, recordedSpeed: Double, clip: Clip)` with `id`, `createdAt`, `clipOffset = 0`, `mirrorTake = true`, `mirrorTeacher = false`.
- `Clip.takes: [Take]`
- `LibraryService.addTake(to: Clip, fileName: String, duration: Double, recordedSpeed: Double) throws -> Take`
- `LibraryService.deleteTake(_: Take) throws`: saves, then `cleanup([], [])` and removes the file through `takeCleanup`.
- `LibraryService.setTakeMirrors(_ take: Take, take: Bool, teacher: Bool) throws`
- `LibraryService.init(context:cleanup:takeCleanup:)`, where `takeCleanup: (@MainActor ([String]) -> Void)?` gets take file names to delete.

- [ ] **Step 1: Make the fixture *before* changing any model.**
  - Write a throwaway test, `MakeFixture.swift`, run once, then delete. It creates `/tmp/pre-take.store` with `RepasoSchema.makeContainer(at:)` and adds:
    - 2 folders (one nested);
    - 1 recording with 3 clips: one favorite, one with a note, one filed in the nested folder.
  - Copy `pre-take.store`, `-shm` and `-wal` into `Tests/RepasoCoreTests/Fixtures/`.
  - Add `resources: [.copy("Fixtures")]` to the test target in `Package.swift`.
- [ ] **Step 2: Write the failing tests:**

```swift
@MainActor
struct TakeTests {
    @Test func preTakeStoreOpens() throws {
        let dir = try TestVideo.tempDir()
        for suffix in ["", "-shm", "-wal"] {
            let src = try #require(Bundle.module.url(forResource: "pre-take.store\(suffix)", withExtension: nil, subdirectory: "Fixtures"))
            try FileManager.default.copyItem(at: src, to: dir.appendingPathComponent("lib.store\(suffix)"))
        }
        let container = try RepasoSchema.makeContainer(at: dir.appendingPathComponent("lib.store"))
        TestContainers.retained.append(container)
        let ctx = container.mainContext
        #expect(try ctx.fetchCount(FetchDescriptor<Folder>()) == 2)
        #expect(try ctx.fetchCount(FetchDescriptor<Clip>()) == 3)
        let clips = try ctx.fetch(FetchDescriptor<Clip>())
        #expect(clips.contains { $0.isFavorite })
        #expect(clips.contains { $0.note != nil })
        #expect(clips.allSatisfy { $0.takes.isEmpty })
    }

    @Test func addAndDeleteTake() throws {
        let removed = Box()
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx, takeCleanup: { removed.files += $0 })
        let clip = try makeFiledClip(lib)
        let take = try lib.addTake(to: clip, fileName: "t1.mov", duration: 12, recordedSpeed: 0.5)
        #expect(clip.takes.map(\.id) == [take.id])
        #expect(take.recordedSpeed == 0.5 && take.mirrorTake && !take.mirrorTeacher)
        try lib.deleteTake(take)
        #expect(clip.takes.isEmpty)
        #expect(removed.files == ["t1.mov"])
    }

    @Test func deletingClipRemovesTakeFiles() throws {
        let removed = Box()
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx, takeCleanup: { removed.files += $0 })
        let clip = try makeFiledClip(lib)
        _ = try lib.addTake(to: clip, fileName: "a.mov", duration: 5, recordedSpeed: 1)
        _ = try lib.addTake(to: clip, fileName: "b.mov", duration: 5, recordedSpeed: 1)
        try lib.deleteClip(clip)
        #expect(try ctx.fetchCount(FetchDescriptor<Take>()) == 0)
        #expect(Set(removed.files) == ["a.mov", "b.mov"])
    }
}

final class Box { var files: [String] = [] }

@MainActor
func makeFiledClip(_ lib: LibraryService) throws -> Clip {
    let folder = try lib.createFolder(named: "Turns", in: nil)
    let rec = try lib.addRecording(fileName: "r.mov", duration: 60, recordedAt: nil, photosAssetID: nil)
    let clip = try lib.addClip(to: rec, name: "Wrap", instructors: [], start: 10, end: 20)
    try lib.finish(rec, folders: [clip.id: folder])
    return clip
}
```

- [ ] **Step 3:** Run `swift test --filter TakeTests`. Expected: compile failure (`Take` missing).
- [ ] **Step 4: Implement.**
  - `Take.swift` as in the interfaces above.
  - `Clip.takes` with `@Relationship(deleteRule: .cascade, inverse: \Take.clip)`.
  - Add `Take.self` to `RepasoSchema.models`.
  - Give `LibraryService` a `takeCleanup` parameter (default nil, so existing call sites keep compiling).
  - `deleteClip` and `deleteRecording` (and every path that deletes clips: folder delete-with-contents, whole-clip delete) collect `takes.map(\.fileName)` before deleting, and call `takeCleanup` after `save()`.
- [ ] **Step 5:** Run the full core suite. Expected: all pass, including `preTakeStoreOpens`.
  - **If `preTakeStoreOpens` fails, stop and report.** Versioning becomes required; see the spec §3.5.
- [ ] **Step 6:** Checkpoint.

### Task 2: `TakeTimeline` and `CountdownPlan` (pure)

**Files:** Create `Practice/TakeTimeline.swift`, `Practice/CountdownPlan.swift`, `Tests/RepasoCoreTests/PracticeTimingTests.swift`

**Interfaces — Produces:**
- `struct TakeTimeline { init(clipStart: Double, clipEnd: Double, clipOffset: Double, recordedSpeed: Double); func clipTime(atTakeTime: Double) -> Double; func teacherRate(forPlaybackRate: Double) -> Double; func takeTime(atClipTime: Double) -> Double }`
- `struct CountdownPlan { init(seconds: Int); let ticks: [Tick] }`, where `struct Tick: Equatable { let second: Int; let shows: String; let says: String? }` and `second` counts down from the length to 0.

- [ ] **Step 1: Failing tests:**

```swift
struct PracticeTimingTests {
    @Test func normalSpeedStartsAtClipStart() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 1)
        #expect(t.clipTime(atTakeTime: 0) == 10)
        #expect(t.clipTime(atTakeTime: 4) == 14)
        #expect(t.clipTime(atTakeTime: 30) == 20)       // clamped
    }
    @Test func halfSpeedTakeMapsLinearly() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 0, recordedSpeed: 0.5)
        #expect(t.clipTime(atTakeTime: 8) == 14)        // 8 s of take = 4 s of clip
        #expect(t.teacherRate(forPlaybackRate: 1) == 0.5)
        #expect(t.teacherRate(forPlaybackRate: 0.5) == 0.25)
        #expect(t.takeTime(atClipTime: 14) == 8)
    }
    @Test func offsetShiftsStart() {
        let t = TakeTimeline(clipStart: 10, clipEnd: 20, clipOffset: 1.5, recordedSpeed: 1)
        #expect(t.clipTime(atTakeTime: 1.5) == 10)
        #expect(t.clipTime(atTakeTime: 0) == 10)        // before the clip began: clamped
    }
    @Test func tenSecondCountdown() {
        let plan = CountdownPlan(seconds: 10)
        #expect(plan.ticks.map(\.second) == Array((0...10).reversed()))
        #expect(plan.ticks.compactMap(\.says) == ["5", "6", "7", "8", "Go"])
        #expect(plan.ticks.first?.shows == "10" && plan.ticks.last?.shows == "Go")
    }
    @Test func fiveSecondCountdownSaysOnlyLastFour() {
        let plan = CountdownPlan(seconds: 5)
        #expect(plan.ticks.map(\.says) == [nil, "5", "6", "7", "8", "Go"])
    }
}
```

- [ ] **Step 2:** Run; expected fail. **Step 3:** Implement. `CountdownPlan`: `says` is "5…8" at seconds 4…1, "Go" at 0, nil otherwise; `shows` is the number, or "Go" at 0. **Step 4:** Run; expected pass. **Step 5:** Checkpoint.

### Task 3: Takes storage and cleanup wiring

**Files:** Modify `App/AppEnvironment.swift`, `App/RepasoApp.swift`

- `AppEnvironment.takes = VideoStore(directory: Documents/Takes)`.
- `library(_:)` passes `takeCleanup: { names in names.forEach(takes.remove(fileName:)) }`.
- `sweepOrphans` also sweeps `takes`, keeping the `Take.fileName` set.
- **Verify:** the app builds with zero warnings; all existing UI tests still pass. **Checkpoint.**

### Task 4: `CaptureEngine` + fake source

**Files:** Create `Camera/CaptureEngine.swift`, `Camera/FakeCaptureSource.swift`, `Resources/test-camera.mov`

**Interfaces — Produces:**
- `@MainActor final class CaptureEngine`:
  - `var previewLayerSession: AVCaptureSession?` (nil when fake)
  - `var fakeFrames: AVPlayer?` (the fake feed, for previews)
  - `func start(position: AVCaptureDevice.Position) async throws`
  - `func beginRecording(to url: URL) async throws -> UInt64`: returns the host time `T0` of the first written frame.
  - `func finishRecording() async throws -> Double`: returns the duration.
  - `func cancelRecording()`: deletes the partial file.
  - `func stop()`
- **Real path:**
  - Session preset `.high`; video and audio data outputs on a serial queue; an `AVAssetWriter` (`.mov`, HEVC when supported, else H.264) with an `expectsMediaDataInRealTime` input.
  - The `RotationCoordinator` angle applied to the video connection.
  - The session starts at the first frame after `beginRecording`, and `T0` is that frame's PTS on the host clock.
- **Fake path (`-fakeCamera`):** plays the bundled `test-camera.mov` in a loop for previews. "Recording" copies its first N seconds with `AVAssetExportSession`, timed to match, so UI tests get a real take file.
- **Verify:** builds clean. The real path is checked on device in Task 10. **Checkpoint.**

### Task 5: Camera practice screen + countdown

**Files:** Create `Camera/CameraPracticeModel.swift`, `Camera/CameraPracticeView.swift`, `Camera/CountdownSpeaker.swift`; modify `project.yml` (`NSCameraUsageDescription: "Repaso records your practice so you can compare it with the class video. Recordings stay on your iPhone."`).

**Interfaces — Produces:**
- `@Observable @MainActor final class CameraPracticeModel`:
  - `init(clip: Clip, env: AppEnvironment)`
  - `enum Phase { ready, counting(Int), recording(elapsed: Double), saving, failed(String) }`
  - `var countdownSeconds` (`@AppStorage("camera.countdown")`, default 10)
  - `func record()`, `func stop()`, `func close()`
  - `var teacherPlayer: AVPlayer`
  - `var lastTake: Take?`
- **Behaviour:**
  - `record()`:
    1. Pauses voice listening (`env.voice.suspend()`, new: stops acting, keeps the session).
    2. Runs `CountdownPlan` through `CountdownSpeaker` (`AVSpeechSynthesizer`, en-US, rate 0.55).
    3. At zero, calls `beginRecording`, then `teacherPlayer.setRate(speed, time: clipStart, atHostTime: CMClockMakeHostTimeFromSystemUnits(T0))`, then resumes voice.
  - Recording stops 1 s after the clip end (boundary time observer) or on `stop()`.
  - Saving goes through `addTake(…)`; then `lastTake` is set and Compare opens.
  - `stop()` during the countdown cancels with no file left (Review Focus 4: unit-test it with a fake engine through a small `CaptureRecording` protocol).
- **View (phone):** the remote described in the spec §3.1. Sets `env.tvMode = .camera(model)` on appear and `.player` on disappear.
- **Verify:** builds clean. A UI test comes in Task 9. **Checkpoint.**

### Task 6: TV router and camera layout

**Files:** Modify `TV/TVPlayerView.swift`, `App/AppEnvironment.swift`; create `Compare/DualVideoLayout.swift`.

- `enum TVMode { case player; case camera(CameraPracticeModel); case compare(CompareModel) }`, held as `env.tvMode`.
- `DualVideoLayout(left: AnyView, right: AnyView, layout: Layout, overlayOpacity: Double)`, where `Layout` is `.sideBySide` (an `HStack`, each side aspect-fit at full height), `.overlay` (a `ZStack`, left over right at `overlayOpacity`) or `.right`.
- Camera mode on the TV:
  - left = the teacher's `PlayerLayerView`;
  - right = a live `AVCaptureVideoPreviewLayer` (or the fake player), mirrored with `scaleEffect(x: -1)`;
  - top = the countdown number (huge) or "● REC 0:04";
  - bottom = the status line.
- **Verify:** builds clean. Visual check through the UI test screenshot of the TV view: run the test with an external display, or render `TVPlayerView` in a test host window. **Checkpoint.**

### Task 7: Compare

**Files:** Create `Compare/CompareModel.swift`, `Compare/CompareView.swift`.

**Interfaces — Produces:**
- `@Observable @MainActor final class CompareModel`:
  - `init(take: Take, env: AppEnvironment)`
  - `let takePlayer: AVPlayer`, `let teacherPlayer: AVPlayer`
  - `var layout: DualVideoLayout.Layout`, `var overlayOpacity = 0.4`
  - `var isPlaying`, `var speed`
  - `func play()`, `pause()`, `step(by:)`, `seek(by:)`, `restart()`, `reverse()`, `setSpeed(_:)`
  - `func select(_ take: Take)`
- **Sync:** every transport call goes through `TakeTimeline`:
  - `play()` picks a host time 50 ms ahead, then `takePlayer.setRate(speed, time: t, atHostTime: h)` and `teacherPlayer.setRate(timeline.teacherRate(speed), time: timeline.clipTime(t), atHostTime: h)`.
  - A 0.5 s drift check re-cues the teacher if it is off by more than 1/30 s.
  - `step(by:)` steps the take and seeks the teacher with zero tolerance.
- **View:** the phone remote (transport, speed, layout picker, opacity slider, mirror toggles, takes strip, Again, Delete with confirmation). With no TV it shows `DualVideoLayout` itself, stacked vertically in side-by-side. Sets `env.tvMode = .compare(self)`.
- **Verify:** builds clean. **Checkpoint.**

### Task 8: Voice in camera and compare

**Files:** Modify `Voice/VoiceCommand.swift` (+ tests), `Voice/VoiceController.swift`, `Camera/*`, `Compare/*`.

- New commands:
  - `.record` ("record", "start recording")
  - `.compare` ("compare")
  - `.layout(.overlay)` ("overlay", "ghost")
  - `.layout(.sideBySide)` ("side by side", "split")
- Parser tests first, in the existing style: each word, and "record" not deferred.
- `VoiceController.perform` is set by whichever screen is on top: Player, CameraPractice or Compare. Each maps the commands it supports and returns nil for the rest. Compare reuses the Player's mapping (stop, play, frames, frame by frame, reverse, seconds, speeds, again) through `CompareModel`'s matching API.
- **Checkpoint.**

### Task 9: UI tests

**Files:** Create `RepasoUITests/CameraPracticeUITests.swift`.

- Launch with `-uiTesting -seedDemo -noLivePreviews -fakeCamera -fakeVoice`, and add `-cameraCountdown 3` (read by `CameraPracticeModel`).
- **Flow:**
  1. Turns → Wrap and unwrap → **Practice with camera**.
  2. Record. The countdown chip reads 3…Go. "● REC" shows.
  3. Stop. Compare opens and "Takes (1)" shows.
  4. Switch to Overlay, then Mirror.
  5. Turn the mic on and say "stop": both videos pause, so the `take` and `teacher` accessibility labels both read "Play".
  6. Say "back" (one frame): both position values change.
  7. Delete the take (confirm), then "Takes (0)".
  8. Close.
- Also: record, then Stop during the countdown leaves Takes (0).
- **Run:** this test plus the full suite. All green. **Checkpoint.**

### Task 10: Device check (owner)

- Install on the iPhone and screen-mirror to the TV, with the phone landscape on a stand.
- **Check:**
  1. The split view on the TV, with the live camera large and mirrored.
  2. The 10 s countdown is long enough; "5, 6, 7, 8, go" is audible.
  3. Clap at "go": the clap lines up with the teacher's first frame in Compare.
  4. Overlay at 0.5× stays aligned to the end.
  5. "stop" and "back" control both videos.
- Share the voice log if commands miss. Adjust the defaults, such as countdown length and overlay opacity, from the owner's feedback.

---

## Self-review

- **Spec coverage:**
  - §3.1 flow → Tasks 4–6;
  - §3.2 compare → 7;
  - §3.3 recording → 4–5;
  - §3.4 timeline → 2, 7;
  - §3.5 model → 1;
  - §3.6 TV → 6;
  - §3.7 countdown → 2, 5;
  - §6 errors → 4–5 (denied permissions, disk full, interruption), 7 (missing file);
  - §7 testing → 1, 2, 8, 9, 10.
- **Phase 2 compatibility:** the engine already delivers frames (not just a file), so live body detection can tap the same video output. `TVMode.camera` has room for a hologram overlay.
- **Biggest risk:** host-time sync of capture and `AVPlayer` on device. Task 10's clap test proves it. The fallback is auto-alignment by audio cross-correlation, which moves forward from phase 3.
