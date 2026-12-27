#!/bin/bash
# After Theos's `make package` (the Makefile's after-package): from the app
# Theos staged, signed for the deb,
#
#   build/ru.computershik.renpy_<v>_iphoneos-arm64.deb   the rootless deb:
#       arm64 alone (rootless jailbreaks are iOS 15 and later), in /var/jb
#   build/RenPy.ipa   both slices, each with its own entitlements, for
#       TrollStore, AppSync or a signing service
#   build/RenPy-arm64.ipa   the same with the 64-bit slice alone
#
# and checks every package's executable: what each slice imports is in
# its first iOS, each asks for no more than that iOS, and each carries
# every signature iOS 5 to 26 asks for.
#
#   bash tools/package.sh STAGING VERSION
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAGING="$1"
VERSION="$2"
cd "$ROOT"
TC="$RENPY_IOS_TC"
APP="$STAGING/Applications/RenPy.app"
DEB="build/ru.computershik.renpy_${VERSION}_iphoneos-arm.deb"
[ -f "$APP/RenPy" ] && [ -f "$DEB" ] || { echo "package.sh: no staged app or no deb for $VERSION" >&2; exit 1; }

WORK="$RENPY_IOS_CACHE/package"
rm -rf "$WORK" && mkdir -p "$WORK"

# The checks look at each slice by itself.
"$TC/lipo" "$APP/RenPy" -thin armv7 -output "$WORK/RenPy-armv7"
"$TC/lipo" "$APP/RenPy" -thin arm64 -output "$WORK/RenPy-arm64"

# A copy of the staged app at `$1`, with the executable `$2` signed with
# the entitlements `$3` (none: it is signed already); the tree 644 and 755, the executable 755.
copy_app() {
  mkdir -p "$1"
  cp -R "$APP/." "$1/"
  cp "$2" "$1/RenPy"
  [ -z "$3" ] || "$TC/ldid" "-S$3" "$1/RenPy"
  find "$1" -type d -exec chmod 755 {} +
  find "$1" -type f -exec chmod 644 {} +
  chmod 755 "$1/RenPy"
}

# The rootless deb.
R="$WORK/rootless"
copy_app "$R/var/jb/Applications/RenPy.app" "$WORK/RenPy-arm64" app/entitlements-deb.plist
mkdir -p "$R/DEBIAN"
sed -e "s/^Version:.*/Version: $VERSION/" \
    -e "s/^Architecture:.*/Architecture: iphoneos-arm64/" \
    -e "s/^Depends:.*/Depends: firmware (>= 15.0)/" control > "$R/DEBIAN/control"
cp app/postinst-rootless "$R/DEBIAN/postinst"
chmod 755 "$R/DEBIAN" "$R/DEBIAN/postinst"
chmod 644 "$R/DEBIAN/control"
ROOTLESS="build/ru.computershik.renpy_${VERSION}_iphoneos-arm64.deb"
dpkg-deb --root-owner-group -Zxz -b "$R" "$ROOTLESS" > /dev/null

# The ipas. The slices are signed apart: what a 64-bit iOS asks of an app
# outside the sandbox, an iOS 5 or 6 has no use for.
for s in armv7:entitlements-ipa arm64:entitlements-ipa-arm64; do
  cp "$WORK/RenPy-${s%%:*}" "$WORK/ipa-${s%%:*}"
  "$TC/ldid" "-Sapp/${s#*:}.plist" "$WORK/ipa-${s%%:*}"
done
"$TC/lipo" -create "$WORK/ipa-armv7" "$WORK/ipa-arm64" -output "$WORK/ipa-fat"
I="$WORK/ipa"
I64="$WORK/ipa64"
copy_app "$I/Payload/RenPy.app" "$WORK/ipa-fat" ""
copy_app "$I64/Payload/RenPy.app" "$WORK/ipa-arm64" ""
rm -f build/RenPy.ipa build/RenPy-arm64.ipa
(cd "$I" && zip -qry "$ROOT/build/RenPy.ipa" Payload)
(cd "$I64" && zip -qry "$ROOT/build/RenPy-arm64.ipa" Payload)

# What each slice imports is in its first iOS (5.1's SDK for armv7, 7.1's
# for arm64), and it asks for no more than that iOS.
python3 tools/check-imports.py "$WORK/RenPy-armv7" "$RENPY_IOS_SDK_OLD"
python3 tools/check-imports.py "$WORK/RenPy-arm64" "$RENPY_IOS_SDK_OLD64"
min_ios() {
  "$TC/otool" -l "$1" | awk '/LC_VERSION_MIN_IPHONEOS/ { v = 1 } v && $1 == "version" { print $2; exit }'
}
for s in armv7:5.0 arm64:7.0; do
  got="$(min_ios "$WORK/RenPy-${s%%:*}")"
  [ "$got" = "${s#*:}" ] || { echo "the ${s%%:*} slice asks for iOS $got, not ${s#*:}" >&2; exit 1; }
done
echo "ok: the slices ask for iOS 5.0 (armv7) and 7.0 (arm64)"

# Every slice carries every signature.
python3 tools/check-signature.py "$APP/RenPy" --entitlements --slices armv7,arm64
python3 tools/check-signature.py "$I/Payload/RenPy.app/RenPy" --entitlements --slices armv7,arm64
python3 tools/check-signature.py "$I64/Payload/RenPy.app/RenPy" --entitlements --slices arm64
python3 tools/check-signature.py "$R/var/jb/Applications/RenPy.app/RenPy" --entitlements --slices arm64

ls -la "$DEB" "$ROOTLESS" build/RenPy.ipa build/RenPy-arm64.ipa
