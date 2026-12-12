import Flutter
import NetworkExtension
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BurdaChannels") {
      BurdaChannels.register(messenger: registrar.messenger())
    }
  }
}

enum BurdaChannels {
  private static var joinedSsid: String?

  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "burda/wifi", binaryMessenger: messenger).setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "connect":
        connect(ssid: args["ssid"] as? String ?? "", pass: args["pass"] as? String ?? "", result: result)
      case "release":
        release()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    FlutterMethodChannel(name: "burda/key", binaryMessenger: messenger).setMethodCallHandler { call, result in
      do {
        switch call.method {
        case "publicKey":
          result(FlutterStandardTypedData(bytes: try PhoneKey.publicKey()))
        case "reset":
          PhoneKey.reset()
          result(nil)
        case "sign":
          let args = call.arguments as? [String: Any] ?? [:]
          guard let data = (args["data"] as? FlutterStandardTypedData)?.data else {
            result(FlutterError(code: "key", message: "data yok", details: nil))
            return
          }
          result(FlutterStandardTypedData(bytes: try PhoneKey.sign(data)))
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "key", message: error.localizedDescription, details: nil))
      }
    }
  }

  // joinOnce: ağ kalıcı kaydedilmez, uygulama arka plana geçince bırakılır (R5).
  // Sistem katılma onayı sorar (R3).
  private static func connect(ssid: String, pass: String, result: @escaping FlutterResult) {
    let config = NEHotspotConfiguration(ssid: ssid, passphrase: pass, isWEP: false)
    config.joinOnce = true
    NEHotspotConfigurationManager.shared.apply(config) { error in
      DispatchQueue.main.async {
        if let e = error as NSError?,
          !(e.domain == NEHotspotConfigurationErrorDomain
            && e.code == NEHotspotConfigurationError.alreadyAssociated.rawValue)
        {
          result(FlutterError(code: "join\(e.code)", message: e.localizedDescription, details: nil))
          return
        }
        joinedSsid = ssid
        result(nil)
      }
    }
  }

  private static func release() {
    if let ssid = joinedSsid {
      NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
    }
    joinedSsid = nil
  }
}

// Telefona bağlı P-256 anahtarı. Gerçek cihazda Secure Enclave'de durur, dışarı çıkmaz (PROJE.md §3.3).
enum PhoneKey {
  private static let tag = "app.burda.phonekey".data(using: .utf8)!

  private static func key() throws -> SecKey {
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: tag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecReturnRef as String: true,
    ]
    var item: CFTypeRef?
    if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess {
      return item as! SecKey
    }

    var flags: SecAccessControlCreateFlags = []
    var attrs: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
    ]
    #if !targetEnvironment(simulator)
      attrs[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
      flags = .privateKeyUsage
    #endif
    let access = SecAccessControlCreateWithFlags(
      nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, flags, nil)!
    attrs[kSecPrivateKeyAttrs as String] = [
      kSecAttrIsPermanent as String: true,
      kSecAttrApplicationTag as String: tag,
      kSecAttrAccessControl as String: access,
    ]
    var err: Unmanaged<CFError>?
    guard let k = SecKeyCreateRandomKey(attrs as CFDictionary, &err) else {
      throw err!.takeRetainedValue() as Error
    }
    return k
  }

  // Anahtarı siler; bir sonraki istekte yenisi üretilir. Kaldırılan telefonun yeniden eşleşmesi için.
  static func reset() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: tag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
    ]
    SecItemDelete(query as CFDictionary)
  }

  // 65 baytlık ham nokta (X9.63).
  static func publicKey() throws -> Data {
    var err: Unmanaged<CFError>?
    guard let pub = SecKeyCopyPublicKey(try key()),
      let data = SecKeyCopyExternalRepresentation(pub, &err) as Data?
    else { throw err?.takeRetainedValue() as Error? ?? NSError(domain: "burda", code: 1) }
    return data
  }

  // DER ECDSA imzası, SHA-256.
  static func sign(_ data: Data) throws -> Data {
    var err: Unmanaged<CFError>?
    guard
      let sig = SecKeyCreateSignature(
        try key(), .ecdsaSignatureMessageX962SHA256, data as CFData, &err) as Data?
    else { throw err!.takeRetainedValue() as Error }
    return sig
  }
}
