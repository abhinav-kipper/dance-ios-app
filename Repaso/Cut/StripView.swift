import SwiftUI
import UIKit
import RepasoCore

/// The scrolling part of the Cut strip: tiles, clip ranges and trim handles.
///
/// UIKit's scroll view, because the strip has to know at every moment whether a finger (or its momentum) is moving it.
/// SwiftUI's `onScrollPhaseChange` reports `.idle` in the middle of a drag whenever the strip is redrawn, which let
/// playback pull against the finger and froze the video while the strip kept moving.
struct StripView: UIViewRepresentable {
    let model: CutModel
    let clips: [Clip]
    let onScrolled: () -> Void
    let onTrimmed: (Clip, ClosedRange<Double>) -> Void

    func makeUIView(context: Context) -> StripScroller { StripScroller(model: model) }

    func updateUIView(_ strip: StripScroller, context: Context) {
        strip.onScrolled = onScrolled
        let selected = clips.first { $0.id == model.selectedID }
        strip.onTrimmed = { range in
            if let selected { onTrimmed(selected, range) }
        }
        strip.show(StripScroller.Content(
            time: model.time,
            isPlaying: model.isPlaying,
            visibleSeconds: model.visibleSeconds,
            // A clip of the whole video marks nothing; its tint would only dim every picture.
            clips: clips.filter { $0.id != model.selectedID && $0.length < model.duration - 0.1 }.map(\.range),
            selected: selected.map { model.draftRange ?? $0.range },
            mark: model.session.markStart.map { min($0, model.time)...max($0, model.time) }))
    }
}

