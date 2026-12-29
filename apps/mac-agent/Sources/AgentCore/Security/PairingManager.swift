import Foundation

/// Código curto mostrado no Mac. Vale uma vez, por pouco tempo e com poucas tentativas.
package struct PairingManager {
    package static let codeLength = 6
    package static let lifetime: TimeInterval = 120
    static let maxAttempts = 5

    package struct Code: Equatable, Sendable {
        package let digits: String
        package let expiresAt: Date
        var attemptsLeft: Int
    }

    package enum Outcome: Equatable { case accepted, wrongCode, unavailable }

    package private(set) var current: Code?

    package init() {}

    package mutating func generate(now: Date) -> Code {
        // SystemRandomNumberGenerator usa a fonte criptográfica do sistema.
        let number = Int.random(in: 0..<1_000_000)
        let code = Code(
            digits: String(format: "%06d", number),
            expiresAt: now.addingTimeInterval(Self.lifetime),
            attemptsLeft: Self.maxAttempts
        )
        current = code
        return code
    }

    package mutating func cancel() { current = nil }

    package mutating func verify(_ digits: String, now: Date) -> Outcome {
        guard var code = current, now < code.expiresAt else {
            current = nil
            return .unavailable
        }
        if constantTimeEquals(Data(digits.utf8), Data(code.digits.utf8)) {
            current = nil
            return .accepted
        }
        code.attemptsLeft -= 1
        current = code.attemptsLeft > 0 ? code : nil
        return .wrongCode
    }
}

func constantTimeEquals(_ a: Data, _ b: Data) -> Bool {
    guard a.count == b.count else { return false }
    return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
}
