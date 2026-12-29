import AppKit
import DongslideCore
import SwiftUI

/// La jauge qui apparaît au bord de l'écran, du côté où glisse le doigt.
final class GaugePresenter {
    private final class Model: ObservableObject {
        @Published var symbol = "sun.max.fill"
        @Published var level: Float?
        @Published var visible = false
    }

    private static let size = NSSize(width: 104, height: 268)
    private let model = Model()
    private lazy var panel = makePanel()
    private var pendingHide: DispatchWorkItem?

    func show(_ action: SlideAction, level: Float, edge: TrackpadEdge) {
        present(symbol: action.symbol(for: level), level: level, edge: edge)
    }

    /// Prévient que cette sortie audio ou cet écran ne se règle pas.
    func showUnavailable(_ action: SlideAction, edge: TrackpadEdge) {
        present(symbol: action == .volume ? "speaker.slash.fill" : "sun.min.fill", level: nil, edge: edge)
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

    private func present(symbol: String, level: Float?, edge: TrackpadEdge) {
        pendingHide?.cancel()
        pendingHide = nil
        if model.symbol != symbol { model.symbol = symbol }
        model.level = level
        guard !model.visible else { return }
        if let frame = NSScreen.underPointer?.visibleFrame {
            let x = edge == .left ? frame.minX : frame.maxX - Self.size.width
            panel.setFrame(NSRect(origin: NSPoint(x: x, y: frame.midY - Self.size.height / 2), size: Self.size), display: false)
        }
        panel.orderFrontRegardless()
        withAnimation(.spring(duration: 0.28)) { model.visible = true }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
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
            GaugeView(symbol: model.symbol, level: model.level)
                .scaleEffect(model.visible ? 1 : 0.85)
                .opacity(model.visible ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct GaugeView: View {
    let symbol: String
    let level: Float?

    private let trackHeight: CGFloat = 150

    var body: some View {
        VStack(spacing: 10) {
            Text(level.map { "\(Int(($0 * 100).rounded()))" } ?? "–")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
            ZStack(alignment: .bottom) {
                Capsule().fill(Chrome.groove)
                Capsule().fill(Chrome.fill)
                    .frame(height: max(14, trackHeight * CGFloat(level ?? 0)))
                    .opacity(level == nil ? 0 : 1)
            }
            .frame(width: 14, height: trackHeight)
            .clipShape(Capsule())
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .frame(height: 20)
        }
        .foregroundStyle(Chrome.ink)
        .padding(.vertical, 14)
        .frame(width: 52)
        .background(Capsule().fill(Chrome.metal))
        .overlay(Capsule().strokeBorder(Chrome.rim, lineWidth: 1.5))
        .shadow(color: Chrome.shadow, radius: 12, y: 5)
    }
}
