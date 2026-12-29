import Foundation

/// La vidéo ou la piste audio en cours, telle que macOS la montre dans « À l'écoute ».
struct Playback {
    let position: Double
    let duration: Double
    let isPlaying: Bool

    private typealias SetElapsedTime = @convention(c) (Double) -> Void

    private static let setElapsedTime: SetElapsedTime? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let symbol = dlsym(handle, "MRMediaRemoteSetElapsedTime")
        else { return nil }
        return unsafeBitCast(symbol, to: SetElapsedTime.self)
    }()

    /// Depuis macOS 15.4, seuls les outils d'Apple peuvent lire la position : on passe par `osascript`.
    /// Seules la position, la durée et la vitesse sont lues, jamais le titre.
    private static let script = """
    function run() {
        $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
        const item = $.NSClassFromString('MRNowPlayingRequest').localNowPlayingItem;
        const value = key => ObjC.unwrap(item.nowPlayingInfo.valueForKey('kMRMediaRemoteNowPlayingInfo' + key));
        const rate = value('PlaybackRate') || 0;
        const date = value('Timestamp');
        const age = date ? (Date.now() - date.getTime()) / 1000 : 0;
        return JSON.stringify({ position: (value('ElapsedTime') || 0) + age * rate, duration: value('Duration'), rate: rate });
    }
    """

    private struct Reply: Decodable {
        let position: Double
        let duration: Double
        let rate: Double
    }

    /// Répond sur le fil principal, avec `nil` s'il n'y a rien à déplacer (aucun lecteur, direct…).
    static func read(_ completion: @escaping (Playback?) -> Void) {
        DispatchQueue.global(qos: .userInteractive).async {
            let playback = readNow()
            DispatchQueue.main.async { completion(playback) }
        }
    }

    static func seek(to position: Double) {
        setElapsedTime?(position)
    }

    private static func readNow() -> Playback? {
        guard setElapsedTime != nil else { return nil }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Un outil bloqué ne doit pas rester en mémoire.
        let timeout = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()
        guard process.terminationStatus == 0, let reply = try? JSONDecoder().decode(Reply.self, from: data),
              reply.duration > 1
        else { return nil }
        return Playback(
            position: reply.position.clamped(to: 0...reply.duration), duration: reply.duration,
            isPlaying: reply.rate > 0)
    }
}

/// Déplace la lecture en suivant le doigt, sans noyer le lecteur de demandes.
final class PlaybackScrubber {
    private static let interval = 0.1

    private let duration: Double
    private var position: Double
    private var pending: DispatchWorkItem?
    private var lastSent = Date.distantPast

    /// Durée parcourue sur toute la largeur du trackpad avec la sensibilité normale : 5 minutes, ou plus
    /// si la vidéo est longue, sans dépasser sa durée.
    var fullTravel: Double { min(duration, max(300, duration * 0.15)) }

    init(_ playback: Playback) {
        duration = playback.duration
        position = playback.position
    }

    /// S'arrête une seconde avant la fin, pour ne pas passer au titre suivant.
    private var range: ClosedRange<Double> { 0...(duration - 1) }
    var progress: Double { position / duration }
    var isAtLimit: Bool { position == range.lowerBound || position == range.upperBound }

    var caption: String {
        let total = Int(position)
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    /// Renvoie faux si la lecture est déjà au début ou à la fin.
    func move(by seconds: Double) -> Bool {
        let target = (position + seconds).clamped(to: range)
        guard target != position else { return false }
        position = target
        guard pending == nil else { return true }
        let wait = Self.interval - Date().timeIntervalSince(lastSent)
        guard wait > 0 else {
            send()
            return true
        }
        let work = DispatchWorkItem { [weak self] in self?.send() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
        return true
    }

    /// Envoie tout de suite la dernière position au lever du doigt.
    func finish() {
        if pending != nil { send() }
    }

    private func send() {
        pending?.cancel()
        pending = nil
        lastSent = Date()
        Playback.seek(to: position)
    }
}
