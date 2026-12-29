import Foundation

/// Ajusta a taxa de dados pelo atraso. Quando a rede não dá conta, os quadros esperam na fila e a
/// viagem fica mais longa que a melhor já vista. Reduz rápido e volta a subir devagar.
struct BitrateController {
    static let floor = 300_000
    private static let congested: TimeInterval = 0.12
    private static let relaxed: TimeInterval = 0.05

    let ceiling: Int
    private(set) var bitsPerSecond: Int
    private var best = TimeInterval.infinity
    private var trips: [TimeInterval] = []

    init(ceiling: Int) {
        self.ceiling = ceiling
        bitsPerSecond = ceiling
    }

    mutating func arrived(after trip: TimeInterval) {
        best = min(best, trip)
        trips.append(trip)
    }

    /// Fecha um intervalo. `oldestWait` é há quanto tempo o quadro mais antigo espera confirmação.
    /// Devolve a nova taxa, ou nil se nada muda.
    mutating func adjust(oldestWait: TimeInterval?) -> Int? {
        defer { trips = [] }
        let typical = trips.isEmpty ? nil : trips.sorted()[trips.count / 2]
        // Sem nenhuma chegada, a própria espera mostra o atraso.
        guard let delay = typical ?? oldestWait else { return nil }
        let excess = best.isFinite ? delay - best : delay
        var next = bitsPerSecond
        if excess > Self.congested {
            next = max(Self.floor, Int(Double(bitsPerSecond) * (excess > 3 * Self.congested ? 0.5 : 0.75)))
        } else if typical != nil, excess < Self.relaxed {
            next = min(ceiling, Int(Double(bitsPerSecond) * 1.12))
        }
        guard next != bitsPerSecond else { return nil }
        bitsPerSecond = next
        return next
    }
}
