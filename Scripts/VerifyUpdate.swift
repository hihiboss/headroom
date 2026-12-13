import Foundation
import CryptoKit

// Check the published ZIP against the actual key embedded in Headroom.
let arguments = CommandLine.arguments
guard arguments.count == 4, let signature = Data(base64Encoded: arguments[2]),
      let bytes = Data(base64Encoded: arguments[3]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: bytes),
      let archive = try? Data(contentsOf: URL(fileURLWithPath: arguments[1]), options: .mappedIfSafe),
      key.isValidSignature(signature, for: archive) else {
    FileHandle.standardError.write(Data("The update signature does not match Headroom's public key.\n".utf8))
    exit(1)
}
