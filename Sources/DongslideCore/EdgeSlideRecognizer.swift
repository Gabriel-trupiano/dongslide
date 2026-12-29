import Foundation

/// Un doigt posé, en coordonnées normalisées : (0, 0) en bas à gauche, (1, 1) en haut à droite.
public struct Touch: Equatable {
    public let id: Int32
    public let x: Double
    public let y: Double

    public init(id: Int32, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }
}

public enum TrackpadEdge: String, CaseIterable {
    case left, right, top, bottom

    /// Sur les bords haut et bas, le doigt glisse de gauche à droite.
    public var isHorizontal: Bool { self == .top || self == .bottom }
}

public enum SlideEvent: Equatable {
    /// Un doigt seul s'est posé sur un bord ; rien n'est encore modifié.
    case touchedEdge
    case began(TrackpadEdge)
    /// Déplacement depuis le dernier événement, en fraction de la longueur du bord.
    /// Positif vers le haut (bords gauche et droit) ou vers la droite (bords haut et bas).
    case moved(TrackpadEdge, Double)
    case ended(TrackpadEdge)
}

/// Reconnaît un glissement à un doigt qui commence sur un bord du trackpad et le suit.
public struct EdgeSlideRecognizer {
    private enum State {
        case idle
        case candidate(start: Touch)
        case sliding(edge: TrackpadEdge, last: Touch)
        /// Geste refusé ou terminé : on attend que tous les doigts soient levés.
        case waitingForLift
    }

    /// Largeur approximative d'un trackpad divisée par sa hauteur.
    public static let aspectRatio = 1.6

    /// Épaisseur de chaque bord, en fraction de la largeur du trackpad.
    public var edgeWidth: Double
    /// Distance à parcourir avant que le geste compte, en fraction de la hauteur du trackpad.
    public var activationDistance: Double

    private var state = State.idle

    public init(edgeWidth: Double = 0.06, activationDistance: Double = 0.035) {
        self.edgeWidth = edgeWidth
        self.activationDistance = activationDistance
    }

    public var isSliding: Bool {
        if case .sliding = state { return true }
        return false
    }

    public mutating func process(_ touches: [Touch]) -> [SlideEvent] {
        switch state {
        case .idle:
            guard let touch = touches.first else { return [] }
            guard touches.count == 1, verticalEdge(at: touch) != nil || horizontalEdge(at: touch) != nil else {
                state = .waitingForLift
                return []
            }
            state = .candidate(start: touch)
            return [.touchedEdge]

        case let .candidate(start):
            guard touches.count == 1, let touch = touches.first, touch.id == start.id else {
                state = touches.isEmpty ? .idle : .waitingForLift
                return []
            }
            // Mêmes unités dans les deux sens, pour comparer de vraies distances.
            let across = abs(touch.x - start.x) * Self.aspectRatio
            let along = abs(touch.y - start.y)
            guard max(across, along) >= activationDistance else { return [] }
            // Dans un coin, c'est la direction du doigt qui choisit le bord. En haut et en bas, le
            // geste doit être bien horizontal : beaucoup de mouvements de pointeur partent de là.
            let edge = along >= across ? verticalEdge(at: start)
                : across > 2 * along ? horizontalEdge(at: start) : nil
            guard let edge else {
                state = .waitingForLift
                return []
            }
            state = .sliding(edge: edge, last: touch)
            return [.began(edge)]

        case let .sliding(edge, last):
            guard touches.count == 1, let touch = touches.first, touch.id == last.id else {
                state = touches.isEmpty ? .idle : .waitingForLift
                return [.ended(edge)]
            }
            let delta = edge.isHorizontal ? touch.x - last.x : touch.y - last.y
            guard delta != 0 else { return [] }
            state = .sliding(edge: edge, last: touch)
            return [.moved(edge, delta)]

        case .waitingForLift:
            if touches.isEmpty { state = .idle }
            return []
        }
    }

    /// Abandonne le geste en cours, par exemple si le trackpad est débranché.
    public mutating func cancel() -> [SlideEvent] {
        defer { state = .idle }
        if case let .sliding(edge, _) = state { return [.ended(edge)] }
        return []
    }

    /// Le doigt suit-il encore ce bord ? Avec une marge, car on ne glisse jamais parfaitement droit.
    public func isFollowing(_ edge: TrackpadEdge, _ touch: Touch) -> Bool {
        let width = edgeWidth * 1.5
        let height = width * Self.aspectRatio
        return switch edge {
        case .left: touch.x <= width
        case .right: touch.x >= 1 - width
        case .bottom: touch.y <= height
        case .top: touch.y >= 1 - height
        }
    }

    private func verticalEdge(at touch: Touch) -> TrackpadEdge? {
        if touch.x <= edgeWidth { return .left }
        if touch.x >= 1 - edgeWidth { return .right }
        return nil
    }

    private func horizontalEdge(at touch: Touch) -> TrackpadEdge? {
        let edgeHeight = edgeWidth * Self.aspectRatio
        if touch.y <= edgeHeight { return .bottom }
        if touch.y >= 1 - edgeHeight { return .top }
        return nil
    }
}
