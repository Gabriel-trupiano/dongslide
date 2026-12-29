import AppKit
import IOKit.hid

/// Garde le pointeur immobile pendant un glissement sur le bord.
///
/// Sans autorisation, le pointeur est replacé à chaque image. Avec l'accès Accessibilité,
/// ses mouvements sont en plus cachés aux autres apps.
final class PointerLock {
    private var anchor: CGPoint?
    private var locked = false
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Retient la position du pointeur au moment où le doigt se pose.
    func remember() {
        anchor = CGEvent(source: nil)?.location
    }

    func lock() {
        guard !locked, anchor != nil else { return }
        locked = true
        CGAssociateMouseAndMouseCursorPosition(0)
        startTap()
        hold()
    }

    func hold() {
        guard locked, let anchor, let position = CGEvent(source: nil)?.location else { return }
        if abs(position.x - anchor.x) > 0.5 || abs(position.y - anchor.y) > 0.5 {
            CGWarpMouseCursorPosition(anchor)
        }
    }

    func unlock() {
        guard locked else { return }
        hold()
        locked = false
        anchor = nil
        stopTap()
        // Rend aussi le pointeur tout de suite, sans le court délai que macOS impose après un déplacement forcé.
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Le filtre n'existe que pendant le geste : le reste du temps, l'app ne voit passer aucun événement.
    private func startTap() {
        guard Self.hasAccessibility else { return }
        let mask = CGEventMask(1 << CGEventType.mouseMoved.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, _ in
                type == .mouseMoved ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: nil)
        else { return }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopTap() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
    }
}

/// Autorisation « Surveillance de l'entrée », au cas où macOS l'exige pour lire le trackpad.
enum InputMonitoring {
    static func request() {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }
}
