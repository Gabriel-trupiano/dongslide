import DongslideCore
import Foundation
import ServiceManagement

enum SlideAction: String, CaseIterable, Identifiable {
    case brightness, volume, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brightness: "Luminosité"
        case .volume: "Volume"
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
        case .none: "circle.slash"
        }
    }
}

final class Settings: ObservableObject {
    static let edgeWidthRange = 0.03...0.15
    static let sensitivityRange = 0.4...2.5

    @Published var enabled: Bool { didSet { store.set(enabled, forKey: "enabled") } }
    @Published var leftAction: SlideAction { didSet { store.set(leftAction.rawValue, forKey: "leftAction") } }
    @Published var rightAction: SlideAction { didSet { store.set(rightAction.rawValue, forKey: "rightAction") } }
    @Published var edgeWidth: Double { didSet { store.set(edgeWidth, forKey: "edgeWidth") } }
    @Published var sensitivity: Double { didSet { store.set(sensitivity, forKey: "sensitivity") } }
    @Published var haptics: Bool { didSet { store.set(haptics, forKey: "haptics") } }
    @Published var showGauge: Bool { didSet { store.set(showGauge, forKey: "showGauge") } }
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginError: String?

    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [
            "enabled": true, "edgeWidth": 0.06, "sensitivity": 1.0, "haptics": true, "showGauge": true,
        ])
        enabled = store.bool(forKey: "enabled")
        leftAction = SlideAction(rawValue: store.string(forKey: "leftAction") ?? "") ?? .brightness
        rightAction = SlideAction(rawValue: store.string(forKey: "rightAction") ?? "") ?? .volume
        edgeWidth = store.double(forKey: "edgeWidth").clamped(to: Self.edgeWidthRange)
        sensitivity = store.double(forKey: "sensitivity").clamped(to: Self.sensitivityRange)
        haptics = store.bool(forKey: "haptics")
        showGauge = store.bool(forKey: "showGauge")
        refreshLaunchAtLogin()
    }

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
        edge == .left ? leftAction : rightAction
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