/// Lays the whole video along a scroll view so that the time in the middle of the view is the model's time.
final class StripScroller: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    struct Content: Equatable {
        var time = 0.0
        var isPlaying = false
        var visibleSeconds = CutStrip.defaultVisible
        var clips: [ClosedRange<Double>] = []
        var selected: ClosedRange<Double>?
        var mark: ClosedRange<Double>?
    }

    var onScrolled: () -> Void = {}
    var onTrimmed: (ClosedRange<Double>) -> Void = { _ in }

    private let model: CutModel
    private var content = Content()

    private let scroll = UIScrollView()
    private let film = UIView()
    private var tiles: [Int: CALayer] = [:]
    private var tileSpan = 0.0
    private var clipSpans: [StripSpan] = []
    private let markSpan = StripSpan(fill: UIColor(Theme.rose).withAlphaComponent(0.28), line: UIColor(Theme.rose), lineHeight: 3)
    private let selectedSpan = StripSpan(fill: UIColor(Theme.accent).withAlphaComponent(0.10), line: UIColor(Theme.accent), lineHeight: 3)
    private let startHandle = StripHandle(edge: .start)
    private let endHandle = StripHandle(edge: .end)

    private lazy var touch = UILongPressGestureRecognizer(target: self, action: #selector(touched))
    private var laidOutSize = CGSize.zero
    /// A finger is down on the strip, moving or not.
    private var isTouched = false
    /// The strip was moving by itself when the finger came down: that touch stops it, it isn't a tap.
    private var caughtMoving = false
    /// Set while this view moves the strip, so only the finger's scrolling moves the video.
    private var isFollowing = false
    /// Where an animated move is heading.
    private var glideTarget: CGFloat?
    private var pinchBase: Double?
    /// The handle being dragged: where the finger and the range were when it was picked up.
    private var grab: (x: CGFloat, range: ClosedRange<Double>)?

    init(model: CutModel) {
        self.model = model
        super.init(frame: .zero)
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.panGestureRecognizer.maximumNumberOfTouches = 1
        addSubview(scroll)

        film.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        film.layer.cornerRadius = 10
        film.layer.cornerCurve = .continuous
        film.clipsToBounds = true
        [film, markSpan, selectedSpan, startHandle, endHandle].forEach(scroll.addSubview)

        touch.minimumPressDuration = 0
        touch.delegate = self
        scroll.addGestureRecognizer(touch)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        scroll.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        for handle in [startHandle, endHandle] {
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handleMoved))
            press.minimumPressDuration = 0
            handle.addGestureRecognizer(press)
            handle.onNudge = { [weak self] seconds in self?.nudge(handle, by: seconds) }
        }
        model.frames.onNewFrames = { [weak self] in self?.refreshPictures() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Showing the model

    func show(_ new: Content) {
        let old = content
        content = new
        guard laidOutSize.width > 0 else { return }
        if new.visibleSeconds != old.visibleSeconds {
            layoutStrip()
            follow(animated: false)   // zooming keeps the time under the playhead
        } else {
            if (new.clips, new.selected, new.mark) != (old.clips, old.selected, old.mark) { layoutRanges() }
            follow(animated: true)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize, bounds.width > 0 else { return }
        laidOutSize = bounds.size
        isFollowing = true
        scroll.frame = bounds
        scroll.contentInset = UIEdgeInsets(top: 0, left: bounds.width / 2, bottom: 0, right: bounds.width / 2)
        isFollowing = false
        layoutStrip()
        follow(animated: false)
    }

    /// The finger, or the momentum it gave the strip, is in charge until the model is told to play or go elsewhere.
    private var fingerInCharge: Bool {
        guard pinchBase == nil else { return false }
        return isTouched || scroll.isDragging || (scroll.isDecelerating && model.isScrubbing)
    }

    /// Brings the model's time under the playhead: along with playback, or gliding to a new spot.
    private func follow(animated: Bool) {
        guard laidOutSize.width > 0, !fingerInCharge, grab == nil else { return }
        let target = offset(for: content.time)
        let distance = abs(scroll.contentOffset.x - target)
        if animated, !content.isPlaying, distance > 2, !UIAccessibility.isReduceMotionEnabled {
            guard glideTarget != target else { return }
            glideTarget = target
            scroll.setContentOffset(CGPoint(x: target, y: 0), animated: true)
        } else if distance > 0.01 || glideTarget != nil {
            glideTarget = nil
            isFollowing = true
            scroll.setContentOffset(CGPoint(x: target, y: 0), animated: false)
            isFollowing = false
        }
    }

    // MARK: Positions (content x 0 is the start of the video)

    private var pointsPerSecond: Double {
        CutStrip.pointsPerSecond(visible: content.visibleSeconds, width: laidOutSize.width)
    }

    private func x(_ time: Double) -> CGFloat { time * pointsPerSecond }

    private func offset(for time: Double) -> CGFloat {
        CutStrip.offset(for: time, pointsPerSecond: pointsPerSecond, duration: model.duration) - laidOutSize.width / 2
    }

    private var timeUnderPlayhead: Double {
        CutStrip.time(forOffset: scroll.contentOffset.x + laidOutSize.width / 2,
                      pointsPerSecond: pointsPerSecond, duration: model.duration)
    }

    // MARK: Layout

    private func layoutStrip() {
        let size = CGSize(width: x(model.duration), height: laidOutSize.height)
        isFollowing = true
        scroll.contentSize = size
        isFollowing = false
        film.frame = CGRect(origin: .zero, size: size)
        tileSpan = CutStrip.tileSpan(pointsPerSecond: pointsPerSecond)
        tiles.values.forEach { $0.removeFromSuperlayer() }
        tiles.removeAll()
        layoutTiles()
        layoutRanges()
    }

    /// Tiles for what's on screen and half a screen on each side.
    private func layoutTiles() {
        let center = timeUnderPlayhead
        let near = CutStrip.tiles(around: center, visible: content.visibleSeconds, margin: content.visibleSeconds / 2,
                                  span: tileSpan, duration: model.duration)
        guard near.count != tiles.count || near.contains(where: { tiles[$0] == nil }) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, tile) in tiles where !near.contains(index) {
            tile.removeFromSuperlayer()
            tiles[index] = nil
        }
        for index in near where tiles[index] == nil {
            let left = x(Double(index) * tileSpan)
            let right = x(min(model.duration, Double(index + 1) * tileSpan))
            let tile = CALayer()
            tile.frame = CGRect(x: left, y: 0, width: max(1, right - left), height: laidOutSize.height)
            tile.contentsGravity = .resizeAspectFill
            tile.masksToBounds = true
            tile.contents = model.frames.image(near: middle(of: index))
            film.layer.addSublayer(tile)
            tiles[index] = tile
        }
        CATransaction.commit()
        if !model.missingFile { model.frames.want(near.map(middle), span: tileSpan, around: center) }
    }

    private func middle(of tile: Int) -> Double { min(model.duration, (Double(tile) + 0.5) * tileSpan) }

    private func refreshPictures() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, tile) in tiles { tile.contents = model.frames.image(near: middle(of: index)) }
        CATransaction.commit()
    }

    private func layoutRanges() {
        while clipSpans.count < content.clips.count {
            let span = StripSpan(fill: UIColor(Theme.accent).withAlphaComponent(0.22),
                                 line: UIColor(Theme.accent).withAlphaComponent(0.6), lineHeight: 2)
            scroll.insertSubview(span, aboveSubview: film)
            clipSpans.append(span)
        }
        for (i, span) in clipSpans.enumerated() { place(span, over: i < content.clips.count ? content.clips[i] : nil) }
        place(markSpan, over: content.mark)
        place(selectedSpan, over: content.selected)
        for handle in [startHandle, endHandle] {
            handle.isHidden = content.selected == nil
            guard let range = content.selected else { continue }
            let time = handle.edge == .start ? range.lowerBound : range.upperBound
            handle.place(at: x(time), height: laidOutSize.height)
            handle.accessibilityValue = TimeFormat.precise(time)
        }
    }

    private func place(_ span: StripSpan, over range: ClosedRange<Double>?) {
        span.isHidden = range == nil
        guard let range else { return }
        let left = x(range.lowerBound)
        span.frame = CGRect(x: left, y: 0, width: max(2, x(range.upperBound) - left), height: laidOutSize.height)
    }

    // MARK: Scrolling

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard laidOutSize.width > 0 else { return }
        if !isFollowing && fingerInCharge { model.scrub(to: timeUnderPlayhead) }
        layoutTiles()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        model.beginScrub()
        onScrolled()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { model.endScrub() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { model.endScrub() }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        glideTarget = nil
        follow(animated: false)
    }

    // MARK: Touches

    /// From the moment a finger lands, before it moves: playback stops and the strip holds still under it.
    @objc private func touched(_ touch: UILongPressGestureRecognizer) {
        switch touch.state {
        case .began:
            caughtMoving = glideTarget != nil || model.isScrubbing
            isTouched = true
            glideTarget = nil
            model.beginScrub()
            if caughtMoving { model.scrub(to: timeUnderPlayhead) }
        case .ended, .cancelled, .failed:
            isTouched = false
            if !scroll.isDragging && !scroll.isDecelerating { model.endScrub() }
            follow(animated: true)
        default:
            break
        }
    }

    /// Tap a spot to bring it to the playhead.
    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard !caughtMoving else { return }
        model.seek(CutStrip.time(forOffset: tap.location(in: scroll).x, pointsPerSecond: pointsPerSecond, duration: model.duration))
    }

    /// Pinch to see more or less of the video at once; the time under the playhead stays put.
    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        switch pinch.state {
        case .began:
            scroll.panGestureRecognizer.isEnabled = false   // ends a drag the first finger may have started
            pinchBase = content.visibleSeconds
        case .changed:
            guard let pinchBase, pinch.scale > 0 else { return }
            model.visibleSeconds = CutStrip.clampVisible(pinchBase / pinch.scale, duration: model.duration)
        default:
            pinchBase = nil
            scroll.panGestureRecognizer.isEnabled = true
        }
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture === touch
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is StripHandle)
    }

    // MARK: Trimming

    /// The strip holds still and the edge moves exactly as far as the finger, wherever on the handle it was picked up.
    @objc private func handleMoved(_ press: UILongPressGestureRecognizer) {
        guard let handle = press.view as? StripHandle else { return }
        let finger = press.location(in: self).x
        switch press.state {
        case .began:
            guard let range = content.selected, grab == nil else { return }
            grab = (finger, range)
            handle.isHeld = true
            if glideTarget != nil { follow(animated: false) }
            model.beginTrim(range)
        case .changed:
            guard let grab, handle.isHeld else { return }
            let range = trimmed(grab.range, handle.edge, by: (finger - grab.x) / pointsPerSecond)
            guard range != content.selected else { return }
            content.selected = range
            layoutRanges()
            model.trim(to: range, showing: handle.edge.time(in: range))
        default:
            guard let grab, handle.isHeld else { return }
            self.grab = nil
            handle.isHeld = false
            let range = press.state == .ended ? content.selected ?? grab.range : grab.range
            if range != grab.range { onTrimmed(range) }
            model.endTrim(showing: handle.edge.time(in: range))
        }
    }

    /// VoiceOver: swipe up or down on a handle.
    private func nudge(_ handle: StripHandle, by seconds: Double) {
        guard let range = content.selected else { return }
        onTrimmed(trimmed(range, handle.edge, by: seconds))
    }

    private func trimmed(_ range: ClosedRange<Double>, _ edge: StripHandle.Edge, by seconds: Double) -> ClosedRange<Double> {
        switch edge {
        case .start: CutSession.trimStart(range, to: range.lowerBound + seconds)
        case .end: CutSession.trimEnd(range, to: range.upperBound + seconds, duration: model.duration)
        }
    }
}

