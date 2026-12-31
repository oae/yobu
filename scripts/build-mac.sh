#!/usr/bin/env bash
# Builds Yobu for macOS 14 and later into build/mac/: Yobu.app, and Yobu.dmg, the one file that a person needs. It runs on a Mac with
# Apple's chip and makes programs for that alone. What only Linux can make has to be there already: build/mac/plugins and
# build/mac/shipped.blood, both of `scripts/build-plugins.sh mac`.
# YOBU_SIGN is the name of a certificate; without it Yobu is signed by nobody.
# `build-mac.sh plug` makes nothing but build/yobu-plug, which the tests start.
# Needs Xcode's command line tools, cmake and ninja.
set -euo pipefail
cd "$(dirname "$0")/.."

export BLOOD_QUERY_V2_COLD=${BLOOD_QUERY_V2_COLD-1} BLOOD_TOOLCHAIN_AUTO=0 MACOSX_DEPLOYMENT_TARGET=14.0
command -v blood >/dev/null 2>&1 || PATH="$HOME/.blood/bin:$PATH"
version=$(sed -n 's/^pub const RELEASE: str = "\(.*\)"$/\1/p' pkg/base/paths.blood)
out=build/mac app=build/mac/Yobu.app

# The process of a plugin is a program of its own that has the smallest part of Blood in it (native/mac.c).
plug() { # OUT
  blood build pkg/plug --emit staticlib --opt s -o "$1.a"
  # Blood writes the newest macOS into the parts of an archive, which ld would say of each: -w.
  clang -std=gnu17 -O2 -Wall -Wextra -Werror -mgeneral-regs-only -fno-stack-protector -fno-jump-tables pkg/plug/native/mac.c "$1.a" -lsandbox -Wl,-dead_strip,-w -o "$1"
  rm "$1.a"
}
if [[ ${1:-} == plug ]]; then
  mkdir -p build
  plug build/yobu-plug
  exit
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/licenses" "$app/Contents/Resources/settings"

cp "$out/shipped.blood" pkg/base/
blood pkg fetch
scripts/build-ncnn.sh mac
for name in daemon shelf lens link; do
  file=yobu-$name; [[ $name != daemon ]] || file=yobu
  blood build "yobu.$name.main" --opt s -o "$app/Contents/MacOS/$file"
done
plug "$app/Contents/MacOS/yobu-plug"
strip -x "$app"/Contents/MacOS/*

cp -R "$out/plugins" "$app/Contents/Resources/"
cp config.default.toml "$app/Contents/Resources/settings/config.toml"
cp LICENSE "$app/Contents/Resources/licenses/YOBU.txt"
cp THIRD_PARTY_NOTICES.md docs/licenses/* "$app/Contents/Resources/licenses/"
cp pkg/store/native/LICENSE.txt "$app/Contents/Resources/licenses/SQLCIPHER.txt"
cp pkg/lens/models/LICENSE-ncnn.txt "$app/Contents/Resources/licenses/NCNN.txt"

# The icon, in the sizes that macOS wants.
icons="$out/Yobu.iconset"
rm -rf "$icons"; mkdir -p "$icons"
for side in 16 32 128 256 512; do
  for more in 1 2; do
    name="icon_${side}x$side"; ((more == 1)) || name+="@2x"
    sips -s format png -z $((side * more)) $((side * more)) assets/yobu.svg --out "$icons/$name.png" >/dev/null
  done
done
iconutil --convert icns --output "$app/Contents/Resources/Yobu.icns" "$icons"

cat >"$app/Contents/Info.plist" <<END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.oae.yobu</string>
  <key>CFBundleName</key><string>Yobu</string>
  <key>CFBundleDisplayName</key><string>Yobu</string>
  <key>CFBundleExecutable</key><string>yobu</string>
  <key>CFBundleIconFile</key><string>Yobu</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
</dict></plist>
END
plutil -lint -s "$app/Contents/Info.plist"

# From the inside out. Without a certificate a program is known by its content alone, and macOS asks again after each update.
sign=(codesign --force --timestamp=none --sign "${YOBU_SIGN:--}")
[[ -z ${YOBU_SIGN:-} ]] || sign=(codesign --force --timestamp --options runtime --sign "$YOBU_SIGN")
for file in yobu-shelf yobu-lens yobu-link yobu-plug; do "${sign[@]}" --identifier "io.github.oae.$file" "$app/Contents/MacOS/$file"; done
"${sign[@]}" "$app"
codesign --verify --deep --strict "$app"

box="$out/box"
rm -rf "$box"; mkdir "$box"
cp -R "$app" "$box/"
ln -s /Applications "$box/Applications"
# Something of the system can still hold the new disk for a moment, and then it says "Resource busy".
for try in 1 2 3 4 5; do
    if said=$(hdiutil create -ov -volname Yobu -srcfolder "$box" -fs APFS -format ULMO "$out/Yobu.dmg" 2>&1); then break; fi
    echo "Packing the disk image, try $try: $said" >&2
    if ((try == 5)); then exit 1; fi
    sleep $((try * 3))
done
rm -rf "$box" "$icons"
ls -l "$app"/Contents/MacOS "$out/Yobu.dmg"
