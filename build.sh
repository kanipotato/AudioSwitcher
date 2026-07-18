#!/bin/zsh
# AudioSwitcher.app をビルドして ~/Applications に配置するスクリプト
set -euo pipefail
cd "$(dirname "$0")"

APP="build/AudioSwitcher.app"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 \
    -framework Cocoa -framework CoreAudio \
    main.swift -o "$APP/Contents/MacOS/AudioSwitcher"

cp Info.plist "$APP/Contents/Info.plist"

# ad-hoc署名（未署名だとmacOSが起動を渋ることがあるため）
codesign --force --sign - "$APP"

mkdir -p ~/Applications
rm -rf ~/Applications/AudioSwitcher.app
cp -R "$APP" ~/Applications/AudioSwitcher.app

echo "✅ ~/Applications/AudioSwitcher.app にインストールしたよ"
