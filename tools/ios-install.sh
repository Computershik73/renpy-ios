#!/bin/bash
# Installs the newest rootful deb on the jailbroken device on USB (or at
# RENPY_IOS_DEVICE_HOST), as root with dpkg; its postinst runs uicache.
#
#   bash tools/ios-install.sh [DEB]
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tools/device.sh"
DEB="${1:-$(ls -t "$ROOT"/build/ru.computershik.renpy_*_iphoneos-arm.deb | head -1)}"
echo "installing $(basename "$DEB")"
dev_put "$DEB" /var/tmp/renpy.deb
dev_ssh 'dpkg -i /var/tmp/renpy.deb && rm -f /var/tmp/renpy.deb && dpkg -s ru.computershik.renpy | grep -E "^(Status|Version)"'
