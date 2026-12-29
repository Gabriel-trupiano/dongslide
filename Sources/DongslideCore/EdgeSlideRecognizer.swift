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

public enum TrackpadEdge: Equatable {
    case left, right
}

public enum SlideEvent: Equatable {
    /// Un doigt seul s'est posé sur un bord ; rien n'est encore modifié.
    case touchedEdge(TrackpadEdge)
    case began(TrackpadEdge)
    /// Déplacement vertical depuis le dernier événement, en fraction de la hauteur du trackpad.
    case moved(TrackpadEdge, Double)
    case ended(TrackpadEdge)
}

/// Reconnaît un glissement vertical à un doigt qui commence sur un bord du trackpad.
public struct EdgeSlideRecognizer {
    private enum State {
        case idle
        case candidate(id: Int32, edge: TrackpadEdge, startX: Double, startY: Double)
        case sliding(id: Int32, edge: TrackpadEdge, lastY: Double)
        /// Geste refusé ou terminé : on attend que tous les doigts soient levés.
        case waitingForLift
    }

    /// Largeur de chaque bord, en fraction de la largeur du trackpad.
    public var edgeWidth: Double
    /// Distance verticale à parcourir avant que le geste compte.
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
            guard touches.count == 1, let edge = edge(at: touch.x) else {
                state = .waitingForLift
                return []
            }
            state = .candidate(id: touch.id, edge: edge, startX: touch.x, startY: touch.y)
            return [.touchedEdge(edge)]

        case let .candidate(id, edge, startX, startY):
            guard touches.count == 1, let touch = touches.first, touch.id == id else {
                state = touches.isEmpty ? .idle : .waitingForLift
                return []
            }
            let dx = abs(touch.x - startX)
            let dy = abs(touch.y - startY)
            // Le doigt part vers l'intérieur : c'est un mouvement de pointeur normal.
            if dx > activationDistance && dx > dy {
                state = .waitingForLift
                return []
            }
            guard dy >= activationDistance else { return [] }
            state = .sliding(id: id, edge: edge, lastY: touch.y)
            return [.began(edge)]

        case let .sliding(id, edge, lastY):
            guard touches.count == 1, let touch = touches.first, touch.id == id else {
                state = touches.isEmpty ? .idle : .waitingForLift
                return [.ended(edge)]
            }
            let delta = touch.y - lastY
            guard delta != 0 else { return [] }
            state = .sliding(id: id, edge: edge, lastY: touch.y)
            return [.moved(edge, delta)]

        case .waitingForLift:
            if touches.isEmpty { state = .idle }
            return []
        }
    }

    /// Abandonne le geste en cours, par exemple si le trackpad est débranché.
    public mutating func cancel() -> [SlideEvent] {
        defer { state = .idle }
        if case let .sliding(_, edge, _) = state { return [.ended(edge)] }
        return []
    }

    private func edge(at x: Double) -> TrackpadEdge? {
        if x <= edgeWidth { return .left }
        if x >= 1 - edgeWidth { return .right }
        return nil
    }
}
