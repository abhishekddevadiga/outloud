import AppKit
import OutloudCore
import SwiftUI

/// Grows out of the notch while you dictate. On screens without a notch it drops from the top edge.
@MainActor
final class Indicator: ObservableObject {
    enum Phase: Equatable { case hidden, listening, working, done, message(String) }
    enum Mode { case dictation, handsFree, edit }

    /// Leaves room around the island for its glow.
    static let panelSize = CGSize(width: 580, height: 300)

    @Published private(set) var phase = Phase.hidden
    @Published var mode = Mode.dictation
    /// What has been said so far, as far as is known.
    @Published var caption = ""
    /// Shown instead of the hint.
    @Published var notice: String?
    /// Size of the screen's notch. Its height is 0 if there is none.
    @Published private(set) var notch = CGSize(width: 180, height: 0)
    private(set) var startDate = Date()
    let motion = WaveMotion()

    private lazy var panel: NSPanel = {
        // Non-activating, so the user's text field keeps the cursor.
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.panelSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3) // over the menu bar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: IndicatorView(indicator: self))
        return panel
    }()
    private var nextStep: Task<Void, Never>?

    func show(_ phase: Phase) {
        nextStep?.cancel()
        if phase == .listening {
            motion.reset()
            mode = .dictation
            caption = ""
            notice = nil
            startDate = Date()
        }
        motion.isWorking = phase == .working
        if phase != .hidden, phase == .listening || !panel.isVisible { placePanel() }
        self.phase = phase

        switch phase {
        case .hidden: after(0.5) { $0.panel.orderOut(nil) } // once it has shrunk back into the notch
        case .done: after(0.8) { $0.show(.hidden) }
        case .message: after(3.5) { $0.show(.hidden) }
        case .listening, .working: break
        }
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor (Indicator) -> Void) {
        nextStep = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if let self, !Task.isCancelled { action(self) }
        }
    }

    /// Puts the panel at the top of the screen the user is typing on.
    private func placePanel() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            notch = CGSize(width: 180, height: 0)
        }
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - Self.panelSize.width / 2, y: screen.frame.maxY - Self.panelSize.height))
        panel.orderFrontRegardless()
        panel.contentView?.layoutSubtreeIfNeeded() // draws the closed state, so there is something to grow from
    }
}

struct IndicatorView: View {
    @ObservedObject var indicator: Indicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOpen: Bool { indicator.phase != .hidden }
    private var hasWaves: Bool { indicator.phase == .listening || indicator.phase == .working }
    /// The part of the island beside the notch.
    private var topHeight: CGFloat { indicator.notch.height > 0 ? indicator.notch.height : 26 }

    private var hint: String? {
        guard indicator.phase == .listening else { return nil }
        if let notice = indicator.notice { return notice }
        switch indicator.mode {
        case .dictation: return nil
        case .handsFree: return "Tap fn when done"
        case .edit: return "Say what to change"
        }
    }

    // The words, up to five lines of them. Measured here because the island has to know how far to grow.
    private static let captionWidth: CGFloat = 380
    private static let captionFont = NSFont.systemFont(ofSize: 14, weight: .medium)
    private static let maxCaptionHeight: CGFloat = 88

    private var fullCaptionHeight: CGFloat {
        guard hasWaves, !indicator.caption.isEmpty else { return 0 }
        return ceil((indicator.caption as NSString).boundingRect(
            with: CGSize(width: Self.captionWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.captionFont]).height)
    }

    private var wavesHeight: CGFloat {
        if !indicator.caption.isEmpty { return 38 }
        return indicator.phase == .listening ? 60 : 46
    }

    private var size: CGSize {
        let notch = indicator.notch
        if hasWaves, !indicator.caption.isEmpty {
            let captionHeight = min(fullCaptionHeight, Self.maxCaptionHeight)
            return CGSize(width: Self.captionWidth + 60, height: topHeight + wavesHeight + captionHeight + 16 + (hint == nil ? 0 : 22))
        }
        switch indicator.phase {
        case .hidden: return notch
        case .listening: return CGSize(width: max(notch.width + 130, 310), height: topHeight + (hint == nil ? 66 : 86))
        case .working: return CGSize(width: max(notch.width + 70, 250), height: topHeight + 52)
        case .done: return CGSize(width: max(notch.width + 40, 220), height: topHeight + 40)
        case .message: return CGSize(width: max(notch.width + 190, 380), height: topHeight + 56)
        }
    }

    private var colors: [Color] {
        switch indicator.phase {
        case .done: return [.green, .mint, .green, .teal]
        case .message: return [.orange, .yellow, .orange, .red]
        default:
            return indicator.mode == .edit
                ? [Color(red: 1, green: 0.62, blue: 0.1), Color(red: 1, green: 0.25, blue: 0.4),
                   Color(red: 1, green: 0.8, blue: 0.25), Color(red: 0.9, green: 0.2, blue: 0.8)]
                : [Color(red: 0.1, green: 0.85, blue: 1), Color(red: 0.55, green: 0.3, blue: 1),
                   Color(red: 0.15, green: 0.45, blue: 1), Color(red: 1, green: 0.25, blue: 0.65)]
        }
    }

    var body: some View {
        let shape = IslandShape(topRadius: isOpen ? 10 : 0, bottomRadius: isOpen ? 26 : 10)
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(shape.fill(.black))
            .clipShape(shape)
            .background(glow(shape))
            .animation(spring, value: indicator.phase)
            .animation(spring, value: indicator.mode)
            .animation(spring, value: size)
            .frame(width: Indicator.panelSize.width, height: Indicator.panelSize.height, alignment: .top)
            .ignoresSafeArea()
    }

