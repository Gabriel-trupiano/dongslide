import AppKit
import Combine
import SwiftUI

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private let gauge = GaugePresenter()
    private lazy var controller = SlideController(settings: settings, gauge: gauge)
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        if arguments.contains("--self-test") {
            exit(SelfTest.run(gauge: gauge) ? 0 : 1)
        }
        if let index = arguments.firstIndex(of: "--snapshot"), arguments.indices.contains(index + 1) {
            Snapshot.write(to: URL(fileURLWithPath: arguments[index + 1]))
            exit(0)
        }

        makeStatusItem()
        controller.start()
        if !UserDefaults.standard.bool(forKey: "hasOpenedSettings") {
            UserDefaults.standard.set(true, forKey: "hasOpenedSettings")
            openSettings()
        }
    }

    /// Rouvrir l'app depuis le Finder ou Spotlight affiche les réglages.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "slider.vertical.3", accessibilityDescription: "dongslide")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Activer dongslide", action: #selector(toggleEnabled), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Réglages…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quitter dongslide", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        subscription = settings.$enabled.sink { item.button?.appearsDisabled = !$0 }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.first?.state = settings.enabled ? .on : .off
    }

    @objc private func toggleEnabled() { settings.enabled.toggle() }

    @objc private func openSettings() {
        if window == nil {
            window = Self.makeWindow(SettingsView(settings: settings, controller: controller))
            window?.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(_ view: some View) -> NSWindow {
        let host = NSHostingController(rootView: view.ignoresSafeArea())
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.title = "Réglages de dongslide"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        return window
    }
}