/// A tinted stretch of the strip with a line along its top and bottom.
private final class StripSpan: UIView {
    private let lines = [UIView(), UIView()]
    private let lineHeight: CGFloat

    init(fill: UIColor, line: UIColor, lineHeight: CGFloat) {
        self.lineHeight = lineHeight
        super.init(frame: .zero)
        backgroundColor = fill
        isUserInteractionEnabled = false
        for view in lines {
            view.backgroundColor = line
            addSubview(view)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        lines[0].frame = CGRect(x: 0, y: 0, width: bounds.width, height: lineHeight)
        lines[1].frame = CGRect(x: 0, y: bounds.height - lineHeight, width: bounds.width, height: lineHeight)
    }
}

/// A trim handle. It sits just outside the clip, like in Photos, so its inner side is the exact cut and the playhead
/// stays clear. 44 points wide to touch.
private final class StripHandle: UIView {
    enum Edge {
        case start, end

        func time(in range: ClosedRange<Double>) -> Double { self == .start ? range.lowerBound : range.upperBound }
    }

    let edge: Edge
    /// VoiceOver asks to move the edge by this many seconds.
    var onNudge: (Double) -> Void = { _ in }
    var isHeld = false {
        didSet { bar.backgroundColor = isHeld ? .white : UIColor(Theme.accent) }
    }

