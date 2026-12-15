import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../signing_expiry.dart';
import '../store/app_store.dart';
import '../ui/style.dart';

/// アプリのバージョン（SemVer 2.0.0、仕様書とメジャー.マイナーを揃える。pubspec.yaml と同期）
const String kAppVersion = '2.2.0';

/// ④ 設定: JSONインポート/エクスポート（仕様 §2.4）とバージョン表示。
/// v2.0: 口調・ブリーフィング時刻の設定は廃止。
/// v2.1: 署名の有効期限と残り日数を表示（仕様 §2.7）。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});

  final AppStore store;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  final _ioController = TextEditingController();

  /// 署名期限（仕様 §2.7）。取れない環境では null のまま → 項目を出さない
  SigningStatus? _signing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSigning();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 前面に戻ったら残り日数・許可状態を取り直す
    if (state == AppLifecycleState.resumed) _loadSigning();
  }

  Future<void> _loadSigning() async {
    final status = await SigningStatus.load();
    if (mounted) setState(() => _signing = status);
  }

  Widget _signingGroup(SigningStatus s) {
    const wd = ['月', '火', '水', '木', '金', '土', '日'];
    final e = s.expiry;
    final time = '${e.hour}:${e.minute.toString().padLeft(2, '0')}';
    final date = '${e.month}/${e.day}(${wd[e.weekday - 1]}) $time';
    return _group(
      label: '署名の有効期限',
      children: [
        const SizedBox(height: 8),
        Text(s.expired ? '$date に切れました' : '$date まで',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(
          s.expired
              ? '実機ビルドで入れ直してください'
              : s.daysLeft == 0
                  // 期限日当日。iOS は 0 のバッジを表示できないので、バッジは消えている
                  ? 'あと 0 日（今日 $time に切れます。今日中に入れ直してください）'
                  : s.badgeAllowed
                      ? 'あと ${s.daysLeft} 日（アイコンのバッジにも表示中）'
                      : 'あと ${s.daysLeft} 日',
          style: const TextStyle(fontSize: 12.5, color: AdhtColors.muted),
        ),
        const SizedBox(height: 8),
        Text(
          s.badgeAllowed
              ? 'アプリアイコンのバッジに残り日数を表示します。バッジが消えた日（あと 0 日）が、入れ直さないといけない日です（バナー・音は出しません）'
              : 'アイコンのバッジは通知の許可が無いため表示されません。iPhone の 設定 > 通知 > Adht で「バッジ」をオンにすると表示されます',
          style: const TextStyle(
              fontSize: 12, height: 1.6, color: AdhtColors.muted),
        ),
      ],
    );
  }
  String _ioStatus = '';
  bool _ioError = false;

  AppStore get store => widget.store;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ioController.dispose();
    super.dispose();
  }

  void _setStatus(String msg, {bool error = false}) {
    setState(() {
      _ioStatus = msg;
      _ioError = error;
    });
  }

  /* ---- エクスポート（仕様 §2.4 v1.3: コピー / ファイル保存） ---- */

  Future<void> _exportCopy() async {
    final json = store.exportJson();
    _ioController.text = json;
    await Clipboard.setData(ClipboardData(text: json));
    _setStatus('✓ ${store.tasks.length}件をクリップボードにコピーしました');
  }

  Future<void> _exportFile() async {
    try {
      final now = DateTime.now();
      final name =
          'adht-tasks-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.json';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsString(store.exportJson());
      // iOS は共有シート経由でファイル/AirDrop 等へ保存
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'application/json')]),
      );
      _setStatus('✓ ${store.tasks.length}件を $name として書き出しました');
    } catch (e) {
      _setStatus('ファイル保存に失敗しました: $e', error: true);
    }
  }

  /* ---- インポート（仕様 §2.4 v1.3: 貼り付け / ファイル選択） ---- */

  Future<void> _runImport(String raw) async {
    final result = store.parseImport(raw);
    if (result.error != null) {
      _setStatus(result.error!, error: true);
      return;
    }
    final imported = result.tasks!;
    final ok = await showConfirmDialog(
      context,
      title: 'タスクをインポート',
      message:
          '${imported.length}件のタスクを取り込みます。\n既存の${store.tasks.length}件は置き換えられます。',
      okLabel: 'インポート',
    );
    if (!ok) {
      _setStatus('インポートをキャンセルしました');
      return;
    }
    store.importTasks(imported);
    _setStatus('✓ ${imported.length}件のタスクをインポートしました');
  }

  Future<void> _importPaste() => _runImport(_ioController.text);

  Future<void> _importFile() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null) return; // キャンセル
      final text = utf8.decode(await picked.readAsBytes());
      _ioController.text = text;
      await _runImport(text);
    } catch (e) {
      _setStatus('ファイルを読み込めませんでした: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 12),
            child: Text('設定',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
          ),
          if (_signing != null) _signingGroup(_signing!),
          _group(
            label: 'タスクのエクスポート / インポート',
            children: [
              const SizedBox(height: 4),
              const Text('バージョンアップでデータ形式が変わっても、JSONで引っ越せます',
                  style: TextStyle(
                      fontSize: 12, height: 1.6, color: AdhtColors.muted)),
              _ioLabel('📤 エクスポート'),
              Row(
                children: [
                  _ioBtn('📋 コピー', accent: true, onTap: _exportCopy),
                  const SizedBox(width: 8),
                  _ioBtn('💾 ファイル保存', accent: true, onTap: _exportFile),
                ],
              ),
              _ioLabel('📥 インポート'),
              Row(
                children: [
                  _ioBtn('📋 貼り付けを取り込む', accent: false, onTap: _importPaste),
                  const SizedBox(width: 8),
                  _ioBtn('📁 ファイルを選ぶ', accent: false, onTap: _importFile),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ioController,
                maxLines: 6,
                style: const TextStyle(
                    fontSize: 11, height: 1.5, fontFamily: 'Menlo'),
                decoration: InputDecoration(
                  hintText:
                      'コピー: ここにJSONが出ます（クリップボードにも自動コピー）\n貼り付けインポート: ここにJSONを貼って「貼り付けを取り込む」',
                  hintStyle: const TextStyle(fontSize: 11, height: 1.5),
                  filled: true,
                  fillColor: const Color(0xFFFAFAFC),
                  contentPadding: const EdgeInsets.all(10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AdhtColors.separator),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AdhtColors.separator),
                  ),
                ),
              ),
              if (_ioStatus.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_ioStatus,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _ioError ? AdhtColors.red : AdhtColors.green)),
              ],
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('ADHT v$kAppVersion',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AdhtColors.muted)),
          ),
        ],
      ),
    );
  }

  Widget _ioLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(text,
          style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AdhtColors.muted)),
    );
  }

  Widget _ioBtn(String label,
      {required bool accent, required VoidCallback onTap}) {
    return Expanded(
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: accent ? AdhtColors.accent : const Color(0xFFF0F0F5),
          foregroundColor: accent ? Colors.white : AdhtColors.text,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        ),
        onPressed: onTap,
        child: Text(label,
            style:
                const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _group({required String label, required List<Widget> children}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AdhtColors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ...children,
        ],
      ),
    );
  }
}
