# ADHT — Flutter アプリ本体

ADHT（Attention Deficit Hyperactivity Todo）の Flutter アプリ。
仕様書は [../docs/index.html](../docs/index.html)、デザインの正は [../docs/prototype/](../docs/prototype/) を参照。
開発フロー（仕様・プロトタイプ更新 → レビュー → 指示後にアプリ化）は [../CLAUDE.md](../CLAUDE.md) に従う。

## 事前準備

1. Flutter SDK（stable）と Xcode をインストールし、`flutter doctor` でエラーがないことを確認する
2. Gemini API キーを設定する（空のままでもモック AI で動く）

   ```bash
   cp lib/secrets.example.dart lib/secrets.dart
   # lib/secrets.dart の geminiApiKey に Google AI Studio で取得したキーを設定
   ```

   `lib/secrets.dart` は .gitignore 済み。**絶対にコミットしない**。
   コミット前に `git check-ignore app/lib/secrets.dart` で確認する

3. 依存パッケージを取得する

   ```bash
   flutter pub get
   ```

## 静的チェック

```bash
flutter analyze
```

## シミュレータで動かす

iPhone 17 / iOS 26.5 シミュレータ（デバイス ID `FF806DBF-727C-4875-83DD-C5114BF80DB9`）を使う。

```bash
flutter build ios --simulator
xcrun simctl boot FF806DBF-727C-4875-83DD-C5114BF80DB9   # 起動していなければ
xcrun simctl install FF806DBF-727C-4875-83DD-C5114BF80DB9 build/ios/iphonesimulator/Runner.app
xcrun simctl launch FF806DBF-727C-4875-83DD-C5114BF80DB9 com.adawarp.adht1
```

シミュレータ一覧は `xcrun simctl list devices` で確認できる。

## 実機ビルド（iPhone）

### 署名の設定

- Bundle ID: `com.adawarp.adht1`
- 署名: 無料の Personal Team `7C4296689U`（`ios/Runner.xcodeproj` に設定済み）
- 無料 Personal Team のプロビジョニングプロファイルは **7日で期限切れ**になる。
  期限が切れるとアプリが起動しなくなるので、下記の手順で再インストールすれば復活する
- 別の Apple ID で署名する場合は `open ios/Runner.xcworkspace` で Xcode を開き、
  Runner ターゲットの Signing & Capabilities で Team を変更する

### 実機の準備（初回のみ）

1. iPhone を Mac に USB で接続し、「このコンピュータを信頼」を許可する
2. iPhone の 設定 > プライバシーとセキュリティ > デベロッパモード をオンにする（再起動が必要）
3. 初回インストール後、設定 > 一般 > VPNとデバイス管理 で開発者 App を「信頼」する

### ビルドとインストール

接続済みデバイスの一覧とデバイス ID を確認する。

```bash
flutter devices
```

開発機（AdaiPhone / iPhone 17e、デバイス ID `00008150-001931640A7B401C`）へリリースビルドをインストールして起動する。
**iPhone はロックを解除した状態**で実行すること。

```bash
flutter run --release -d 00008150-001931640A7B401C
```

デバッグビルドでホットリロードを使いたい場合は `--release` を外す。

```bash
flutter run -d 00008150-001931640A7B401C
```

インストールだけ行い起動しない場合は、ビルドしてから `devicectl` で入れる。

```bash
flutter build ios --release
xcrun devicectl device install app --device 00008150-001931640A7B401C build/ios/iphoneos/Runner.app
```

### よくあるトラブル

| 症状 | 対処 |
| --- | --- |
| アプリが起動しなくなった（タップしても落ちる） | Personal Team の 7 日期限切れ。`flutter run --release -d <デバイスID>` で再インストール |
| `flutter devices` に実機が出ない | ロック解除・USB 再接続・デベロッパモードの有効化を確認。`xcrun devicectl list devices` でも確認できる |
| 署名エラー（No profiles / Team が見つからない） | Xcode で `ios/Runner.xcworkspace` を開き、Signing & Capabilities の Team を選び直す。Xcode > Settings > Accounts に Apple ID が登録されているか確認 |
| 「信頼されていないデベロッパ」で起動できない | iPhone の 設定 > 一般 > VPNとデバイス管理 で開発者 App を信頼する |
| CocoaPods 関連のエラー | `cd ios && pod install --repo-update` を実行してから再ビルド |

## バージョン更新

セマンティック バージョニングに従い、修正ごとに以下を揃えて更新する（詳細は [../CLAUDE.md](../CLAUDE.md)）。

- `pubspec.yaml` の `version`
- `lib/screens/settings_screen.dart` の `kAppVersion`
- 仕様書メタ情報（docs/index.html）・プロトタイプの `APP_VERSION`（docs/prototype/prototype.js）

## ディレクトリ

| パス | 内容 |
| --- | --- |
| lib/ai/ | AI 層。`AiClient` インターフェース、`GeminiAi`（本番）/ `MockAi`（フォールバック） |
| lib/models/ | データモデル |
| lib/store/ | 状態管理・永続化 |
| lib/screens/ | 各画面 |
| lib/ui/ | スタイル定義 |
