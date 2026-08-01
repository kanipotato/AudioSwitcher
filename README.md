# AudioSwitcher

macOSのメニューバーからサウンド出力デバイスをワンクリックで切り替える常駐アプリ。

システム設定 → サウンド → 出力 を毎回開くのが面倒な人向け。DAC＋ヘッドホンアンプの有線イヤホン、有線スピーカー、Bluetoothスピーカー、ワイヤレスイヤホンなどを気分でサクッと切り替えられる。

## 機能

- メニューバーのヘッドホンアイコン 🎧 をクリックすると出力デバイス一覧を表示
- デバイス名を選ぶだけでデフォルト出力を即切り替え
- 現在の出力デバイスにチェックマーク表示
- メニューを開くたびにデバイス一覧を再取得するので、イヤホンの抜き差しやBluetooth機器の接続にもそのまま追従（ホットプラグ対応）
- **アプリ起動連動の自動デバイス切替ルール**: 「Zoomが前に来たらヘッドセット」のようなルールを登録すると、対象アプリがアクティブになったとき自動でデフォルト出力を切り替える
  - メニューの「現在のアプリにルールを追加」→ 切り替え先のデバイスを選ぶだけで登録
  - 「ルールを編集...」で登録済みルールの一覧確認・削除
  - 手動でメニューからデバイスを選ぶと20分間だけ自動切替が一時停止（スヌーズ）。「自動切替」メニュー項目をクリックすると即座に解除
  - デバイスはCoreAudioの一時的なAudioDeviceIDではなくUID（永続識別子）で保存するので、再起動やデバイスの抜き差しをまたいでもルールが迷子にならない
- Dockには表示されない常駐型（LSUIElement）

## 動作環境

- macOS 13以降（動作確認は macOS 26 / Apple Silicon）
- ビルドに Swift Package Manager（Xcode Command Line Tools に同梱）が必要

## ビルドとインストール

```sh
./build.sh
```

`swift build -c release` でコンパイル → ad-hoc署名 → `~/Applications/AudioSwitcher.app` に配置まで自動で行う。起動は:

```sh
open ~/Applications/AudioSwitcher.app
```

ログイン時に自動起動させる場合は、以下のどちらかで設定する。

**方法1: システム設定から追加**（GUIで完結、手軽）

システム設定 → 一般 → ログイン項目 に `AudioSwitcher.app` を追加する。

**方法2: LaunchAgentを登録**（スクリプトで再現可能、複数台への展開向き）

```sh
cat > ~/Library/LaunchAgents/io.github.kanipotato.audioswitcher.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>io.github.kanipotato.audioswitcher</string>
    <key>ProgramArguments</key>
    <array>
        <string>$HOME/Applications/AudioSwitcher.app/Contents/MacOS/AudioSwitcher</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>
EOF
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.kanipotato.audioswitcher.plist
```

ログイン時に自動起動するようになるほか、上のコマンドを実行した時点でもすぐに起動する。解除する場合は `launchctl bootout gui/$(id -u)/io.github.kanipotato.audioswitcher` を実行してから `~/Library/LaunchAgents/io.github.kanipotato.audioswitcher.plist` を削除する。

なお、アプリ起動中に再ビルドした場合、動いているのは古いバイナリのまま。メニューの「AudioSwitcher を終了」で終了してから起動し直すと新しいビルドが反映される。

## 仕組み

- **AppKit（NSStatusItem）** でメニューバー常駐UIを構成
- **CoreAudio** を直接叩いてデバイスを操作
  - `kAudioHardwarePropertyDevices` で全デバイスを列挙し、出力ストリームを持つものだけをメニューに表示
  - `kAudioHardwarePropertyDefaultOutputDevice` の書き換えでデフォルト出力を切り替え
  - `kAudioDevicePropertyDeviceUID` でデバイスの永続識別子（UID）を取得し、自動切替ルールの保存に利用
- **NSWorkspace.didActivateApplicationNotification** でアプリ切り替えを監視し、800msデバウンス（Cmd+Tabの行き来で連発しないように）した上でルールを適用
- 外部ツールへの依存なし。Xcodeプロジェクトも不使用、**Swift Package Manager** でビルド・テストする構成
  - `Sources/AudioSwitcherCore/` : ルール保存（`RuleStore`）・自動切替の判断ロジック（`AppWatcherLogic`）など、AppKit/CoreAudioに依存しない純粋なロジック
  - `Sources/AudioSwitcher/` : `main.swift`（UI本体）、`AppWatcher.swift`（通知監視・デバウンスの配線）、`RuleEditorWindowController.swift`（ルール編集ウィンドウ）
  - `Tests/AudioSwitcherTests/` : `swift test` で実行する単体・結合テスト

## 制限事項

- Bluetooth機器は**macOSに接続済みの状態**でないと一覧に表示されない（CoreAudioが認識するのは接続中のデバイスのみ）。未接続のBT機器は先にBluetooth接続してから選択する
- Microsoft Teams Audioなどの仮想出力デバイスも一覧に表示される（システム設定と同じ挙動）
- 自動切替ルールは「対象アプリがアクティブになったら指定デバイスに切り替える」一方通行の指示のみ。ルールの無いアプリに切り替わっても元のデバイスには戻さない
- ルールの登録先デバイスが切替時に未接続の場合は何もしない（元のデバイスのまま）

## ライセンス

MIT
