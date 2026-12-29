import AppKit
import DongslideCore
import SwiftUI

/// La jauge qui apparaît au bord de l'écran, du côté où glisse le doigt.
final class GaugePresenter {
    private final class Model: ObservableObject {
        @Published var symbol = "sun.max.fill"
        @Published var level: Float?
        @Published var text: String?
        @Published var detail: String?
        @Published var horizontal = false
        @Published var visible = false
    }

    private static let length: CGFloat = 310
    private static let thickness: CGFloat = 104
    private let model = Model()
    private lazy var panel = makePanel()
    private var pendingHide: DispatchWorkItem?

    /// `text` remplace le pourcentage, par exemple par une durée. `detail` s'affiche au-dessus d'une jauge horizontale.
    func show(_ action: SlideAction, level: Float, text: String? = nil, detail: String? = nil, edge: TrackpadEdge) {
        present(symbol: action.symbol(for: level), level: level, text: text, detail: detail, edge: edge)
    }

    /// Prévient que cette sortie audio ou cet écran ne se règle pas.
    func showUnavailable(_ action: SlideAction, edge: TrackpadEdge) {
        present(symbol: action == .volume ? "speaker.slash.fill" : action.symbol(for: 0), level: nil, text: nil, detail: nil, edge: edge)
        hideSoon()
    }

    func hideSoon() {
        guard model.visible else { return }
        pendingHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(.easeOut(duration: 0.25)) { self.model.visible = false }
            let close = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
            self.pendingHide = close
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: close)
        }
        pendingHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    private func present(symbol: String, level: Float?, text: String?, detail: String?, edge: TrackpadEdge) {
        pendingHide?.cancel()
        pendingHide = nil
        if model.symbol != symbol { model.symbol = symbol }
        model.level = level
        model.text = text
        model.detail = detail
        guard !model.visible || model.horizontal != edge.isHorizontal else { return }
        model.horizontal = edge.isHorizontal
        if let frame = NSScreen.underPointer?.visibleFrame {
            let size = edge.isHorizontal
                ? NSSize(width: Self.length, height: Self.thickness) : NSSize(width: Self.thickness, height: Self.length)
            let origin = switch edge {
            case .left: NSPoint(x: frame.minX, y: frame.midY - size.height / 2)
            case .right: NSPoint(x: frame.maxX - size.width, y: frame.midY - size.height / 2)
            case .top: NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height)
            case .bottom: NSPoint(x: frame.midX - size.width / 2, y: frame.minY)
            }
            panel.setFrame(NSRect(origin: origin, size: size), display: false)
        }
        panel.orderFrontRegardless()
        withAnimation(.spring(duration: 0.28)) { model.visible = true }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.thickness, height: Self.length),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: Host(model: model))
        return panel
    }

    private struct Host: View {
        @ObservedObject var model: Model

        var body: some View {
            GaugeView(symbol: model.symbol, level: model.level, text: model.text, detail: model.detail, horizontal: model.horizontal)
                .scaleEffect(model.visible ? 1 : 0.85)
                .opacity(model.visible ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct GaugeView: View {
    let symbol: String
    let level: Float?
    var text: String?
    var detail: String?
    var horizontal = false

    private let trackLength: CGFloat = 150
    private let trackThickness: CGFloat = 14

    var body: some View {
        content
            .foregroundStyle(Chrome.ink)
            .background(Capsule().fill(Chrome.metal))
            .overlay(Capsule().strokeBorder(Chrome.rim, lineWidth: 1.5))
            .shadow(color: Chrome.shadow, radius: 12, y: 5)
    }

    @ViewBuilder private var content: some View {
        if horizontal {
            HStack(spacing: 10) {
                icon.frame(width: 22)
                VStack(spacing: 4) {
                    if let detail {
                        Text(detail).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1)
                            .frame(maxWidth: trackLength)
                    }
                    track
                }
                caption.frame(minWidth: 24)
            }
            .padding(.horizontal, 16)
            .frame(height: detail == nil ? 44 : 54)
        } else {
            VStack(spacing: 10) {
                caption
                track
                icon.frame(height: 20)
            }
            .padding(.vertical, 14)
            .frame(width: 52)
        }
    }

    private var caption: some View {
        Text(text ?? level.map { "\(Int(($0 * 100).rounded()))" } ?? "–")
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .monospacedDigit()
            .fixedSize()
    }

    private var icon: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
    }

    private var track: some View {
        let filled = max(trackThickness, trackLength * CGFloat(level ?? 0))
        return ZStack(alignment: horizontal ? .leading : .bottom) {
            Capsule().fill(Chrome.groove)
            Capsule().fill(Chrome.fill)
                .frame(width: horizontal ? filled : nil, height: horizontal ? nil : filled)
                .opacity(level == nil ? 0 : 1)
        }
        .frame(width: horizontal ? trackLength : trackThickness, height: horizontal ? trackThickness : trackLength)
        .clipShape(Capsule())
    }
}
