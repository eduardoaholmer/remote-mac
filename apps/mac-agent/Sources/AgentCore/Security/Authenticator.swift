import CryptoKit
import Foundation

/// Desafio e resposta: o token nunca volta a trafegar e cada resposta só serve para um desafio.
enum Authenticator {
    private static let context = Data("remote-mac/v1/auth:".utf8)

    static func randomBytes(_ count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: .min ... .max) })
    }

    static func proof(token: Data, nonce: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: context + nonce, using: SymmetricKey(data: token)))
    }

    static func isValid(_ proof: Data, token: Data, nonce: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(
            proof, authenticating: context + nonce, using: SymmetricKey(data: token)
        )
    }
}