    private static let hitWidth: CGFloat = 44, barWidth: CGFloat = 16
    /// How far the touch area reaches into the clip.
    private static let overlap: CGFloat = 8
    private let bar = UIView()
    private let chevron: UIImageView

    init(edge: Edge) {
        self.edge = edge
        let weight = UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
        chevron = UIImageView(image: UIImage(systemName: edge == .start ? "chevron.left" : "chevron.right", withConfiguration: weight))
        super.init(frame: .zero)
        bar.backgroundColor = UIColor(Theme.accent)
        bar.layer.cornerRadius = 5
        bar.layer.cornerCurve = .continuous
        bar.layer.maskedCorners = edge == .start ? [.layerMinXMinYCorner, .layerMinXMaxYCorner]
                                                 : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        bar.isUserInteractionEnabled = false
        chevron.tintColor = UIColor(Theme.onAccent)
        chevron.contentMode = .center
        bar.addSubview(chevron)
        addSubview(bar)
        isAccessibilityElement = true
        accessibilityLabel = edge == .start ? "Clip start" : "Clip end"
        accessibilityTraits = .adjustable
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    /// Puts the inner side of the bar at `x`.
    func place(at x: CGFloat, height: CGFloat) {
        let left = edge == .start ? x + Self.overlap - Self.hitWidth : x - Self.overlap
        frame = CGRect(x: left, y: 0, width: Self.hitWidth, height: height)
        bar.frame = CGRect(x: edge == .start ? Self.hitWidth - Self.overlap - Self.barWidth : Self.overlap, y: 0,
                           width: Self.barWidth, height: height)
        chevron.frame = bar.bounds
    }

    override func accessibilityIncrement() { onNudge(0.1) }
    override func accessibilityDecrement() { onNudge(-0.1) }
}
