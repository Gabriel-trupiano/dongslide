import AppKit
import Combine
import DongslideCore

/// Relie les doigts aux réglages du Mac : trackpad → geste → luminosité, volume, touches ou lecture.
final class SlideController: ObservableObject {
    /// Doigts posés, pour l'aperçu de la fenêtre de réglages.
    @Published private(set) var touches: [Touch] = []
    @Published private(set) var activeEdge: TrackpadEdge?
    @Published private(set) var trackpadStatus = TrackpadReader.Status.stopped
    /// Passe à vrai dès que macOS nous a transmis un premier contact.
    @Published private(set) var hasReceivedTouches = false

    private struct Slide {
        enum Target {
            case level(LevelControl, Float)
            case playback(PlaybackScrubber)
        }

        let action: SlideAction
        var target: Target
    }

    private let settings: Settings
    private let gauge: GaugePresenter
    private let reader = TrackpadReader()
    private let pointer = PointerLock()
    private var recognizer = EdgeSlideRecognizer()
    private var slide: Slide?
    private var watchdog: Timer?
    /// Change à chaque geste, pour ignorer une position de lecture qui arrive trop tard.
    private var gesture = 0
    private var subscriptions: Set<AnyCancellable> = []

    /// Délai après une frappe pendant lequel les bords sont ignorés, pour ne pas réagir à la paume.
    private let typingPause = 0.35
    /// Durée parcourue sur toute la largeur du trackpad avec la sensibilité normale.
    private let fullSeek = 120.0
    /// Part du bord qui fait passer de 0 à 100 % avec la sensibilité normale.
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
        if action == .playback {
            beginPlayback(edge)
            return
        }
        guard let control = levelControl(for: action), let level = control.read() else {
            if settings.showGauge { gauge.showUnavailable(action, edge: edge) }
            return
        }
        start(Slide(action: action, target: .level(control, level)), on: edge)
    }

    /// Sans lecture en cours, il ne se passe rien et le pointeur reste libre.
    private func beginPlayback(_ edge: TrackpadEdge) {
        let current = gesture
        Playback.read { [weak self] playback in
            guard let self, self.gesture == current, self.recognizer.isSliding, let playback, playback.isPlaying
            else { return }
            self.start(Slide(action: .playback, target: .playback(PlaybackScrubber(playback))), on: edge)
        }
    }

    private func levelControl(for action: SlideAction) -> LevelControl? {
        switch action {
        case .brightness: BrightnessControl()
        case .volume: VolumeControl()
        case .keyboard: KeyboardLightControl()
        case .playback, .none: nil
        }
    }

    private func start(_ slide: Slide, on edge: TrackpadEdge) {
        self.slide = slide
        activeEdge = edge
        pointer.lock()
        if settings.haptics { vibrate(.medium) }
        showGauge()
    }

    private func move(by delta: Double) {
        guard var slide else { return }
        switch slide.target {
        case let .level(control, previous):
            let level = (previous + Float(delta * settings.sensitivity / fullTravel)).clamped(to: 0...1)
            guard level != previous else { return }
            slide.target = .level(control, level)
            self.slide = slide
            control.write(level)
            if settings.haptics, level == 0 || level == 1 { vibrate(.strong) }
        case let .playback(scrubber):
            guard scrubber.move(by: delta * settings.sensitivity * fullSeek) else { return }
            if settings.haptics, scrubber.isAtLimit { vibrate(.strong) }
        }
        showGauge()
    }

    private func showGauge() {
        guard settings.showGauge, let slide, let edge = activeEdge else { return }
        switch slide.target {
        case let .level(_, level):
            gauge.show(slide.action, level: level, edge: edge)
        case let .playback(scrubber):
            gauge.show(slide.action, level: Float(scrubber.progress), text: scrubber.caption, edge: edge)
        }
    }

    private func end() {
        watchdog?.invalidate()
        watchdog = nil
        gesture += 1
        if case let .playback(scrubber)? = slide?.target { scrubber.finish() }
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

    private func vibrate(_ vibration: TrackpadReader.Vibration) {
        if !reader.vibrate(vibration) {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }
}
