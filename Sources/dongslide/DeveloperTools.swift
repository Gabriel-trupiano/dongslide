import AppKit
import DongslideCore
import IOKit.pwr_mgt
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
            slide(controller, edge: .left, direction: direction)
            let after = brightness.read() ?? before
            brightness.write(before)
            success = report("luminosité", before, after, direction, brightness.read()) && success
        } else {
            print("luminosité : pas d'écran réglable")
            success = false
        }

        if let keyboard = KeyboardLightControl() {
            // Clavier inactif = touches éteintes : on réveille le Mac pour lire la vraie valeur.
            var assertion: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("dongslide" as CFString, kIOPMUserActiveLocal, &assertion)
            RunLoop.main.run(until: Date() + 1.5)
            let before = keyboard.read() ?? 0
            let direction = before > 0.5 ? -1.0 : 1.0
            slide(controller, edge: .top, direction: direction)
            let after = keyboard.read() ?? before
            keyboard.write(before)
            RunLoop.main.run(until: Date() + 0.5)
            success = report("touches", before, after, direction, keyboard.read()) && success
        } else {
            print("touches : pas de clavier rétroéclairé")
        }

        // Peut lancer un vrai son : seulement sur demande.
        if CommandLine.arguments.contains("--launch-paused"), let before = readPlayback(), !before.isPlaying {
            settings.launchDistance = 6
            slide(controller, edge: .bottom, direction: 1)
            let tooShort = readPlayback()?.isPlaying == false
            settings.launchDistance = 2
            slide(controller, edge: .bottom, direction: 1)
            let after = readPlayback()
            let launched = after?.isPlaying == true && (after?.position ?? 0) > before.position
            Playback.pause()
            print("contenu en pause (\(before.appName ?? "app inconnue")) : geste court \(tooShort ? "ignoré ✓" : "✗"), geste long \(launched ? "lancé ✓" : "✗")")
            success = tooShort && launched && success
        } else if let before = readPlayback(), before.isPlaying {
            slide(controller, edge: .bottom, direction: 1)
            let after = readPlayback()
            Playback.seek(to: before.position)
            let moved = (after?.position ?? 0) - before.position
            let ok = moved > 10
            print("lecture : avancée de \(Int(moved)) s, remise au départ \(ok ? "✓" : "✗")")
            success = ok && success
        } else {
            print("lecture : rien en cours, essai sauté")
        }

        if let volume = VolumeControl(), let before = volume.rawVolume {
            let muted = volume.isMuted
            let start = volume.read() ?? before
            let direction = start > 0.5 ? -1.0 : 1.0
            slide(controller, edge: .right, direction: direction)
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

    private static func slide(_ controller: SlideController, edge: TrackpadEdge, direction: Double) {
        for step in 0...10 {
            let along = 0.5 + direction * Double(step) * 0.02
            let touch = switch edge {
            case .left: Touch(id: 1, x: 0.02, y: along)
            case .right: Touch(id: 1, x: 0.98, y: along)
            case .top: Touch(id: 1, x: along, y: 0.98)
            case .bottom: Touch(id: 1, x: along, y: 0.02)
            }
            controller.handle([touch])
            RunLoop.main.run(until: Date() + 0.02)
        }
        controller.handle([])
        // Laisse au système le temps d'appliquer la dernière valeur.
        RunLoop.main.run(until: Date() + 0.5)
    }

    private static func readPlayback() -> Playback? {
        var result: Playback?
        var done = false
        Playback.read { result = $0; done = true }
        let limit = Date() + 3
        while !done, Date() < limit { RunLoop.main.run(until: Date() + 0.02) }
        return result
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
            ForEach(SettingsView.Tab.allCases, id: \.self) { tab in
                SettingsView(settings: settings, controller: controller, tab: tab)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: Chrome.shadow, radius: 20, y: 10)
            }
            VStack(spacing: 40) {
                GaugeView(symbol: "speaker.wave.2.fill", level: 0.62)
                GaugeView(symbol: "playpause.fill", level: 0.4, text: "1:24", detail: "Spotify", horizontal: true)
            }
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
