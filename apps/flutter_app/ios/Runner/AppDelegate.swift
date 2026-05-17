import Flutter
import UIKit
import Security
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Detect first launch after install (or reinstall) and perform cleanup.
    performInstallReinstallCheckAndCleanupIfNeeded()

    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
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
