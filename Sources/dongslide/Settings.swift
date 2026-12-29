import DongslideCore
import Foundation
import ServiceManagement

enum SlideAction: String, CaseIterable, Identifiable {
    case brightness, volume, keyboard, playback, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brightness: "Écran"
        case .volume: "Volume"
        case .keyboard: "Touches"
        case .playback: "Lecture"
        case .none: "Rien"
        }
    }

    func symbol(for level: Float) -> String {
        switch self {
        case .brightness: level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            level <= 0 ? "speaker.slash.fill"
                : level < 0.34 ? "speaker.wave.1.fill"
                : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        case .keyboard: level < 0.5 ? "light.min" : "light.max"
        case .playback: "playpause.fill"
        case .none: "circle.slash"
        }
    }
}

final class Settings: ObservableObject {
    /// En centimètres.
    static let launchDistanceRange = 1.0...6.0
    static let edgeWidthRange = 0.03...0.15
    static let sensitivityRange = 0.4...4.0

    @Published var enabled: Bool { didSet { store.set(enabled, forKey: "enabled") } }
    @Published var leftAction: SlideAction { didSet { store.set(leftAction.rawValue, forKey: "leftAction") } }
    @Published var rightAction: SlideAction { didSet { store.set(rightAction.rawValue, forKey: "rightAction") } }
    @Published var topAction: SlideAction { didSet { store.set(topAction.rawValue, forKey: "topAction") } }
    @Published var bottomAction: SlideAction { didSet { store.set(bottomAction.rawValue, forKey: "bottomAction") } }
    @Published var edgeWidth: Double { didSet { store.set(edgeWidth, forKey: "edgeWidth") } }
    @Published private var sensitivities: [TrackpadEdge: Double] = [:]
    @Published var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    @Published var showGauge: Bool { didSet { store.set(showGauge, forKey: "showGauge") } }
    /// Lancer un contenu en pause quand le doigt glisse assez loin.
    @Published var launchesPaused: Bool { didSet { store.set(launchesPaused, forKey: "launchesPaused") } }
    @Published var launchDistance: Double { didSet { store.set(launchDistance, forKey: "launchDistance") } }
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginError: String?

    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [
            "enabled": true, "edgeWidth": 0.06, "sensitivity": 1.0, "haptics": true, "showGauge": true,
            "launchesPaused": true, "launchDistance": 2.0,
        ])
        enabled = store.bool(forKey: "enabled")
        leftAction = SlideAction(rawValue: store.string(forKey: "leftAction") ?? "") ?? .brightness
        rightAction = SlideAction(rawValue: store.string(forKey: "rightAction") ?? "") ?? .volume
        topAction = SlideAction(rawValue: store.string(forKey: "topAction") ?? "") ?? .keyboard
        bottomAction = SlideAction(rawValue: store.string(forKey: "bottomAction") ?? "") ?? .playback
        edgeWidth = store.double(forKey: "edgeWidth").clamped(to: Self.edgeWidthRange)
        haptics = store.bool(forKey: "haptics")
        showGauge = store.bool(forKey: "showGauge")
        launchesPaused = store.bool(forKey: "launchesPaused")
        launchDistance = store.double(forKey: "launchDistance").clamped(to: Self.launchDistanceRange)
        for edge in TrackpadEdge.allCases {
            // Sans réglage propre au bord, on reprend la sensibilité unique des versions 1.0 et 1.1.
            let saved = store.object(forKey: Self.sensitivityKey(edge)) as? Double
            sensitivities[edge] = (saved ?? store.double(forKey: "sensitivity")).clamped(to: Self.sensitivityRange)
        }
        refreshLaunchAtLogin()
    }

    subscript(sensitivity edge: TrackpadEdge) -> Double {
        get { sensitivities[edge] ?? 1 }
        set {
            sensitivities[edge] = newValue
            store.set(newValue, forKey: Self.sensitivityKey(edge))
        }
    }

    private static func sensitivityKey(_ edge: TrackpadEdge) -> String { "sensitivity.\(edge.rawValue)" }

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        launchAtLoginError = nil
        do {
            if on {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    launchAtLoginError = "À autoriser dans Réglages Système › Général › Ouverture."
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = "macOS a refusé : place d'abord l'app dans Applications."
        }
        refreshLaunchAtLogin()
    }

    func action(for edge: TrackpadEdge) -> SlideAction {
        switch edge {
        case .left: leftAction
        case .right: rightAction
        case .top: topAction
        case .bottom: bottomAction
        }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
