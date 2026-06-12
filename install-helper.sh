#!/bin/bash
set -euo pipefail

HELPER_ID="com.local.fancontrol.helper"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILT_HELPER=""
HELPER_CANDIDATES=(
    "${PROJECT_DIR}/build/FanControlHelper"
    "${PROJECT_DIR}/FanControlHelper"
)
HELPER_PATH="/Library/PrivilegedHelperTools/${HELPER_ID}"
PLIST_PATH="/Library/LaunchDaemons/${HELPER_ID}.plist"

if [[ $EUID -ne 0 ]]; then
    echo "Error: this script must be run as root."
    echo "  sudo ./install-helper.sh"
    exit 1
fi

for candidate in "${HELPER_CANDIDATES[@]}"; do
    if [[ -x "${candidate}" ]]; then
        BUILT_HELPER="${candidate}"
        break
    fi
done

if [[ -z "${BUILT_HELPER}" ]]; then
    echo "Error: helper binary not found."
    echo "Run ./build.sh first, or use the packaged DMG."
    exit 1
fi

echo "Installing FanControl privileged helper..."

install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
install -o root -g wheel -m 755 "${BUILT_HELPER}" "${HELPER_PATH}"

cat > "${PLIST_PATH}" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${HELPER_ID}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${HELPER_PATH}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>/var/log/fancontrol-helper.log</string>
    <key>StandardErrorPath</key>
    <string>/var/log/fancontrol-helper.err</string>
</dict>
</plist>
PLIST

chmod 644 "${PLIST_PATH}"
chown root:wheel "${PLIST_PATH}"

launchctl bootout "system/${HELPER_ID}" >/dev/null 2>&1 || true
launchctl bootstrap system "${PLIST_PATH}"
launchctl kickstart -k "system/${HELPER_ID}"

echo "Helper installed and started."
echo ""
echo "Status:"
launchctl print "system/${HELPER_ID}" | sed -n '1,20p'
echo ""
echo "To uninstall:"
echo "  sudo launchctl bootout system/${HELPER_ID}"
echo "  sudo rm ${PLIST_PATH} ${HELPER_PATH}"
