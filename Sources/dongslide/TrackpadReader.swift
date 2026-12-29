import CoreFoundation
import DongslideCore
import Foundation
import IOKit

/// Lit la position des doigts grâce au framework privé MultitouchSupport.
///
/// Apple ne documente pas ce framework : il est chargé à l'exécution, pour que l'app
/// affiche une erreur au lieu de planter s'il change dans une future version de macOS.
final class TrackpadReader {
    enum Status: Equatable {
        case stopped
        case running(trackpads: Int)
        case noTrackpad
        case unsupported
    }

    private typealias Device = UnsafeMutableRawPointer
    private typealias FrameCallback = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32

    private struct API {
        let createList: @convention(c) () -> Unmanaged<CFArray>?
        let register: @convention(c) (Device, FrameCallback) -> Void
        let unregister: @convention(c) (Device, FrameCallback) -> Void
        let start: @convention(c) (Device, Int32) -> Int32
        let stop: @convention(c) (Device) -> Int32
        let family: @convention(c) (Device, UnsafeMutablePointer<Int32>) -> Int32

        init?() {
            let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
            guard let handle = dlopen(path, RTLD_NOW),
                  let createList = dlsym(handle, "MTDeviceCreateList"),
                  let register = dlsym(handle, "MTRegisterContactFrameCallback"),
                  let unregister = dlsym(handle, "MTUnregisterContactFrameCallback"),
                  let start = dlsym(handle, "MTDeviceStart"),
                  let stop = dlsym(handle, "MTDeviceStop"),
                  let family = dlsym(handle, "MTDeviceGetFamilyID")
            else { return nil }
            self.createList = unsafeBitCast(createList, to: (@convention(c) () -> Unmanaged<CFArray>?).self)
            self.register = unsafeBitCast(register, to: (@convention(c) (Device, FrameCallback) -> Void).self)
            self.unregister = unsafeBitCast(unregister, to: (@convention(c) (Device, FrameCallback) -> Void).self)
            self.start = unsafeBitCast(start, to: (@convention(c) (Device, Int32) -> Int32).self)
            self.stop = unsafeBitCast(stop, to: (@convention(c) (Device) -> Int32).self)
            self.family = unsafeBitCast(family, to: (@convention(c) (Device, UnsafeMutablePointer<Int32>) -> Int32).self)
        }
    }

    /// Moteur de vibration du trackpad. Facultatif : sans lui, le reste de l'app marche.
    ///
    /// `NSHapticFeedbackManager` ne fait rien tant que l'app n'est pas au premier plan, d'où cet accès direct.
    private struct HapticAPI {
        let deviceID: @convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32
        let create: @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
        let open: @convention(c) (CFTypeRef) -> Int32
        let close: @convention(c) (CFTypeRef) -> Int32
        let actuate: @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

        init?() {
            let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
            guard let handle = dlopen(path, RTLD_NOW),
                  let deviceID = dlsym(handle, "MTDeviceGetDeviceID"),
                  let create = dlsym(handle, "MTActuatorCreateFromDeviceID"),
                  let open = dlsym(handle, "MTActuatorOpen"),
                  let close = dlsym(handle, "MTActuatorClose"),
                  let actuate = dlsym(handle, "MTActuatorActuate")
            else { return nil }
            self.deviceID = unsafeBitCast(deviceID, to: (@convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32).self)
            self.create = unsafeBitCast(create, to: (@convention(c) (UInt64) -> Unmanaged<CFTypeRef>?).self)
            self.open = unsafeBitCast(open, to: (@convention(c) (CFTypeRef) -> Int32).self)
            self.close = unsafeBitCast(close, to: (@convention(c) (CFTypeRef) -> Int32).self)
            self.actuate = unsafeBitCast(actuate, to: (@convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32).self)
        }
    }

    enum Vibration: Int32 {
        case medium = 4
        case strong = 6
    }

    /// Emplacement des champs utiles dans la structure de 96 octets décrivant un doigt.
    private enum Layout {
        static let stride = 96
        static let identifier = 16
        static let state = 20
        static let x = 32
        static let y = 36
        /// États « le doigt vient de toucher » et « le doigt touche ».
        static let touchingStates: ClosedRange<Int32> = 3...4
    }

    /// Les Magic Mouse sont aussi des surfaces tactiles : on les ignore.
    private static let mouseFamilies: Set<Int32> = [112, 113]

    /// Le rappel C ne peut rien capturer, d'où cette référence partagée. Lue et écrite sur le fil principal.
    private static weak var current: TrackpadReader?

