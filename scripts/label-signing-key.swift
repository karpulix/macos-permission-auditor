// Used by scripts/create-signing-identity.sh: swift label-signing-key.swift <keychain path> <certificate name>
// Gives the private key of the identity <certificate name> the same name in the keychain —
// `security import` always calls it "Imported Private Key", which is easy to mistake for junk.
import Foundation
import Security

let args = CommandLine.arguments
guard args.count == 3 else { print("usage: label-signing-key.swift <keychain> <name>"); exit(64) }
let (path, name) = (args[1], args[2])

var keychain: SecKeychain?
guard SecKeychainOpen(path, &keychain) == errSecSuccess, let keychain else { print("can't open keychain"); exit(1) }

var certRef: CFTypeRef?
let certQuery: [CFString: Any] = [
    kSecClass: kSecClassCertificate, kSecMatchSearchList: [keychain],
    kSecAttrLabel: name, kSecReturnRef: true, kSecMatchLimit: kSecMatchLimitOne,
]
guard SecItemCopyMatching(certQuery as CFDictionary, &certRef) == errSecSuccess else { print("certificate not found"); exit(1) }

var identity: SecIdentity?
var status = SecIdentityCreateWithCertificate(keychain, certRef as! SecCertificate, &identity)
guard status == errSecSuccess, let identity else { print("no private key for certificate: \(status)"); exit(1) }
var key: SecKey?
status = SecIdentityCopyPrivateKey(identity, &key)
guard status == errSecSuccess, let key else { print("can't get private key: \(status)"); exit(1) }

status = SecItemUpdate([kSecValueRef: key] as CFDictionary, [kSecAttrLabel: name] as CFDictionary)
guard status == errSecSuccess else { print("SecItemUpdate failed: \(status) \(SecCopyErrorMessageString(status, nil) ?? "" as CFString)"); exit(1) }
print("private key labelled \"\(name)\"")
