#!/bin/bash
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")" && pwd)"
binary="${1:?Usage: build.sh <custom-AskHuman> <cat-app> <AskHuman-source>}"
cat_app="${2:?Missing cat launcher app}"
app_source="${3:?Missing AskHuman source}"
output="$root/release/AskHuman-Spirit-Night-1.0.1-macos-arm64"
if [[ -e "$output" ]]; then
  printf 'Output already exists; preserve or move it before building again: %s\n' "$output" >&2
  exit 1
fi
mkdir -p "$output/bin" "$output/payload/AskHuman.app/Contents/MacOS" "$output/payload/AskHuman.app/Contents/Resources" "$output/assets" "$output/source/askhuman-overrides" "$output/previews"
swiftc -O -target arm64-apple-macosx13.0 "$root/source/Installer.swift" -o "$output/bin/ThemeInstaller"
swiftc -O -target arm64-apple-macosx13.0 "$root/source/Launcher.swift" -o "$output/payload/AskHuman.app/Contents/MacOS/AskHumanLauncher"
cp "$root/source/Info.plist" "$output/payload/AskHuman.app/Contents/Info.plist"
for name in AskHuman.icns AppIconSource.png Todo0.png Todo4.png Todo5.png Todo6.png; do
  cp "$cat_app/Contents/Resources/$name" "$output/payload/AskHuman.app/Contents/Resources/$name"
done
cp "$binary" "$output/payload/AskHuman"
privacy_test="$root/tests/assert-share-privacy.cjs"
if [[ ! -f "$privacy_test" ]]; then privacy_test="$root/source/tests/assert-share-privacy.cjs"; fi
node "$privacy_test" "$output/payload/AskHuman"
/usr/bin/strip -S "$output/payload/AskHuman"
/usr/bin/codesign --force --sign - "$output/payload/AskHuman"
/usr/bin/codesign --force --sign - "$output/payload/AskHuman.app"
/usr/bin/codesign --force --sign - "$output/bin/ThemeInstaller"
cp "$root/theme.json" "$root/VERIFICATION.md" "$root/PRIVACY.md" "$root/build.sh" "$root/安装.command" "$root/卸载.command" "$root/校验.command" "$output/"
cp "$root/docs/INSTALL.md" "$output/README.md"
cp "$root/source/"*.swift "$root/source/Info.plist" "$output/source/"
mkdir -p "$output/source/tests"
test_source="$root/tests/install.test.cjs"
if [[ ! -f "$test_source" ]]; then test_source="$root/source/tests/install.test.cjs"; fi
cp "$test_source" "$output/source/tests/install.test.cjs"
cp "$privacy_test" "$output/source/tests/assert-share-privacy.cjs"
if [[ -d "$root/previews" ]]; then cp "$root/previews/"*.png "$output/previews/"; fi
cp "$app_source/LICENSE" "$output/LICENSE-AskHuman.txt"
for name in arrival-avatar.png spirit-flame.png spirit-flame-mask.svg spirit-theme.css; do
  cp "$app_source/src/views/popup/$name" "$output/assets/$name"
done
overrides=(
  src/lib/types.ts src/lib/theme.ts src/lib/theme.test.ts
  src/views/popup/InboxArrivalNotice.vue src/views/popup/usePopupCore.ts
  src/views/popup/usePopupCore.inbox.test.ts src/views/settings/GeneralTab.vue
  src/i18n/en.ts src/i18n/zh.ts
  src-tauri/src/config.rs src-tauri/src/commands.rs src-tauri/src/app/mod.rs
  src-tauri/src/app/popup_inbox.rs src-tauri/src/macos_dock_icon.rs
  docs/specs/popup-spirit-theme.md docs/specs/popup-dock-local.md
)
for name in "${overrides[@]}"; do
  mkdir -p "$output/source/askhuman-overrides/$(dirname "$name")"
  cp "$app_source/$name" "$output/source/askhuman-overrides/$name"
done
for name in arrival-avatar.png spirit-flame.png spirit-flame-mask.svg spirit-theme.css; do
  cp "$output/assets/$name" "$output/source/askhuman-overrides/src/views/popup/$name"
done
chmod 755 "$output/"*.command "$output/bin/ThemeInstaller" "$output/payload/AskHuman" "$output/payload/AskHuman.app/Contents/MacOS/AskHumanLauncher"
"$output/payload/AskHuman.app/Contents/MacOS/AskHumanLauncher" --self-test
printf 'Staging ready: %s\nAdd previews, then seal, verify and archive.\n' "$output"