    private static let callback: FrameCallback = { device, data, count, _, _ in
        var touches: [Touch] = []
        if let data, count > 0 {
            for index in 0..<Int(count) {
                let finger = data + index * Layout.stride
                let state = finger.load(fromByteOffset: Layout.state, as: Int32.self)
                guard Layout.touchingStates.contains(state) else { continue }
                touches.append(Touch(
                    id: finger.load(fromByteOffset: Layout.identifier, as: Int32.self),
                    x: Double(finger.load(fromByteOffset: Layout.x, as: Float.self)),
                    y: Double(finger.load(fromByteOffset: Layout.y, as: Float.self))
                ))
            }
        }
        let source = Int(bitPattern: device)
        DispatchQueue.main.async { TrackpadReader.current?.receive(touches, from: source) }
        return 0
    }

    /// Appelé sur le fil principal à chaque image envoyée par le trackpad.
    var onTouches: (([Touch]) -> Void)?
    var onStatusChange: ((Status) -> Void)?

    private(set) var status = Status.stopped {
        didSet { if status != oldValue { onStatusChange?(status) } }
    }

    private let api = API()
    private let hapticAPI = HapticAPI()
    private var devices: [Device] = []
    private var actuators: [Device: CFTypeRef] = [:]
    /// Les listes restent en mémoire : un rappel peut encore arriver juste après l'arrêt.
    private var retainedLists: [CFArray] = []
    private var activeSource: Int?
    private var notificationPort: IONotificationPortRef?
    private var pendingRestart: DispatchWorkItem?

    func start() {
        Self.current = self
        guard api != nil else {
            status = .unsupported
            return
        }
        watchForDevices()
        openDevices()
    }

    /// Relance la lecture, par exemple après une mise en veille.
    func scheduleRestart() {
        pendingRestart?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.closeDevices()
            self?.openDevices()
        }
        pendingRestart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func stop() {
        pendingRestart?.cancel()
        closeDevices()
        status = .stopped
    }

    /// Fait vibrer le trackpad touché. Renvoie faux si ce trackpad n'a pas de moteur accessible.
    @discardableResult
    func vibrate(_ vibration: Vibration) -> Bool {
        guard let hapticAPI, let device = devices.first(where: { Int(bitPattern: $0) == activeSource }),
              let actuator = actuators[device]
        else { return false }
        return hapticAPI.actuate(actuator, vibration.rawValue, 0, 0, 0) == 0
    }

    private func openActuator(of device: Device) {
        var id: UInt64 = 0
        guard let hapticAPI, hapticAPI.deviceID(device, &id) == 0,
              let actuator = hapticAPI.create(id)?.takeRetainedValue(),
              hapticAPI.open(actuator) == 0
        else { return }
        actuators[device] = actuator
    }

    private func openDevices() {
        guard let api else { return }
        guard let list = api.createList()?.takeRetainedValue() else {
            status = .noTrackpad
            return
        }
        retainedLists.append(list)
        for index in 0..<CFArrayGetCount(list) {
            guard let value = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = Device(mutating: value)
            var family: Int32 = 0
            _ = api.family(device, &family)
            guard !Self.mouseFamilies.contains(family) else { continue }
            api.register(device, Self.callback)
            if api.start(device, 0) == 0 {
                devices.append(device)
                openActuator(of: device)
            } else {
                api.unregister(device, Self.callback)
            }
        }
        status = devices.isEmpty ? .noTrackpad : .running(trackpads: devices.count)
    }

    private func closeDevices() {
        guard let api else { return }
        for actuator in actuators.values { _ = hapticAPI?.close(actuator) }
        actuators = [:]
        for device in devices {
            api.unregister(device, Self.callback)
            _ = api.stop(device)
        }
        devices = []
        activeSource = nil
        onTouches?([])
    }

    /// Avec deux trackpads, on suit celui qui a été touché en premier jusqu'à ce qu'il soit relâché.
    private func receive(_ touches: [Touch], from source: Int) {
        if let activeSource, activeSource != source { return }
        activeSource = touches.isEmpty ? nil : source
        onTouches?(touches)
    }

    /// Prévient quand un trackpad est branché ou débranché.
    private func watchForDevices() {
        guard notificationPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let changed: IOServiceMatchingCallback = { context, iterator in
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            guard let context else { return }
            Unmanaged<TrackpadReader>.fromOpaque(context).takeUnretainedValue().scheduleRestart()
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, type, IOServiceMatching("AppleMultitouchDevice"), changed, context, &iterator)
            guard result == KERN_SUCCESS else { continue }
            // Vider l'itérateur active les notifications suivantes.
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
        }
    }
}
