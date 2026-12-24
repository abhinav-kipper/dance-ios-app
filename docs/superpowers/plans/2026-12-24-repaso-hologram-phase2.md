# Repaso Hologram (Phase 2, light) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:**
- You tap the teacher's dancers on a clip's first frame.
- Their outlines glow on the practice camera, on the phone and the TV.
- You can stand in their place, then pinch and drag to fit.

**Architecture:**
- **Pure core (RepasoCore):** the hologram's data and placement maths, plus a small JSON store per clip. Vision is wrapped once, for outlining people in one frame.
- **App:**
  - a Hologram sheet for picking;
  - an overlay drawn inside the live camera view, under its mirror.
- **No per-frame work:** Vision runs only when you pick.
- **Test flag:** `-fakePeople` stands in for Vision in UI tests, as `-fakeCamera` does for the camera.

**Tech Stack:** Swift 6, SwiftUI, AVFoundation, Vision (`VNGeneratePersonInstanceMaskRequest`, `VNDetectContoursRequest`), Swift Testing, XCUITest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-24-repaso-camera-practice-design.md` §4, including "Light version (owner, 2026-12-24)".

## Global Constraints

- **Toolchain:**
  - iOS 26.0 deployment target; Swift 6 strict concurrency.
  - **Zero compiler warnings** (`scratchpad/build-check.sh` fails on any).
  - Every Xcode command is prefixed with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
  - After adding or removing app files, run `xcodegen generate`.
  - UI test runs pass `-collect-test-diagnostics never`.
- **Git:**
  - Work on `main`; never switch branches.
  - **Don't commit until the owner asks** (CLAUDE.md); there are no commit steps.
- **Values pinned by the spec:**
  - Picks: two at most.
  - Tap tolerance: the nearest person within 4% of frame width.
  - Colours: outline 1 (leftmost) cyan, outline 2 `Theme.rose`.
  - Hologram opacity: 0.45 while recording.
  - Light version: **no live detection, no green outlines, no auto-start.** Status copy is unchanged.
- **Copy (exact):**
  - Sheet title "Hologram". Hint: "Tap the dancers to place: yours, and your partner's if you practise together."
  - States: "Finding the dancers…", "No one found in the first frame of this clip.", "Two at most: tap one to remove it".
  - Switch: "Show on camera". Button: "Reset size and position".
  - Camera-pane button label: "Hologram".
- **Storage:** holograms are JSON in Application Support/Holograms/`<clip id>.json`. They're not in SwiftData: the schema stays untouched.
- **Logging:** `Logger(subsystem: "com.amudgal.repaso", category: "hologram")`.

## Review Focus

1. **Phone on a tripod in landscape while the UI stays portrait.** The preview angle then differs from the capture angle, and the hologram must turn with the picture rather than sit sideways. Task 1's `pictureFrame` tests pin the maths.
2. **Clip trimmed after picking.** Its start moves, so the old picks are stale and must not show. Task 2's `startChangedForgets`.
3. **A finger landing just beside a dancer** should still pick them; a tap on empty floor far from anyone picks nobody. Task 3's `LabelGrid` tests.
4. **Vision finds no one, or fails** (the simulator may not support person masks). The sheet must say so rather than spin forever. Task 4's picker ends in `.nobody` or `.failed`; the owner's device check covers the real path.
5. **Mirror on and off.** The hologram must flip with the camera so it stays over the same spot as the mirrored teacher. Task 5 draws it inside `LiveCameraView` before its mirror; the device check confirms by eye.

---

### Task 1: Hologram model and placement maths (core)

**Files:**
- Create: `Packages/RepasoCore/Sources/RepasoCore/Hologram/Hologram.swift`
- Create: `Packages/RepasoCore/Sources/RepasoCore/Hologram/HologramGeometry.swift`
- Test: `Packages/RepasoCore/Tests/RepasoCoreTests/HologramGeometryTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct Hologram: Codable, Equatable, Sendable {
      public var frameTime: Double          // the clip start its outlines came from
      public var frameAspect: Double        // class video width / height
      public var outlines: [[CGPoint]]      // normalized 0...1, top-left origin, left to right
      public var scale: Double              // default 1
      public var offset: CGPoint            // default .zero, in fractions of the camera picture
      public var showOnCamera: Bool         // default true
      public init(frameTime: Double, frameAspect: Double, outlines: [[CGPoint]])   // sorts outlines left to right by box midX
      public var isAdjusted: Bool           // scale != 1 || offset != .zero
  }
  public enum HologramGeometry {
      public static func place(_ hologram: Hologram, cameraAspect: Double) -> [[CGPoint]]
      public static func boundingBox(_ points: [CGPoint]) -> CGRect
      public static func fit(aspect: Double, in bounds: CGRect) -> CGRect
      /// The level picture's rect in a pane turned by `turnDegrees` (angle shown − capture angle, a multiple of 90):
      /// draw in `box`, turn it, and centre it in the pane.
      public static func pictureFrame(levelAspect: Double, pane: CGSize, turnDegrees: Double) -> (box: CGSize, picture: CGRect)
  }
  ```

- [ ] **Step 1: Write the failing tests** in `HologramGeometryTests.swift` (compare doubles to 1e-9):
  - `outlinesSortLeftToRight`: outlines given right-then-left come back left-then-right. Defaults: scale 1, offset zero, `showOnCamera`, not adjusted.
  - `sameShapeKeepsPoints`: frameAspect 0.5625, cameraAspect 0.5625 → the points are unchanged.
  - `widerCameraKeepsProportions`: frameAspect 0.5625, cameraAspect 16/9. The point (0.75, 0.2) maps to (0.5791015625, 0.2).
  - `scaleAndOffsetApply`: scale 1.2, offset (0.05, −0.1), same aspects. The point (0.75, 0.2) maps to (0.85, 0.04); `isAdjusted`.
  - `boundingBoxOfPoints`: [(0.2,0.3), (0.5,0.1), (0.4,0.9)] → (0.2, 0.1, 0.3, 0.8).
  - `fitLetterboxes`: aspect 0.5625 in (0,0,400,300) → (115.625, 0, 168.75, 300).
  - `pictureFrameUnturned`: levelAspect 0.5625, pane (200, 400), turn 0 → box (200, 400); picture (0, 200/9, 200, 3200/9).
  - `pictureFrameQuarterTurn`: levelAspect 16/9, pane (200, 400), turn 90 → box (400, 200); picture (200/9, 0, 3200/9, 200).
- [ ] **Step 2: Run them and see them fail**
  Run: `cd Packages/RepasoCore && swift test --filter HologramGeometryTests`
  Expected: "cannot find 'Hologram' in scope".
- [ ] **Step 3: Implement:**
  - `place`, for each point:
    - x′ = 0.5 + (x − 0.5) × (frameAspect / cameraAspect) × scale + offset.x
    - y′ = 0.5 + (y − 0.5) × scale + offset.y
  - `pictureFrame` swaps the box's sides for odd quarter turns; the picture is `fit(levelAspect, in: box)`.
- [ ] **Step 4: Run them and see them pass:** 8 pass.

### Task 2: Hologram store (core)

**Files:**
- Create: `Packages/RepasoCore/Sources/RepasoCore/Hologram/HologramStore.swift`
- Test: `Packages/RepasoCore/Tests/RepasoCoreTests/HologramStoreTests.swift`

**Interfaces:**
- Consumes: `Hologram`.
- Produces:
  ```swift
  public struct HologramStore: Sendable {
      public let directory: URL
      public init(directory: URL)
      public static func appDefault() -> HologramStore                // Application Support/Holograms
      public func load(clipID: UUID, start: Double) -> Hologram?    // nil if missing, unreadable, or |frameTime − start| > 0.01
      public func save(_ hologram: Hologram, clipID: UUID) throws   // creates the directory; atomic write
      public func remove(clipID: UUID)
      public func sweep(keeping clipIDs: Set<UUID>)                 // deletes <uuid>.json for other ids only
  }
  ```
- [ ] **Step 1: Write the failing tests** (each uses `TestVideo.tempDir()`):
  - `roundTrip`: scale 1.3, offset (0.1, 0), showOnCamera false → loads equal.
  - `startChangedForgets`: frameTime 30 → `load(start: 31)` nil, `load(start: 30.005)` not nil.
  - `removeForgets`.
  - `sweepKeepsOnlyKnown`: A and B saved, `sweep(keeping: [A])` → A loads, B doesn't, a stray `notes.txt` survives.
  - `unreadableFileIsNone`: "nonsense" in `<A>.json` → nil.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement** with `JSONEncoder` and `JSONDecoder`; `appDefault()` = `URL.applicationSupportDirectory.appending(path: "Holograms")`.
- [ ] **Step 4: See them pass:** 5 pass.

### Task 3: Outlining people with Vision (core)

**Files:**
- Create: `Packages/RepasoCore/Sources/RepasoCore/Hologram/LabelGrid.swift`
- Create: `Packages/RepasoCore/Sources/RepasoCore/Hologram/PersonOutliner.swift`
- Test: `Packages/RepasoCore/Tests/RepasoCoreTests/PersonOutlinerTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct LabelGrid: Sendable, Equatable {
      public let width: Int, height: Int
      public let labels: [UInt8]                       // row-major, top row first, 0 = nobody
      public init(width: Int, height: Int, labels: [UInt8])
      public init?(pixelBuffer: CVPixelBuffer)         // kCVPixelFormatType_OneComponent8
      /// The person at `point` (normalized, top-left); else the nearest within `radius` (fraction of width); else nil.
      public func label(at point: CGPoint, radius: Double = 0.04) -> Int?
  }
  public struct FoundPeople: Sendable {
      public let frameAspect: Double
      public let outlines: [Int: [CGPoint]]            // label → outline, normalized top-left
      public let labels: LabelGrid
      public init(frameAspect: Double, outlines: [Int: [CGPoint]], labels: LabelGrid)
  }
  public enum PersonOutliner {
      public static func find(in image: CGImage) throws -> FoundPeople
      public static func outline(ofMask mask: CVPixelBuffer) throws -> [CGPoint]?
  }
  ```
- [ ] **Step 1: Write the failing tests:**
  - `labelUnderPoint`: 4×4 grid, label 2 in the top-right 2×2 → `label(at: (0.9, 0.1)) == 2`.
  - `labelNearbyCounts`: `label(at: (0.4, 0.1), radius: 0.2) == 2`; `label(at: (0.1, 0.9), radius: 0.04) == nil`.
  - `outlineOfRectangleMask`: a 100×200 OneComponent8 buffer, 255 inside x 20..<60, y 50..<150. The bounding box is (0.2, 0.25, 0.4, 0.5) within 0.03.
  - `emptyMaskHasNoOutline` → nil.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement:**
  - `outline(ofMask:)`:
    - `VNDetectContoursRequest` with `detectsDarkOnLight = false`, `contrastAdjustment = 1`, `maximumImageDimension = 512`.
    - Take the top-level contour with the most points and `polygonApproximation(epsilon: 0.004)`.
    - Flip y to top-left.
  - `find(in:)`:
    - `VNGeneratePersonInstanceMaskRequest` → for each instance, `generateMask(forInstances:)` → outline.
    - `LabelGrid(pixelBuffer: instanceMask)`.
    - Log the count and milliseconds.
- [ ] **Step 4: See them pass:** 4 pass.

### Task 4: Picking dancers in the Hologram sheet (app)

**Files:**
- Create: `Repaso/Hologram/HologramPicker.swift`
- Create: `Repaso/Hologram/HologramSheet.swift`
- Modify: `Repaso/App/AppEnvironment.swift`: `let holograms = HologramStore.appDefault()`; `sweepOrphans` sweeps it, keeping every `Clip.id`.
- Modify: `Repaso/Camera/CameraPracticeModel.swift`: `private(set) var hologram: Hologram?` loaded in `start()`, and `func reloadHologram()`.
- Modify: `Repaso/Camera/CameraPracticeView.swift`:
  - a camera-pane button at top leading: 40 pt glass circle, symbol `figure.2`, label "Hologram", `.isSelected` when shown;
  - `.sheet` → `HologramSheet`.
- Test: `RepasoUITests/CameraPracticeUITests.swift` (a new test in the existing class).

**Interfaces:**
- Consumes: `Hologram`, `HologramStore`, `PersonOutliner`, `FoundPeople`, `LabelGrid`.
- Produces:
  ```swift
  @MainActor @Observable final class HologramPicker {
      enum State: Equatable { case loading, ready, nobody, failed(String) }
      struct Person: Identifiable { let id: Int /* label */; let outline: [CGPoint]; let box: CGRect }
      private(set) var state: State
      private(set) var frame: CGImage?
      private(set) var frameAspect: Double
      private(set) var people: [Person]          // left to right
      private(set) var picked: [Int]             // labels in pick order, max 2
      private(set) var hint: String?
      init(clip: Clip, teacherURL: URL, existing: Hologram?)
      func load() async
      func tap(at point: CGPoint)                // normalized top-left
      func toggle(_ person: Person)
      func makeHologram(keeping old: Hologram?) -> Hologram?   // nil when nothing is picked; keeps scale, offset, showOnCamera
  }
  ```
- [ ] **Step 1: Write the failing UI test** `testPickDancersShowsHologram`:
  - `openCamera(countdown: 3, extra: ["-fakePeople"])`.
  - Tap "Hologram": "Dancer 1" and "Dancer 2" appear within 10 s, neither selected.
  - Tap "Dancer 1" (selected), then "Done" → the element `hologram` has label "Hologram, 1 dancer".
  - Reopen: "Dancer 1" is still selected. Tap "Dancer 2", then "Done" → "Hologram, 2 dancers".
  - Reopen, switch off "Show on camera", "Done" → no `hologram` element.
- [ ] **Step 2: See it fail** (no "Hologram" button).
- [ ] **Step 3: Implement the picker:**
  - The frame comes from `AVAssetImageGenerator` at `clip.start`: `appliesPreferredTrackTransform`, zero tolerances, `maximumSize` 1080×1080.
  - Run `PersonOutliner.find` off the main actor.
  - Empty → `.nobody`. Thrown → `.failed("Couldn't look for dancers in this clip")`.
  - Existing outlines are matched back to labels via the label at each outline box's centre.
  - `-fakePeople` skips Vision:
    - label 1 box (0.30, 0.25, 0.18, 0.60);
    - label 2 box (0.55, 0.28, 0.16, 0.55);
    - outlines are the box corners; a 64×64 `LabelGrid`.
  - A third pick sets the hint and changes nothing.
- [ ] **Step 4: Implement the sheet:**
  - The frame is aspect-fit with every person outlined: 1.5 pt white at 0.7 opacity; picked ones 3 pt cyan or rose with a 0.15 fill.
  - `SpatialTapGesture` → `tap(at:)`.
  - Invisible accessible buttons "Dancer N" (left to right) over each box, `.isSelected` when picked.
  - "Show on camera" (disabled with no picks) and "Reset size and position" (only when adjusted).
  - "Done" saves, or removes when nothing is picked, then the model reloads.
  - Until Task 5, the camera pane carries an empty accessibility element `hologram` with the dancer count.
- [ ] **Step 5: See it pass;** all `CameraPracticeUITests` pass; `build-check.sh` → 0 warnings.

### Task 5: The hologram on the camera, with pinch and drag (app)

**Files:**
- Create: `Repaso/Hologram/HologramOverlay.swift`
- Modify: `Repaso/Camera/CaptureEngine.swift`: `levelAspect: Double`, the upright picture's width/height for `captureAngle`, from the active format's dimensions; for the fake camera, the test movie's presentation size.
- Modify: `Repaso/Camera/LiveCameraView.swift`: new `hologram: HologramOverlay?` parameter (default nil), drawn before the mirror `scaleEffect`.
- Modify: `Repaso/Camera/CameraPracticeModel.swift`: `adjustHologram(scale:offset:)` (live), `saveHologramAdjustment()` (on gesture end), `resetHologramAdjustment()`.
- Modify: `Repaso/Camera/CameraPracticeView.swift` (overlay with gestures), `Repaso/TV/TVPracticeViews.swift` (overlay, no gestures), `Repaso/Hologram/HologramSheet.swift` (reset button wired).
- Test: `RepasoUITests/CameraPracticeUITests.swift`.

**Interfaces:**
- Consumes: `HologramGeometry.place`, `pictureFrame`; `CameraPracticeModel.hologram`.
- Produces:
  ```swift
  struct HologramOverlay: View {          // un-mirrored level space; LiveCameraView mirrors it with the camera
      let hologram: Hologram
      let levelAspect: Double
      let turnDegrees: Double             // angle shown − captureAngle
      let recording: Bool
      var mirrored = false                // only to turn drags the right way
      var onAdjust: ((Double, CGPoint, Bool) -> Void)? = nil   // scale, offset, ended; nil = no gestures (TV)
  }
  ```
- [ ] **Step 1: Write the failing UI test** `testPinchResizesHologram`:
  - Pick "Dancer 1" and tap "Done". The `hologram` value doesn't contain "resized".
  - `hologram.pinch(withScale: 1.6, velocity: 1)` → the value contains "resized".
  - Open the sheet → "Reset size and position" → "Done" → the value doesn't contain "resized".
- [ ] **Step 2: See it fail.**
- [ ] **Step 3: Implement the overlay:**
  - Outlines from `place(hologram, cameraAspect: levelAspect)` are drawn in the `picture` rect of `pictureFrame(levelAspect:pane:turnDegrees:)`, inside a `box`-sized frame rotated by `turnDegrees` and centred in the pane.
  - 3 pt strokes, cyan and rose, with an 8 pt shadow glow and a 0.12 fill; opacity 0.45 while recording.
  - Gestures:
    - `MagnifyGesture` multiplies the scale, clamped 0.5...2.
    - `DragGesture` adds Δ / picture size to the offset. The drag is rotated by −turnDegrees and its x negated when mirrored, so the outline follows the finger.
  - Accessibility: identifier `hologram`; label "Hologram, N dancer(s)"; value "resized" when adjusted, else empty.
  - Not drawn when `showOnCamera` is off.
- [ ] **Step 4: All camera UI tests pass** (4); core tests pass; `build-check.sh` → 0 warnings.

### Task 6: Whole checks and the owner's device check

- [ ] **Step 1:** `swift test` in `Packages/RepasoCore`. Expected: 213 + 17 = 230 pass.
- [ ] **Step 2:** `build-check.sh` → "compiler warnings: 0"; then `ui-suite.sh`. Expected: all pass; a lone `WalkthroughTests.testArrangeReordersClips` failure is the known drag flake, so rerun it alone.
- [ ] **Step 3:** Build for the iPhone (`00008140-001631DC0C31801C`) and install with `devicectl`. Expected: "App installed".
- [ ] **Step 4:** Add the owner's checklist to the hand-over note:
  - Pick dancers on Hammerlock exit and on a merged clip.
  - Stand in the outline.
  - Check it lines up with Mirror on and off.
  - Check the TV shows it.
  - Pinch and drag.
  - With the phone on a tripod in landscape, check the outline isn't sideways.
