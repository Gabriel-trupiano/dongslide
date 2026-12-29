import AppKit
import Combine
import DongslideCore

/// Relie les doigts aux réglages du Mac : trackpad → geste → luminosité ou volume.
final class SlideController: ObservableObject {
    /// Doigts posés, pour l'aperçu de la fenêtre de réglages.
    @Published private(set) var touches: [Touch] = []
    @Published private(set) var activeEdge: TrackpadEdge?
    @Published private(set) var trackpadStatus = TrackpadReader.Status.stopped
    /// Passe à vrai dès que macOS nous a transmis un premier contact.
    @Published private(set) var hasReceivedTouches = false

    private struct Slide {
        let action: SlideAction
        let control: LevelControl
        var level: Float
    }

    private let settings: Settings
    private let gauge: GaugePresenter
    private let reader = TrackpadReader()
    private let pointer = PointerLock()
    private var recognizer = EdgeSlideRecognizer()
    private var slide: Slide?
    private var watchdog: Timer?
    private var subscriptions: Set<AnyCancellable> = []

    /// Délai après une frappe pendant lequel les bords sont ignorés, pour ne pas réagir à la paume.
    private let typingPause = 0.35
    /// Part de la hauteur du trackpad qui fait passer de 0 à 100 % avec la sensibilité normale.
    private let fullTravel = 0.8
    var ignoresTyping = false

    init(settings: Settings, gauge: GaugePresenter) {
        self.settings = settings
        self.gauge = gauge
        reader.onTouches = { [weak self] in self?.handle($0) }
        reader.onStatusChange = { [weak self] in self?.trackpadStatus = $0 }
        settings.$edgeWidth.sink { [weak self] in self?.recognizer.edgeWidth = $0 }.store(in: &subscriptions)
        settings.$enabled.filter { !$0 }.sink { [weak self] _ in self?.cancel() }.store(in: &subscriptions)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.reader.scheduleRestart() }.store(in: &subscriptions)
        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.cancel() }.store(in: &subscriptions)
    }

    func start() { reader.start() }

    func stop() {
        cancel()
        reader.stop()
    }

    func handle(_ newTouches: [Touch]) {
        if touches != newTouches { touches = newTouches }
        if !newTouches.isEmpty, !hasReceivedTouches { hasReceivedTouches = true }
        guard settings.enabled else { return }
        recognizer.process(newTouches).forEach(handle)
        if slide != nil {
            pointer.hold()
            restartWatchdog()
        }
    }

    private func handle(_ event: SlideEvent) {
        switch event {
        case .touchedEdge:
            pointer.remember()
        case let .began(edge):
            begin(edge)
        case let .moved(_, delta):
            move(by: delta)
        case .ended:
            end()
        }
    }

    private func begin(_ edge: TrackpadEdge) {
        let action = settings.action(for: edge)
        guard action != .none, !isTyping else { return }
        let control: LevelControl? = action == .volume ? VolumeControl() : BrightnessControl()
        guard let control, let level = control.read() else {
            if settings.showGauge { gauge.showUnavailable(action, edge: edge) }
            return
        }
        slide = Slide(action: action, control: control, level: level)
        activeEdge = edge
        pointer.lock()
        if settings.haptics { tick(.generic) }
        if settings.showGauge { gauge.show(action, level: level, edge: edge) }
    }

    private func move(by delta: Double) {
        guard var slide, let edge = activeEdge else { return }
        let previous = slide.level
        slide.level = (previous + Float(delta * settings.sensitivity / fullTravel)).clamped(to: 0...1)
        self.slide = slide
        guard slide.level != previous else { return }
        slide.control.write(slide.level)
        if settings.haptics, slide.level == 0 || slide.level == 1 { tick(.levelChange) }
        if settings.showGauge { gauge.show(slide.action, level: slide.level, edge: edge) }
    }

    private func end() {
        watchdog?.invalidate()
        watchdog = nil
        slide = nil
        activeEdge = nil
        pointer.unlock()
        gauge.hideSoon()
    }

    private func cancel() {
        recognizer.cancel().forEach(handle)
    }

    /// Libère toujours le pointeur, même si le trackpad cesse d'envoyer des images en plein geste.
    private func restartWatchdog() {
        if let watchdog {
            watchdog.fireDate = Date(timeIntervalSinceNow: 2)
            return
        }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.cancel() }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    private var isTyping: Bool {
        !ignoresTyping
            && CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < typingPause
    }

    private func tick(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
