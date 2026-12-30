import CoreBluetooth
import CryptoKit

/// Add this one file to BOTH targets.
let mouseServiceID = CBUUID(string: "7A1E0001-5C3B-4E8A-9D2F-1B6C4A9E0F10")
let mouseCharacteristicID = CBUUID(string: "7A1E0002-5C3B-4E8A-9D2F-1B6C4A9E0F10")
let helloCharacteristicID = CBUUID(string: "7A1E0003-5C3B-4E8A-9D2F-1B6C4A9E0F10")

enum Secure {
    // Run `openssl rand -base64 32` in Terminal and paste the result here
    private static let secret = "+G7rT272zyml8eScqAjFFD3pmotCIq+91YpiDmjdXC8="

    private static let key: SymmetricKey = {
        guard let data = Data(base64Encoded: secret), data.count == 32 else {
            fatalError("Set your key in Secure.swift")
        }
        return SymmetricKey(data: data)
    }()

    static func randomNonce() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    /// Encrypts and authenticates. `context` must match when opening.
    static func seal(_ data: Data, context: Data) -> Data? {
        try? ChaChaPoly.seal(data, using: key, authenticating: context).combined
    }

    static func open(_ data: Data, context: Data) -> Data? {
        guard let box = try? ChaChaPoly.SealedBox(combined: data) else { return nil }
        return try? ChaChaPoly.open(box, using: key, authenticating: context)
    }
}
