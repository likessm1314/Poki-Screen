#!/bin/bash
set -euo pipefail

selected="$(python3 scripts/release/release-toolchain.py select-xcode --manifest config/release-toolchain.json --format github-output)"
sudo xcode-select -s "$(sed -n 's/^developer-dir=//p' <<< "$selected")"
app=build/ScreenPreview.app
mkdir -p "$app" shots
src=native/ios-app
# Theme uses this shared initializer. Keep unrelated Live Activity types out of the fixture.
{ echo 'import SwiftUI'; sed -n '/^extension Color {$/,/^}/p' "$src/Shared/ActivityTheme.swift"; } > build/PreviewColor.swift
# Some simulator SDKs omit ScreenCaptureKit. Validate the device SDK independently.
printf 'import ScreenCaptureKit\n' > build/DeviceCapture.swift
xcrun --sdk iphoneos swiftc -typecheck -target arm64-apple-ios27.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" build/DeviceCapture.swift
xcrun --sdk iphonesimulator swiftc -parse-as-library -DPOKI_APP -DSCREEN_BAR_PREVIEW \
  -target "$(uname -m)-apple-ios27.0-simulator" -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  build/PreviewColor.swift "$src/Shared/Typeface.swift" "$src/Poki/App/Theme.swift" \
  "$src/Poki/Voice/VoiceScreenSharingBar.swift" test/VoiceScreenBarPreview.swift -o "$app/ScreenPreview"
cp "$src"/Shared/Fonts/*.ttf "$app/"
python3 - "$app" <<'PY'
from pathlib import Path
import json, sys, plistlib
app = Path(sys.argv[1])
info = dict(CFBundleIdentifier='org.pokiscreen.preview', CFBundleName='ScreenPreview',
            CFBundleExecutable='ScreenPreview', CFBundleVersion='1', CFBundleShortVersionString='1.0',
            CFBundlePackageType='APPL', MinimumOSVersion='27.0', UIDeviceFamily=[1],
            UILaunchScreen={}, CFBundleDevelopmentRegion='en',
            UIAppFonts=[p.name for p in app.glob('*.ttf')])
(app/'Info.plist').write_bytes(plistlib.dumps(info))
strings = json.loads(Path('native/ios-app/Shared/Localizable.xcstrings').read_text())['strings']
for lang in ['en','zh-Hans']:
    path = app/(lang+'.lproj')
    path.mkdir(exist_ok=True)
    pairs = {k:v['localizations'][lang]['stringUnit']['value'] for k,v in strings.items()
             if 'stringUnit' in v.get('localizations',{}).get(lang,{})}
    (path/'Localizable.strings').write_bytes(plistlib.dumps(pairs,fmt=plistlib.FMT_BINARY))
PY
codesign --force --sign - "$app"
runtime=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys;print([x["identifier"] for x in json.load(sys.stdin)["runtimes"] if x["isAvailable"] and x["platform"]=="iOS" and x["version"].startswith("27.")][-1])')
# Use a device supported by this runtime. The fixture constrains the controls to iPhone 14 width.
udid=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;d=[x for x in json.load(sys.stdin)["devices"].get(sys.argv[1],[]) if x["name"].startswith("iPhone") and "Duo" not in x["name"] and x["isAvailable"]];print(next((x["udid"] for x in d if x["name"]=="iPhone 14"),d[0]["udid"] if d else ""))' "$runtime")
if [ -z "$udid" ]; then
  device=$(xcrun simctl list devicetypes -j | python3 -c 'import json,sys;print([x["identifier"] for x in json.load(sys.stdin)["devicetypes"] if x["name"].startswith("iPhone") and "Pro" in x["name"] and "Max" not in x["name"]][-1])')
  udid=$(xcrun simctl create ScreenPreview "$device" "$runtime")
fi
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
for lang in zh-Hans en; do
  xcrun simctl launch --terminate-running-process "$udid" org.pokiscreen.preview -AppleLanguages "($lang)"
  sleep 5
  xcrun simctl io "$udid" screenshot "shots/ScreenBar-$lang.png" || xcrun simctl io "$udid" screenshot --display=1 "shots/ScreenBar-$lang.png"
done