    private var spring: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.68)
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack {
                if indicator.phase == .listening {
                    Circle().fill(.red).frame(width: 7, height: 7)
                    Spacer()
                    Text(indicator.startDate, style: .timer).monospacedDigit().opacity(0.7)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 24)
            .frame(height: topHeight)

            if hasWaves {
                WavesView(motion: indicator.motion, colors: colors)
                    .padding(.horizontal, 18)
                    .frame(height: wavesHeight)
                    .transition(.opacity)
                    .accessibilityLabel(indicator.phase == .listening ? "Outloud is listening" : "Outloud is writing")
            }
            if hasWaves, !indicator.caption.isEmpty {
                let overflows = fullCaptionHeight > Self.maxCaptionHeight
                Text(indicator.caption)
                    .font(.system(size: 14, weight: .medium)) // same as captionFont
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: Self.captionWidth, height: min(fullCaptionHeight, Self.maxCaptionHeight),
                           alignment: overflows ? .bottomLeading : .topLeading)
                    .clipped()
                    .mask(LinearGradient(colors: [.white.opacity(overflows ? 0 : 1), .white], startPoint: .top,
                                         endPoint: UnitPoint(x: 0.5, y: 0.45)))
                    .opacity(indicator.phase == .working ? 0.55 : 1)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
            if let hint {
                Text(hint)
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.8)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
            if indicator.phase == .done {
                TickView().padding(.top, 6).transition(.opacity).accessibilityLabel("Done")
            }
            if case .message(let text) = indicator.phase {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.yellow)
                    Text(text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 28)
                .frame(maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
    }

    /// Light around the island that swells with the voice.
    private func glow(_ shape: IslandShape) -> some View {
        TimelineView(.animation(minimumInterval: nil, paused: !hasWaves || reduceMotion)) { timeline in
            let frame = indicator.motion.advance(to: timeline.date.timeIntervalSinceReferenceDate)
            shape
                .fill(AngularGradient(colors: colors + [colors[0]], center: .center, angle: .radians(frame.time)))
                .blur(radius: 10 + 12 * frame.level)
                .opacity(isOpen ? 0.35 + 0.6 * frame.level : 0)
        }
    }
}

private struct WavesView: View {
    let motion: WaveMotion
    let colors: [Color]

    var body: some View {
        TimelineView(.animation) { timeline in
            let frame = motion.advance(to: timeline.date.timeIntervalSinceReferenceDate)
            Canvas { context, size in
                Self.draw(frame, colors: colors, in: &context, size: size)
            }
        }
    }

    private static func draw(_ frame: WaveMotion.Frame, colors: [Color], in context: inout GraphicsContext, size: CGSize) {
        context.blendMode = .plusLighter // where ribbons cross, they get brighter
        var soft = context
        soft.addFilter(.blur(radius: 5))
        let left = CGPoint(x: 0, y: size.height / 2), right = CGPoint(x: size.width, y: size.height / 2)
        for (ribbon, color) in colors.enumerated() {
            let path = ribbonPath(frame, ribbon: ribbon, size: size)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [color.opacity(0), color, color.opacity(0)]), startPoint: left, endPoint: right)
            soft.opacity = 0.55
            soft.fill(path, with: shading)
            context.opacity = 0.5
            context.fill(path, with: shading)
        }
        context.opacity = 1
        let core = linePath(frame, ribbon: 0, scale: 0.6, size: size)
        let white = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [.white.opacity(0), .white.opacity(0.9), .white.opacity(0)]), startPoint: left, endPoint: right)
        context.stroke(core, with: white, lineWidth: 1.5)
    }

    private static func points(_ frame: WaveMotion.Frame, ribbon: Int, scale: Double, size: CGSize) -> [CGPoint] {
        let count = 60
        return (0...count).map { index in
            let x = Double(index) / Double(count)
            let y = 0.5 - 0.5 * scale * frame.offset(ribbon: ribbon, x: x)
            return CGPoint(x: x * size.width, y: y * size.height)
        }
    }

    private static func linePath(_ frame: WaveMotion.Frame, ribbon: Int, scale: Double, size: CGSize) -> Path {
        var path = Path()
        path.addLines(points(frame, ribbon: ribbon, scale: scale, size: size))
        return path
    }

    private static func ribbonPath(_ frame: WaveMotion.Frame, ribbon: Int, size: CGSize) -> Path {
        var path = Path()
        let upper = points(frame, ribbon: ribbon, scale: 1, size: size)
        let lower = points(frame, ribbon: ribbon, scale: -0.2, size: size)
        path.addLines(upper + lower.reversed())
        path.closeSubpath()
        return path
    }
}

/// A tick that draws itself.
private struct TickView: View {
    @State private var progress: CGFloat = 0

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 2, y: 11))
            path.addLine(to: CGPoint(x: 9, y: 18))
            path.addLine(to: CGPoint(x: 24, y: 2))
        }
        .trim(from: 0, to: progress)
        .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        .frame(width: 26, height: 20)
        .onAppear { withAnimation(.easeOut(duration: 0.25).delay(0.08)) { progress = 1 } }
    }
}

/// The notch's outline: the top flares out into the screen edge, the bottom corners are round.
struct IslandShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = max(min(topRadius, rect.height / 2), 0)
        let bottom = max(min(bottomRadius, rect.height - top, rect.width / 2 - top), 0)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + top, y: rect.minY + top), control: CGPoint(x: rect.minX + top, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY), control: CGPoint(x: rect.minX + top, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom), control: CGPoint(x: rect.maxX - top, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - top, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
