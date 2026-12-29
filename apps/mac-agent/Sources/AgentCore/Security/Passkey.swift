import CryptoKit
import Foundation

/// Chave pública de uma passkey. A privada nunca sai do iPhone.
package struct Passkey: Codable, Equatable, Sendable {
    let credentialID: Data
    /// Ponto P-256 sem compressão (X9.63).
    let publicKey: Data
}

/// Confere respostas WebAuthn. Só aceita ES256 e sempre exige a confirmação de identidade (UV),
/// que no iPhone é o Face ID ou, se o iOS permitir, o código do aparelho.
enum PasskeyVerifier {
    enum Failure: Error, Equatable { case malformed, wrongCeremony, wrongChallenge, wrongOrigin, notVerified, badSignature }

    private static let userPresent: UInt8 = 0x01
    private static let userVerified: UInt8 = 0x04
    private static let hasCredential: UInt8 = 0x40

    static func register(
        clientData: Data, attestation: Data, challenge: Data, origins: Set<String>
    ) throws(Failure) -> Passkey {
        let host = try checkClientData(clientData, type: "webauthn.create", challenge: challenge, origins: origins)
        guard let authenticatorData = authenticatorData(inAttestation: attestation) else { throw .malformed }
        try checkAuthenticator(authenticatorData, host: host, flags: userPresent | userVerified | hasCredential)

        // Depois do cabeçalho de 37 bytes: AAGUID (16), tamanho do id (2), id e chave pública.
        let body = [UInt8](authenticatorData.dropFirst(37))
        guard body.count > 18 else { throw .malformed }
        let length = Int(body[16]) << 8 | Int(body[17])
        guard (1...1023).contains(length), body.count >= 18 + length + 77 else { throw .malformed }
        let credentialID = Data(body[18..<18 + length])
        guard let publicKey = publicKey(cose: Array(body[(18 + length)...].prefix(77))) else { throw .malformed }
        return Passkey(credentialID: credentialID, publicKey: publicKey)
    }

    static func verify(
        clientData: Data, authenticatorData: Data, signature: Data,
        passkey: Passkey, challenge: Data, origins: Set<String>
    ) throws(Failure) {
        let host = try checkClientData(clientData, type: "webauthn.get", challenge: challenge, origins: origins)
        try checkAuthenticator(authenticatorData, host: host, flags: userPresent | userVerified)
        guard let key = try? P256.Signing.PublicKey(x963Representation: passkey.publicKey),
              let signature = try? P256.Signing.ECDSASignature(derRepresentation: signature)
        else { throw .malformed }
        let signed = authenticatorData + Data(SHA256.hash(data: clientData))
        guard key.isValidSignature(signature, for: signed) else { throw .badSignature }
    }

    private struct ClientData: Decodable {
        let type: String
        let challenge: String
        let origin: String
        let crossOrigin: Bool?
    }

    /// Devolve o host da origem, que é o identificador da passkey.
    private static func checkClientData(
        _ data: Data, type: String, challenge: Data, origins: Set<String>
    ) throws(Failure) -> String {
        guard let client = try? JSONDecoder().decode(ClientData.self, from: data) else { throw .malformed }
        guard client.type == type else { throw .wrongCeremony }
        guard constantTimeEquals(Data(client.challenge.utf8), Data(challenge.base64URL.utf8)) else { throw .wrongChallenge }
        guard origins.contains(client.origin), client.crossOrigin != true,
              let host = URL(string: client.origin)?.host() else { throw .wrongOrigin }
        return host
    }

    private static func checkAuthenticator(_ data: Data, host: String, flags: UInt8) throws(Failure) {
        let bytes = [UInt8](data)
        guard bytes.count >= 37 else { throw .malformed }
        guard Data(bytes[..<32]) == Data(SHA256.hash(data: Data(host.utf8))) else { throw .wrongOrigin }
        guard bytes[32] & flags == flags else { throw .notVerified }
    }

    /// Lê o campo `authData` do CBOR. O restante só serviria para conferir o fabricante do aparelho,
    /// o que não pedimos.
    private static func authenticatorData(inAttestation data: Data) -> Data? {
        guard let label = data.range(of: Data([0x68]) + Data("authData".utf8)) else { return nil }
        let rest = [UInt8](data[label.upperBound...])
        let start: Int, length: Int
        switch rest.first {
        case 0x58 where rest.count > 2: (start, length) = (2, Int(rest[1]))
        case 0x59 where rest.count > 3: (start, length) = (3, Int(rest[1]) << 8 | Int(rest[2]))
        default: return nil
        }
        guard rest.count >= start + length else { return nil }
        return Data(rest[start..<start + length])
    }

    /// Chave COSE ES256 na forma canônica exigida pelo CTAP2: kty 2, alg -7, crv 1, x e y.
    private static func publicKey(cose: [UInt8]) -> Data? {
        let head: [UInt8] = [0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20]
        let middle: [UInt8] = [0x22, 0x58, 0x20]
        guard cose.count == 77, Array(cose[..<10]) == head, Array(cose[42..<45]) == middle else { return nil }
        let point = Data([0x04]) + Data(cose[10..<42]) + Data(cose[45..<77])
        guard (try? P256.Signing.PublicKey(x963Representation: point)) != nil else { return nil }
        return point
    }
}
