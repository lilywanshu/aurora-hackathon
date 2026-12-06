#!/bin/sh
set -eu

desktop_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
bundle="${AURORA_DESKTOP_BUNDLE:-$desktop_dir/build/Aurora Buddy.app}"
architecture="${AURORA_DESKTOP_ARCH:-$(/usr/bin/uname -m)}"

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
/usr/bin/xcrun swiftc -O -parse-as-library -target "$architecture-apple-macosx13.0" \
  "$desktop_dir/main.swift" "$desktop_dir/PetMotion.swift" "$desktop_dir/WorkPet.swift" \
  "$desktop_dir/WorkKeyboard.swift" "$desktop_dir/KanshanWorkCostume.swift" \
  "$desktop_dir/DesktopChat.swift" "$desktop_dir/DesktopAccount.swift" "$desktop_dir/CompanionTools.swift" \
  "$desktop_dir/CompanionShortcutArt.swift" "$desktop_dir/DesktopWardrobe.swift" "$desktop_dir/CloudPet.swift" \
  -o "$bundle/Contents/MacOS/AuroraBuddy"
cp "$desktop_dir/Info.plist" "$bundle/Contents/Info.plist"
if [ "${AURORA_DESKTOP_HOSTED_PREVIEW:-0}" = 1 ]; then
  /usr/libexec/PlistBuddy -c 'Add :AuroraHostedPreview bool true' "$bundle/Contents/Info.plist"
fi
cp "$desktop_dir"/../demo/assets/kanshan-* "$bundle/Contents/Resources/"
cp "$desktop_dir/assets/kanshan-official-turnaround.jpg" "$bundle/Contents/Resources/"
mkdir -p "$bundle/Contents/Resources/wardrobe"
cp "$desktop_dir/../demo/assets/wardrobe/"*.webp "$bundle/Contents/Resources/wardrobe/"
mkdir -p "$bundle/Contents/Resources/sleep-wardrobe"
cp "$desktop_dir/assets/sleep-wardrobe/"*.png "$bundle/Contents/Resources/sleep-wardrobe/"
mkdir -p "$bundle/Contents/Resources/resting"
cp "$desktop_dir/assets/resting/"*.png "$bundle/Contents/Resources/resting/"
/usr/bin/codesign --force --sign - "$bundle"
printf '%s\n' "$bundle"
