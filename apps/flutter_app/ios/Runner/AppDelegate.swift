import Flutter
import UIKit
import Security
import WebKit
import QuartzCore
import LocalAuthentication

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let privacyChannelName = "e2ee/privacy"
  private let storageChannelName = "e2ee/storage"
  private let screenSecurityChannelName = "e2ee_chat/screen_security"
  private let biometricChannelName = "e2ee/biometric_auth"
  private var screenSecurityChannel: FlutterMethodChannel?
  private var privacyShieldView: UIView?
  private var secureScreenEnabled = false
  private var secureTextField: UITextField?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Detect first launch after install (or reinstall) and perform cleanup.
    performInstallReinstallCheckAndCleanupIfNeeded()

    GeneratedPluginRegistrant.register(with: self)
    NotificationCenter.default.addObserver(self, selector: #selector(handleWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(handleDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(userDidTakeScreenshot), name: UIApplication.userDidTakeScreenshotNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(screenCaptureChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
    if let controller = window?.rootViewController as? FlutterViewController {
      screenSecurityChannel = FlutterMethodChannel(name: screenSecurityChannelName, binaryMessenger: controller.binaryMessenger)
      screenSecurityChannel?.setMethodCallHandler { call, result in
        switch call.method {
        case "isCaptured":
          result(UIScreen.main.isCaptured)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      let privacyChannel = FlutterMethodChannel(name: privacyChannelName, binaryMessenger: controller.binaryMessenger)
      privacyChannel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "setSecureScreen" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
        self?.secureScreenEnabled = enabled
        self?.applyScreenshotBlocking(enabled)
        if !enabled {
          self?.setPrivacyShield(enabled: false)
        }
        result(true)
      }
      let storageChannel = FlutterMethodChannel(name: storageChannelName, binaryMessenger: controller.binaryMessenger)
      storageChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "getTotalStorageBytes":
          do {
            let total = try self.totalStorageBytes()
            result(total)
          } catch {
            result(FlutterError(code: "storage_error", message: "failed to read storage", details: nil))
          }
        case "getAppStorageBytes":
          do {
            let total = try self.appStorageBytes()
            result(total)
          } catch {
            result(FlutterError(code: "storage_error", message: "failed to read app storage", details: nil))
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      let biometricChannel = FlutterMethodChannel(name: biometricChannelName, binaryMessenger: controller.binaryMessenger)
      biometricChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "availableBiometrics":
          result(self.availableBiometrics())
        case "authenticate":
          let args = call.arguments as? [String: Any]
          let reason = args?["reason"] as? String ?? "解锁应用"
          self.authenticateBiometric(reason: reason, result: result)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    DispatchQueue.main.async {
      self.pushCaptureState()
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }


  @objc private func handleWillResignActive() {
    guard secureScreenEnabled else { return }
    setPrivacyShield(enabled: true)
  }

  @objc private func handleDidBecomeActive() {
    setPrivacyShield(enabled: false)
  }


  private func applyScreenshotBlocking(_ enabled: Bool) {
    guard let root = window else { return }
    if enabled {
      if secureTextField == nil {
        let textField = UITextField(frame: .zero)
        textField.isSecureTextEntry = true
        textField.isUserInteractionEnabled = false
        textField.alpha = 0.01
        textField.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(textField)
        NSLayoutConstraint.activate([
          textField.leadingAnchor.constraint(equalTo: root.leadingAnchor),
          textField.topAnchor.constraint(equalTo: root.topAnchor),
          textField.widthAnchor.constraint(equalToConstant: 1),
          textField.heightAnchor.constraint(equalToConstant: 1)
        ])
        secureTextField = textField
      }
      secureTextField?.isSecureTextEntry = true
    } else {
      secureTextField?.removeFromSuperview()
      secureTextField = nil
    }
  }

  private func setPrivacyShield(enabled: Bool) {
    guard let root = window else { return }
    if enabled {
      if privacyShieldView == nil {
        let shield = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        shield.frame = root.bounds
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let label = UILabel(frame: .zero)
        label.text = "隐私保护已开启"
        label.textColor = .white
        label.font = UIFont.boldSystemFont(ofSize: 18)
        label.translatesAutoresizingMaskIntoConstraints = false
        shield.contentView.addSubview(label)
        NSLayoutConstraint.activate([
          label.centerXAnchor.constraint(equalTo: shield.contentView.centerXAnchor),
          label.centerYAnchor.constraint(equalTo: shield.contentView.centerYAnchor)
        ])
        privacyShieldView = shield
      }
      if let shield = privacyShieldView, shield.superview == nil {
        root.addSubview(shield)
      }
    } else {
      privacyShieldView?.removeFromSuperview()
    }
  }

  private func totalStorageBytes() throws -> Int64 {
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let values = try home.resourceValues(forKeys: [.volumeTotalCapacityKey])
    return Int64(values.volumeTotalCapacity ?? 0)
  }

  private func appStorageBytes() throws -> Int64 {
    let urls = [
      URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents"),
      URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library"),
      URL(fileURLWithPath: NSTemporaryDirectory())
    ]
    return try urls.reduce(Int64(0)) { total, url in
      total + (try folderSize(url))
    }
  }

  private func folderSize(_ url: URL) throws -> Int64 {
    let manager = FileManager.default
    guard manager.fileExists(atPath: url.path) else { return 0 }
    let resourceKeys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
    guard let enumerator = manager.enumerator(
      at: url,
      includingPropertiesForKeys: Array(resourceKeys),
      options: [.skipsHiddenFiles],
      errorHandler: nil
    ) else {
      return 0
    }
    var total = Int64(0)
    for case let fileURL as URL in enumerator {
      let values = try fileURL.resourceValues(forKeys: resourceKeys)
      if values.isRegularFile == true {
        total += Int64(values.fileSize ?? 0)
      }
    }
    return total
  }

  private func availableBiometrics() -> [String] {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
      return []
    }
    switch context.biometryType {
    case .faceID:
      return ["面容"]
    case .touchID:
      return ["指纹"]
    default:
      return ["系统生物识别"]
    }
  }

  private func authenticateBiometric(reason: String, result: @escaping FlutterResult) {
    let context = LAContext()
    var error: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
      result(false)
      return
    }
    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, _ in
      DispatchQueue.main.async {
        result(success)
      }
    }
  }

  @objc private func userDidTakeScreenshot() {
    screenSecurityChannel?.invokeMethod("userDidTakeScreenshot", arguments: nil)
  }

  @objc private func screenCaptureChanged() {
    pushCaptureState()
  }

  private func pushCaptureState() {
    screenSecurityChannel?.invokeMethod(
      "screenCaptureChanged",
      arguments: ["isCaptured": UIScreen.main.isCaptured]
    )
  }

  private func performInstallReinstallCheckAndCleanupIfNeeded() {
    let defaults = UserDefaults.standard
    let hasRunKey = "com.e2eechat.hasRunBefore"
    let hasRun = defaults.bool(forKey: hasRunKey)

    // Keychain marker key
    let markerAccount = "com.e2eechat.install_marker"

    let markerExists = keychainItemExists(account: markerAccount)

    if !hasRun {
      // First launch after install (or reinstall). We will clear sensitive storages
      // so the app behaves as a fresh install.
      // Clear Keychain (this also clears flutter_secure_storage entries)
      clearAllKeychainItems()

      // Clear UserDefaults (SharedPreferences)
      if let bundle = Bundle.main.bundleIdentifier {
        defaults.removePersistentDomain(forName: bundle)
      }

      // Clear WebView cookies & website data
      clearWebviewData()

      // Recreate a fresh install marker in Keychain so future reinstalls can be detected
      setKeychainMarker(account: markerAccount)

      // Mark that the app has completed its first-run cleanup
      defaults.set(true, forKey: hasRunKey)
      defaults.synchronize()
      return
    }

    // If hasRun == true but marker missing, ensure marker present for future detection
    if !markerExists {
      setKeychainMarker(account: markerAccount)
    }
  }

  private func keychainItemExists(account: String) -> Bool {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrAccount as String: account,
      kSecReturnAttributes as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    return status == errSecSuccess
  }

  private func setKeychainMarker(account: String) {
    guard let data = UUID().uuidString.data(using: .utf8) else { return }
    // Remove any existing marker first
    let delQuery: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrAccount as String: account]
    SecItemDelete(delQuery as CFDictionary)

    let addQuery: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrAccount as String: account,
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
    ]
    SecItemAdd(addQuery as CFDictionary, nil)
  }

  private func clearAllKeychainItems() {
    let secClasses: [CFString] = [kSecClassGenericPassword, kSecClassInternetPassword, kSecClassCertificate, kSecClassKey, kSecClassIdentity]
    for secClass in secClasses {
      let query: [String: Any] = [kSecClass as String: secClass]
      SecItemDelete(query as CFDictionary)
    }
  }

  private func clearWebviewData() {
    // Clear WKWebView data (cookies, caches, local storage)
    let types = WKWebsiteDataStore.allWebsiteDataTypes()
    let since = Date(timeIntervalSince1970: 0)
    WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: since) {
      // completed
    }

    // Also clear HTTPCookieStorage
    let cookieStore = HTTPCookieStorage.shared
    if let cookies = cookieStore.cookies {
      for cookie in cookies {
        cookieStore.deleteCookie(cookie)
      }
    }
  }
}
