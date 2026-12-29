import Combine
import DongslideCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var controller: SlideController
    enum Tab: String, CaseIterable {
        case edges = "Bords"
        case options = "Options"
    }

    @State var tab = Tab.edges
    /// Le bord dont on règle la sensibilité.
    @State private var sensitivityEdge = TrackpadEdge.left
    @State private var hasAccessibility = PointerLock.hasAccessibility

    private let refresh = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 14) {
            header
            TrackpadPreview(settings: settings, controller: controller)
            if settings.enabled, isWaitingForFirstTouch {
                Button("Ton doigt ne s'affiche pas ? Autoriser la lecture") { InputMonitoring.request() }
                    .buttonStyle(ChromeButtonStyle())
            }
            ChromePicker(options: Tab.allCases, title: \.rawValue, selection: $tab)
            // Même hauteur pour les deux onglets, pour que la fenêtre ne saute pas.
            VStack(spacing: 14) {
                switch tab {
                case .edges: edgeCards
                case .options: optionCards
                }
            }
            .frame(minHeight: 362, alignment: .top)
        }
        .toggleStyle(ChromeToggleStyle())
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Chrome.ink)
        .padding(.horizontal, 22)
        .padding(.top, 34)
        .padding(.bottom, 22)
        .frame(width: 460)
        .background(Chrome.backdrop)
        .preferredColorScheme(.light)
        .onReceive(refresh) { _ in
            hasAccessibility = PointerLock.hasAccessibility
            settings.refreshLaunchAtLogin()
        }
    }

    @ViewBuilder private var edgeCards: some View {
        ChromeCard {
            ActionPicker(title: TrackpadEdge.left.title, selection: $settings.leftAction)
            ActionPicker(title: TrackpadEdge.right.title, selection: $settings.rightAction)
            ActionPicker(title: TrackpadEdge.top.title, selection: $settings.topAction)
            ActionPicker(title: TrackpadEdge.bottom.title, selection: $settings.bottomAction)
        }
        ChromeCard {
            ChromeSlider(
                title: "Sensibilité", caption: "× " + settings[sensitivity: sensitivityEdge].formatted(.number.precision(.fractionLength(1))),
                value: $settings[sensitivity: sensitivityEdge], range: Settings.sensitivityRange
            ) {
                ChromePicker(options: TrackpadEdge.allCases, title: \.title, selection: $sensitivityEdge)
            }
            ChromeSlider(
                title: "Largeur des bords", caption: "\(Int((settings.edgeWidth * 100).rounded())) %",
                value: $settings.edgeWidth, range: Settings.edgeWidthRange)
        }
    }

    @ViewBuilder private var optionCards: some View {
        ChromeCard {
            Toggle("Jauge à l'écran", isOn: $settings.showGauge)
            Toggle("Petite vibration du trackpad", isOn: $settings.haptics)
            Toggle("Ouvrir au démarrage du Mac", isOn: Binding(
                get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }))
            if let error = settings.launchAtLoginError {
                Text(error).font(.system(size: 11, design: .rounded)).foregroundStyle(Chrome.softInk)
            }
            pointerRow
        }
        ChromeCard {
            Toggle("Lancer un contenu en pause", isOn: $settings.launchesPaused)
            ChromeSlider(
                title: "Distance avant de lancer",
                caption: "≈ " + settings.launchDistance.formatted(.number.precision(.fractionLength(0...1))) + " cm",
                value: Binding(
                    get: { settings.launchDistance },
                    // Au demi-centimètre : plus précis n'aurait pas de sens avec un doigt.
                    set: { settings.launchDistance = ($0 * 2).rounded() / 2 }),
                range: Settings.launchDistanceRange)
                .disabled(!settings.launchesPaused)
                .opacity(settings.launchesPaused ? 1 : 0.45)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("dongslide").font(.system(size: 26, weight: .heavy, design: .rounded))
                Text(status).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(Chrome.softInk)
            }
            Spacer()
            Toggle("Activer dongslide", isOn: $settings.enabled).fixedSize()
        }
    }

    private var isWaitingForFirstTouch: Bool {
        if case .running = controller.trackpadStatus { return !controller.hasReceivedTouches }
        return false
    }

    private var status: String {
        switch controller.trackpadStatus {
        case .unsupported: "Cette version de macOS n'est pas compatible"
        case .noTrackpad: "Aucun trackpad trouvé"
        case .stopped: "À l'arrêt"
        case .running:
            !settings.enabled ? "En pause"
                : controller.hasReceivedTouches ? "Glisse un doigt sur un bord" : "Pose un doigt sur le trackpad"
        }
    }

    private var pointerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Blocage renforcé du pointeur")
                Text(hasAccessibility
                    ? "Autorisé dans Accessibilité"
                    : "Facultatif, si le pointeur bouge pendant le geste")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Chrome.softInk)
            }
            Spacer(minLength: 12)
            if hasAccessibility {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Chrome.fill)
            } else {
                Button("Autoriser") { PointerLock.requestAccessibility() }.buttonStyle(ChromeButtonStyle())
            }
        }
    }
}

extension TrackpadEdge {
    var title: String {
        switch self {
        case .left: "Gauche"
        case .right: "Droite"
        case .top: "Haut"
        case .bottom: "Bas"
        }
    }
}

/// Dessin du trackpad : les bords actifs et les doigts en direct.
private struct TrackpadPreview: View {
    @ObservedObject var settings: Settings
    @ObservedObject var controller: SlideController

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Chrome.metal)
                VStack(spacing: 0) {
                    zone(.top).frame(height: size.width * settings.edgeWidth)
                    Spacer(minLength: 0)
                    zone(.bottom).frame(height: size.width * settings.edgeWidth)
                }
                HStack(spacing: 0) {
                    zone(.left).frame(width: size.width * settings.edgeWidth)
                    Spacer(minLength: 0)
                    zone(.right).frame(width: size.width * settings.edgeWidth)
                }
                HStack {
                    label(settings.leftAction)
                    Spacer()
                    label(settings.rightAction)
                }
                .padding(.horizontal, size.width * settings.edgeWidth + 12)
                VStack {
                    label(settings.topAction)
                    Spacer()
                    label(settings.bottomAction)
                }
                .padding(.vertical, size.width * settings.edgeWidth + 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Chrome.rim, lineWidth: 2))
            .overlay {
                ForEach(controller.touches, id: \.id) { touch in
                    Circle().fill(Chrome.fill)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .frame(width: 26, height: 26)
                        .position(x: touch.x * size.width, y: (1 - touch.y) * size.height)
                }
            }
            .shadow(color: Chrome.shadow, radius: 12, y: 6)
        }
        .frame(width: 244, height: 150)
        .opacity(settings.enabled ? 1 : 0.55)
        .accessibilityElement()
        .accessibilityLabel("Aperçu du trackpad")
    }

    private func zone(_ edge: TrackpadEdge) -> some View {
        Rectangle().fill(Chrome.fill)
            .opacity(settings.action(for: edge) == .none ? 0.08 : controller.activeEdge == edge ? 1 : 0.55)
    }

    private func label(_ action: SlideAction) -> some View {
        Image(systemName: action.symbol(for: 1))
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(Chrome.ink)
            .opacity(action == .none ? 0.35 : 1)
    }
}
