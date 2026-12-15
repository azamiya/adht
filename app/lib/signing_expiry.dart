import 'package:flutter/services.dart';

/// 署名期限（仕様 §2.7、v2.1）。
/// アイコンバッジの更新はネイティブ側（ios/Runner/AppDelegate.swift）が行う。
/// こちらは設定画面に期限と残り日数を出すための窓口。
class SigningStatus {
  const SigningStatus({required this.expiry, required this.badgeAllowed});

  final DateTime expiry;

  /// バッジ（通知）の許可があるか。無ければバッジは出ず、設定画面の表示だけになる
  final bool badgeAllowed;

  /// 残り日数 = 期限日の日付 − 今日の日付（日付単位、v2.2）。
  /// 入れ直さないといけない期限日が 0。期限日を過ぎても 0。
  static int daysLeftUntil(DateTime expiry, {DateTime? now}) {
    final n = now ?? DateTime.now();
    // UTC の日付同士で引くことで、夏時間などの影響を受けずに日数を出す
    final days = DateTime.utc(expiry.year, expiry.month, expiry.day)
        .difference(DateTime.utc(n.year, n.month, n.day))
        .inDays;
    return days < 0 ? 0 : days;
  }

  int get daysLeft => daysLeftUntil(expiry);

  bool get expired => !expiry.isAfter(DateTime.now());

  static const _channel = MethodChannel('adht/signing');

  /// 期限が取れない環境（シミュレータ、App Store / TestFlight 配布、iOS 以外）では null
  static Future<SigningStatus?> load() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('status');
      final ms = raw?['expiryMs'];
      if (ms is! int) return null;
      return SigningStatus(
        expiry: DateTime.fromMillisecondsSinceEpoch(ms),
        badgeAllowed: raw?['badgeAllowed'] == true,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
