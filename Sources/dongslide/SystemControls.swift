import AppKit
import AudioToolbox
import CoreAudio

/// Une valeur du système réglable entre 0 et 1.
protocol LevelControl {
    func read() -> Float?
    @discardableResult func write(_ value: Float) -> Bool
}

/// Volume de la sortie audio active, le même que celui du menu Son.
struct VolumeControl: LevelControl {
    private let device: AudioObjectID

    init?() {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let result = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        guard result == noErr, device != kAudioObjectUnknown else { return nil }
        self.device = device

        // Certaines sorties, comme un écran HDMI, n'ont pas de volume réglable.
        var volume = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &volume),
              AudioObjectIsPropertySettable(device, &volume, &settable) == noErr,
              settable.boolValue
        else { return nil }
    }

    func read() -> Float? {
        if isMuted { return 0 }
        return rawVolume
    }

    @discardableResult
    func write(_ value: Float) -> Bool {
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume = value
        let size = UInt32(MemoryLayout<Float32>.size)
        // Le volume passe avant la fin du mode muet, pour éviter un sursaut de son.
        guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &volume) == noErr else { return false }
        if value > 0, isMuted { setMuted(false) }
        return true
    }

    var rawVolume: Float? {
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    var isMuted: Bool {
        var address = Self.address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr else { return false }
        return muted != 0
    }

    func setMuted(_ muted: Bool) {
        var address = Self.address(kAudioDevicePropertyMute)
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

/// Luminosité de l'écran, par le framework privé DisplayServices (macOS n'a pas d'API publique pour ça).
struct BrightnessControl: LevelControl {
    private struct API {
        let get: @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        let set: @convention(c) (CGDirectDisplayID, Float) -> Int32
        let canChange: @convention(c) (CGDirectDisplayID) -> Bool

        init?() {
            let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
            guard let handle = dlopen(path, RTLD_NOW),
                  let get = dlsym(handle, "DisplayServicesGetBrightness"),
                  let set = dlsym(handle, "DisplayServicesSetBrightness"),
                  let canChange = dlsym(handle, "DisplayServicesCanChangeBrightness")
            else { return nil }
            self.get = unsafeBitCast(get, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
            self.set = unsafeBitCast(set, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)
            self.canChange = unsafeBitCast(canChange, to: (@convention(c) (CGDirectDisplayID) -> Bool).self)
        }
    }

    private static let api = API()
    private let display: CGDirectDisplayID

    /// Choisit l'écran sous le pointeur s'il est réglable, sinon l'écran du Mac.
    init?() {
        guard let api = Self.api else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &displays, &count)
        let active = displays.prefix(Int(count))
        let candidates = [NSScreen.underPointer?.displayID].compactMap { $0 }
            + active.filter { CGDisplayIsBuiltin($0) != 0 }
        guard let display = candidates.first(where: { api.canChange($0) }) else { return nil }
        self.display = display
    }

    func read() -> Float? {
        var value: Float = 0
        guard let api = Self.api, api.get(display, &value) == 0 else { return nil }
        return value
    }

    @discardableResult
    func write(_ value: Float) -> Bool {
        Self.api?.set(display, value) == 0
    }
}

/// Rétroéclairage du clavier du Mac, par le framework privé CoreBrightness.
struct KeyboardLightControl: LevelControl {
    private typealias Getter = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias Setter = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private static let getter = NSSelectorFromString("brightnessForKeyboard:")
    private static let setter = NSSelectorFromString("setBrightness:forKeyboard:")
    private static let list = NSSelectorFromString("copyKeyboardBacklightIDs")
    private static let client: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type
        else { return nil }
        let client = type.init()
        return [getter, setter, list].allSatisfy(client.responds) ? client : nil
    }()

    private let client: NSObject
    private let keyboard: UInt64

    init?() {
        guard let client = Self.client,
              let keyboards = client.perform(Self.list)?.takeRetainedValue() as? [NSNumber],
              let keyboard = keyboards.first
        else { return nil }
        self.client = client
        self.keyboard = keyboard.uint64Value
    }

    func read() -> Float? {
        unsafeBitCast(client.method(for: Self.getter), to: Getter.self)(client, Self.getter, keyboard)
    }

    @discardableResult
    func write(_ value: Float) -> Bool {
        unsafeBitCast(client.method(for: Self.setter), to: Setter.self)(client, Self.setter, value, keyboard)
    }
}

extension NSScreen {
    static var underPointer: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }

    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
