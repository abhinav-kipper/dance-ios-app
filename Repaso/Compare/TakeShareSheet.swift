import SwiftUI
import RepasoCore

/// Shares a take: a side-by-side video with the class (made here, with a progress bar), upright for phones or
/// with both whole videos, or the take as recorded. The system share sheet then offers Save Video (to Photos),
/// AirDrop, Messages and so on.
struct TakeShareSheet: View {
    enum Kind: String, Identifiable {
        case forPhones, wholeVideos, takeOnly
        var id: String { rawValue }

        var layout: SideBySideExport.Layout? {
            switch self {
            case .forPhones: .phone
            case .wholeVideos: .whole
            case .takeOnly: nil
            }
        }

        var title: String {
            switch self {
            case .forPhones: "Side by side for phones"
            case .wholeVideos: "Side by side, whole videos"
            case .takeOnly: "Your take"
            }
        }

        var symbol: String {
            switch self {
            case .forPhones: "rectangle.portrait.split.2x1"
            case .wholeVideos: "rectangle.split.2x1"
            case .takeOnly: "person.crop.rectangle"
            }
        }
    }

    let kind: Kind
    let model: CompareModel
    @Environment(\.dismiss) private var dismiss
    @State private var progress = 0.0
    @State private var file: URL?
    @State private var failure: String?
    @State private var attempt = 0
    /// For phones: your framing of each side, chosen before the video is made.
    @State private var framed = false
    @State private var teacherFraming = SideBySideExport.Framing.auto
    @State private var takeFraming = SideBySideExport.Framing.auto

    var body: some View {
        Group {
            if kind == .forPhones, !framed {
                PhoneFramingView(model: model, teacherFraming: $teacherFraming, takeFraming: $takeFraming) {
                    framed = true
                }
            } else {
                making
            }
        }
        .repasoSheet(detents: kind == .forPhones ? [.large] : [.medium])
        .task(id: "\(attempt)-\(framed)") { await make() }
        .sheet(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil; dismiss() } })) {
            if let file {
                ActivityView(items: [file]) { dismiss() }
                    .presentationDetents([.medium, .large])
            }
        }
    }

    /// The video being made, then ready to share.
    private var making: some View {
        VStack(spacing: 18) {
            Image(systemName: kind.symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 120, height: 80)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .padding(.top, 28)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text(kind.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text("\(model.clip.name) · \(TimeFormat.duration(model.take.duration))")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            if let failure {
                Text(failure)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.rose)
                PrimarySheetButton(title: "Try again") {
                    self.failure = nil
                    attempt += 1
                }
            } else {
                VStack(spacing: 10) {
                    Text(file == nil ? "Making the video \(Int(progress * 100))%" : "Ready to share")
                        .font(Theme.mono(15))
                        .foregroundStyle(Theme.textSecondary)
                        .contentTransition(.numericText())
                    Capsule()
                        .fill(.white.opacity(0.15))
                        .frame(height: 4)
                        .overlay(alignment: .leading) {
                            GeometryReader { geo in
                                Capsule().fill(Theme.accent).frame(width: geo.size.width * progress)
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: progress)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 24)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.gutter)
    }

    private func make() async {
        if kind == .forPhones, !framed { return }
        let takeURL = model.takeURL
        guard FileManager.default.fileExists(atPath: takeURL.path) else {
            failure = "The take's video is missing"
            return
        }
        ShareSheet.clearExports()
        let dir = ShareSheet.exportsDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            switch kind.layout {
            case nil:
                // As recorded: the way others see you, whatever the mirror is set to in Compare.
                let name = String(ClipExport.fileName(for: "\(model.clip.name) take").dropLast(4)) + ".mov"
                let destination = dir.appendingPathComponent(name)
                try FileManager.default.copyItem(at: takeURL, to: destination)
                progress = 1
                file = destination
            case let layout?:
                guard let teacherURL = model.teacherURL, FileManager.default.fileExists(atPath: teacherURL.path) else {
                    failure = "The class video is missing"
                    return
                }
                let destination = dir.appendingPathComponent(SideBySideExport.fileName(for: model.clip.name))
                let take = model.take
                let (timeline, duration) = (model.timeline, take.duration)
                let (mirrorTake, mirrorTeacher) = (take.mirrorTake, take.mirrorTeacher)
                let (teacherFraming, takeFraming) = (teacherFraming, takeFraming)
                let (updates, sink) = AsyncStream.makeStream(of: Double.self)
                let job = Task.detached(priority: .userInitiated) {
                    defer { sink.finish() }
                    try await SideBySideExporter.export(take: takeURL, teacher: teacherURL, timeline: timeline,
                                                        takeDuration: duration, layout: layout, mirrorTake: mirrorTake,
                                                        mirrorTeacher: mirrorTeacher, teacherFraming: teacherFraming,
                                                        takeFraming: takeFraming, to: destination) { sink.yield($0) }
                }
                try await withTaskCancellationHandler {
                    for await value in updates { progress = value }
                    try await job.value
                } onCancel: {
                    job.cancel()
                }
                progress = 1
                file = destination
            }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { failure = "Couldn't make the video" }
        }
    }
}
