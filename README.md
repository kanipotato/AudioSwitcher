# AudioSwitcher

macOSのメニューバーからサウンド出力デバイスをワンクリックで切り替える常駐アプリ。

システム設定 → サウンド → 出力 を毎回開くのが面倒な人向け。DAC＋ヘッドホンアンプの有線イヤホン、有線スピーカー、Bluetoothスピーカー、ワイヤレスイヤホンなどを気分でサクッと切り替えられる。

## 機能

- メニューバーのヘッドホンアイコン 🎧 をクリックすると出力デバイス一覧を表示
- デバイス名を選ぶだけでデフォルト出力を即切り替え
- 現在の出力デバイスにチェックマーク表示
- メニューを開くたびにデバイス一覧を再取得するので、イヤホンの抜き差しやBluetooth機器の接続にもそのまま追従（ホットプラグ対応）
- Dockには表示されない常駐型（LSUIElement）

## 動作環境

- macOS 13以降（動作確認は macOS 26 / Apple Silicon）
- ビルドに Xcode Command Line Tools（`swiftc`）が必要

## ビルドとインストール

```sh
./build.sh
```

`swiftc` でコンパイル → ad-hoc署名 → `~/Applications/AudioSwitcher.app` に配置まで自動で行う。起動は:

```sh
open ~/Applications/AudioSwitcher.app
```

ログイン時に自動起動させる場合は、システム設定 → 一般 → ログイン項目 に `AudioSwitcher.app` を追加する。

なお、アプリ起動中に再ビルドした場合、動いているのは古いバイナリのまま。メニューの「AudioSwitcher を終了」で終了してから起動し直すと新しいビルドが反映される。

## 仕組み

- **AppKit（NSStatusItem）** でメニューバー常駐UIを構成
- **CoreAudio** を直接叩いてデバイスを操作
  - `kAudioHardwarePropertyDevices` で全デバイスを列挙し、出力ストリームを持つものだけをメニューに表示
  - `kAudioHardwarePropertyDefaultOutputDevice` の書き換えでデフォルト出力を切り替え
- 外部ツールへの依存なし。ソースは `main.swift` の1ファイルのみで、Xcodeプロジェクトも不使用

## 制限事項

- Bluetooth機器は**macOSに接続済みの状態**でないと一覧に表示されない（CoreAudioが認識するのは接続中のデバイスのみ）。未接続のBT機器は先にBluetooth接続してから選択する
- Microsoft Teams Audioなどの仮想出力デバイスも一覧に表示される（システム設定と同じ挙動）

## ライセンス

MIT
