#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "This build requires a macOS runner with Xcode." >&2; exit 1; }
xcodebuild -version
flutter --version
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build ios --release --no-codesign --no-pub

app=build/ios/iphoneos/Runner.app
test -s "$app/Info.plist"
plutil -lint "$app/Info.plist"
test "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$app/Info.plist")" = iPhoneOS
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = dev.cocopersonal.coco
for binary in Runner Frameworks/App.framework/App Frameworks/Flutter.framework/Flutter; do
  xcrun lipo "$app/$binary" -verify_arch arm64
done
test -s "$app/Frameworks/App.framework/flutter_assets/assets/mascot/idle.png"
out="$PWD/build/ipa"
mkdir -p "$out"
work="$(mktemp -d "$out/pack.XXXXXXXX")"
mkdir "$work/Payload"
ditto "$app" "$work/Payload/Runner.app"
(cd "$work" && ditto -c -k --norsrc --keepParent Payload Coco-unsigned.ipa)
cd "$out"
mv "$work/Coco-unsigned.ipa" .
unzip -tq Coco-unsigned.ipa
unzip -p Coco-unsigned.ipa Payload/Runner.app/Runner | cmp - "$work/Payload/Runner.app/Runner"
shasum -a 256 Coco-unsigned.ipa | tee Coco-unsigned.ipa.sha256
