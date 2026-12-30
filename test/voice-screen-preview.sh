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
# Choose a bootable device on the installed runtime, including runners where
# the only precreated simulator is incompatible with the selected Xcode.
udid=$(python3 - <<'PY'
import json, subprocess, sys

def sim(*args):
    return subprocess.run(['xcrun', 'simctl', *args], stdout=subprocess.PIPE, text=True)

inventory = json.loads(sim('list', '-j').stdout)
runtimes = [r for r in inventory['runtimes'] if r.get('isAvailable')
            and r.get('platform') == 'iOS' and r['version'].startswith('27.')]
def priority(d):
    name = d['name']
    return (name != 'iPhone 14', 'Duo' in name, name not in ('iPhone 17 Pro', 'iPhone 16 Pro', 'iPhone 16'), name)

def boot(name, uid, booted=False):
    print('Preview device:', name, uid, file=sys.stderr)
    if booted or sim('boot', uid).returncode == 0:
        print(uid)
        sys.exit(0)

for runtime in reversed(runtimes):
    rid = runtime['identifier']
    print('Preview runtime:', rid, file=sys.stderr)
    devices = inventory['devices'].get(rid, [])
    for d in sorted(devices, key=priority):
        if d.get('isAvailable', True) and d['name'].startswith('iPhone') and 'Duo' not in d['name']:
            boot(d['name'], d['udid'], d['state'] == 'Booted')
    types = runtime.get('supportedDeviceTypes') or inventory['devicetypes']
    for d in sorted(types, key=priority):
        if not d['name'].startswith('iPhone'):
            continue
        created = sim('create', 'ScreenPreview', d['identifier'], rid)
        if created.returncode == 0:
            boot(d['name'], created.stdout.strip())
sys.exit('No bootable iOS 27 iPhone simulator')
PY
)
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
for lang in zh-Hans en; do
  xcrun simctl launch --terminate-running-process "$udid" org.pokiscreen.preview -AppleLanguages "($lang)"
  sleep 5
  xcrun simctl io "$udid" screenshot "shots/ScreenBar-$lang.png" || xcrun simctl io "$udid" screenshot --display=1 "shots/ScreenBar-$lang.png"
done
