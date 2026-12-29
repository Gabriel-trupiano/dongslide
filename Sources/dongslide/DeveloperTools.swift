import AppKit
import DongslideCore
import SwiftUI

/// `dongslide --self-test` : rejoue de faux glissements et vérifie que le Mac réagit vraiment,
/// puis remet la luminosité et le volume comme avant.
enum SelfTest {
    static func run(gauge: GaugePresenter) -> Bool {
        let settings = temporarySettings()
        let controller = SlideController(settings: settings, gauge: gauge)
        controller.ignoresTyping = true
        var success = true

        if let brightness = BrightnessControl(), let before = brightness.read() {
            let direction = before > 0.5 ? -1.0 : 1.0
            slide(controller, x: 0.02, direction: direction)
            let after = brightness.read() ?? before
            brightness.write(before)
            success = report("luminosité", before, after, direction, brightness.read()) && success
        } else {
            print("luminosité : pas d'écran réglable")
            success = false
        }

        if let volume = VolumeControl(), let before = volume.rawVolume {
            let muted = volume.isMuted
            let start = volume.read() ?? before
            let direction = start > 0.5 ? -1.0 : 1.0
            slide(controller, x: 0.98, direction: direction)
            let after = volume.read() ?? before
            volume.write(before)
            volume.setMuted(muted)
            success = report("volume", start, after, direction, volume.read()) && success
        } else {
            print("volume : cette sortie audio n'est pas réglable")
            success = false
        }
        print(success ? "OK" : "ÉCHEC")
        return success
    }

    private static func slide(_ controller: SlideController, x: Double, direction: Double) {
        for step in 0...10 {
            controller.handle([Touch(id: 1, x: x, y: 0.5 + direction * Double(step) * 0.02)])
            RunLoop.main.run(until: Date() + 0.02)
        }
        controller.handle([])
        // Laisse au système le temps d'appliquer la dernière valeur.
        RunLoop.main.run(until: Date() + 0.5)
    }

    private static func report(
        _ name: String, _ before: Float, _ after: Float, _ direction: Double, _ restored: Float?
    ) -> Bool {
        let moved = Double(after - before) * direction
        let ok = moved > 0.1 && abs((restored ?? -1) - before) < 0.02
        print("\(name) : \(before) → \(after), remis à \(restored ?? -1) \(ok ? "✓" : "✗")")
        return ok
    }

    static func temporarySettings() -> Settings {
        let name = "dongslide.temporary"
        let store = UserDefaults(suiteName: name)!
        store.removePersistentDomain(forName: name)
        return Settings(store: store)
    }
}

/// `dongslide --snapshot image.png` : dessine la fenêtre de réglages et la jauge pour le README.
enum Snapshot {
    static func write(to url: URL) {
        let settings = SelfTest.temporarySettings()
        let controller = SlideController(settings: settings, gauge: GaugePresenter())
        controller.start()
        defer { controller.stop() }
        settings.enabled = false
        controller.handle([Touch(id: 1, x: 0.97, y: 0.62)])
        settings.enabled = true
        let view = HStack(spacing: 36) {
            SettingsView(settings: settings, controller: controller)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: Chrome.shadow, radius: 20, y: 10)
            GaugeView(symbol: "speaker.wave.2.fill", level: 0.62)
        }
        .padding(40)
        .background(Color(red: 0.99, green: 0.95, blue: 0.97))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date() + 0.5)
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        do {
            try bitmap.representation(using: .png, properties: [:])?.write(to: url)
            print("Image : \(url.path)")
        } catch {
            print("Impossible d'écrire l'image : \(error.localizedDescription)")
        }
    }
}
