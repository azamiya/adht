import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    SigningExpiryBadge.shared.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    SigningExpiryBadge.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())
  }
}

/// 署名期限バッジ（仕様 §2.7、v2.1）。
/// 無料 Personal Team 署名は 7 日で切れるので、アプリアイコンのバッジに
/// 「署名が切れるまでの残り日数」を常時表示する。
///
/// - 期限はアプリに埋め込まれた署名ファイル（embedded.mobileprovision）から読む。
/// - 残り日数は日付単位（期限日の日付 − 今日の日付）。入れ直さないといけない
///   期限日が 0 になる（v2.2）。iOS は 0 のバッジを表示できないので、その日はバッジが消える。
/// - アプリが前面に来るたびに、いまの残り日数をバッジに設定し、期限日までの
///   毎日 0:00 に「バッジの数字だけを変えるローカル通知」を予約し直す
///   （アプリを開かなくても毎日数字が減る）。バナー・音は出さない。
/// - 期限が取れない環境（シミュレータ、App Store / TestFlight 配布）では何もしない。
final class SigningExpiryBadge: NSObject, UNUserNotificationCenterDelegate {
  static let shared = SigningExpiryBadge()

  private static let idPrefix = "adht.signing-expiry."
  private var channel: FlutterMethodChannel?

  /// 署名の有効期限。取れなければ nil（＝機能無効）。
  private(set) lazy var expiry: Date? = SigningExpiryBadge.readExpiry()

  func start() {
    guard expiry != nil else { return }
    UNUserNotificationCenter.current().delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(refresh),
      name: UIApplication.didBecomeActiveNotification, object: nil)
    refresh()
  }

  /// 設定画面の表示用（Dart 側: lib/signing_expiry.dart）
  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "adht/signing", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "status" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self, let expiry = self.expiry else {
        result(nil)
        return
      }
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let allowed =
          settings.authorizationStatus == .authorized && settings.badgeSetting == .enabled
        DispatchQueue.main.async {
          result([
            "expiryMs": Int64(expiry.timeIntervalSince1970 * 1000),
            "badgeAllowed": allowed,
          ])
        }
      }
    }
    self.channel = channel
  }

  /// 残り日数 = 期限日の日付 − 今日の日付（日付単位、v2.2）。
  /// 入れ直さないといけない期限日が 0。期限日を過ぎても 0。
  static func daysLeft(until expiry: Date, from now: Date = Date()) -> Int {
    let calendar = Calendar.current
    let days = calendar.dateComponents(
      [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiry)
    ).day ?? 0
    return max(0, days)
  }

  @objc func refresh() {
    guard let expiry = expiry else { return }
    let center = UNUserNotificationCenter.current()
    // バッジのためだけの許可（iOS の仕様上、バッジは通知機能の一部）
    center.requestAuthorization(options: [.badge]) { granted, _ in
      guard granted else { return }
      let now = Date()
      let days = SigningExpiryBadge.daysLeft(until: expiry, from: now)
      DispatchQueue.main.async {
        if #available(iOS 16.0, *) {
          center.setBadgeCount(days)
        } else {
          UIApplication.shared.applicationIconBadgeNumber = days
        }
      }
      // 予約を作り直す: 明日から期限日までの毎日 0:00 に、その日の残り日数をバッジにする
      // （期限日の 0:00 は 0 = バッジを消す）
      center.getPendingNotificationRequests { pending in
        let old = pending.map(\.identifier).filter { $0.hasPrefix(SigningExpiryBadge.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard days > 0 else { return }
        let calendar = Calendar.current
        let expiryDay = calendar.startOfDay(for: expiry)
        for k in 0..<days {
          guard let day = calendar.date(byAdding: .day, value: -k, to: expiryDay) else { continue }
          var at = calendar.dateComponents([.year, .month, .day], from: day)
          at.hour = 0
          at.minute = 0
          let content = UNMutableNotificationContent()
          content.badge = NSNumber(value: k) // タイトル・本文・音なし → バッジだけ変わる
          let request = UNNotificationRequest(
            identifier: "\(SigningExpiryBadge.idPrefix)\(k)",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false))
          center.add(request)
        }
      }
    }
  }

  /// アプリを開いている最中に境界をまたいだ場合もバッジだけ更新する（バナー・音なし）
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.badge])
  }

  private static func readExpiry() -> Date? {
    #if targetEnvironment(simulator)
      // 動作確認用: シミュレータには署名ファイルが無いので、環境変数で擬似的な期限を与える
      // （例: SIMCTL_CHILD_ADHT_FAKE_EXPIRY_SECONDS=86520 xcrun simctl launch ...）。未指定なら機能無効。
      if let raw = ProcessInfo.processInfo.environment["ADHT_FAKE_EXPIRY_SECONDS"],
        let seconds = Double(raw)
      {
        return Date().addingTimeInterval(seconds)
      }
      return nil
    #else
      // embedded.mobileprovision は CMS 署名されたバイナリの中に plist（XML）が埋まっている
      guard
        let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
        let data = FileManager.default.contents(atPath: path),
        let start = data.range(of: Data("<?xml".utf8)),
        let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
        let plist = try? PropertyListSerialization.propertyList(
          from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil)
          as? [String: Any]
      else { return nil }
      return plist["ExpirationDate"] as? Date
    #endif
  }
}
