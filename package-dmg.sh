#!/bin/bash
set -euo pipefail

VERSION="${1:-1.0.6}"
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
OUTPUT_DIR="${2:-${APP_DIR}/dist}"
STAMP="$(date +%Y%m%d%H%M%S)"

ROOT="/private/tmp/FanControlPkgRoot-${VERSION}-${STAMP}"
UNPACK="/private/tmp/FanControlPkgUnpack-${VERSION}-${STAMP}"
DMGROOT="/private/tmp/FanControlDMG-${VERSION}-${STAMP}"
RAW_PKG="/private/tmp/FanControl-${VERSION}-${STAMP}.pkg"
CLEAN_PKG="/private/tmp/FanControl-${VERSION}-clean-${STAMP}.pkg"
COMPONENTS="/private/tmp/FanControl-components-${VERSION}-${STAMP}.plist"
OUT="${OUTPUT_DIR}/FanControl-Installer-${VERSION}.dmg"

SOURCE_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_DIR}/Info.plist")"
SOURCE_BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${APP_DIR}/Info.plist")"
if [[ "${SOURCE_SHORT_VERSION}" != "${VERSION}" || "${SOURCE_BUILD_VERSION}" != "${VERSION}" ]]; then
    echo "Version mismatch: package=${VERSION}, app=${SOURCE_SHORT_VERSION} (${SOURCE_BUILD_VERSION})" >&2
    exit 1
fi

"${APP_DIR}/build.sh"

BUILT_SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_DIR}/build/FanControl.app/Contents/Info.plist")"
BUILT_BUILD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${APP_DIR}/build/FanControl.app/Contents/Info.plist")"
if [[ "${BUILT_SHORT_VERSION}" != "${VERSION}" || "${BUILT_BUILD_VERSION}" != "${VERSION}" ]]; then
    echo "Built app version mismatch: package=${VERSION}, app=${BUILT_SHORT_VERSION} (${BUILT_BUILD_VERSION})" >&2
    exit 1
fi

mkdir -p \
    "${ROOT}/Applications" \
    "${ROOT}/Library/PrivilegedHelperTools" \
    "${ROOT}/Library/LaunchDaemons" \
    "${UNPACK}" \
    "${DMGROOT}" \
    "${OUTPUT_DIR}"

ditto --norsrc "${APP_DIR}/build/FanControl.app" "${ROOT}/Applications/FanControl.app"
ditto --norsrc "${APP_DIR}/build/FanControlHelper" "${ROOT}/Library/PrivilegedHelperTools/com.local.fancontrol.helper"
ditto --norsrc "${APP_DIR}/pkg-assets/com.local.fancontrol.helper.plist" "${ROOT}/Library/LaunchDaemons/com.local.fancontrol.helper.plist"

xattr -cr "${ROOT}" || true
dot_clean -m "${ROOT}" || true

pkgbuild --analyze --root "${ROOT}" "${COMPONENTS}"
plutil -replace 0.BundleIsRelocatable -bool false "${COMPONENTS}"
pkgbuild \
    --root "${ROOT}" \
    --identifier com.local.fancontrol.pkg \
    --version "${VERSION}" \
    --install-location / \
    --scripts "${APP_DIR}/pkg-assets/scripts" \
    --component-plist "${COMPONENTS}" \
    "${RAW_PKG}"

(cd "${UNPACK}" && xar -xf "${RAW_PKG}")
(cd "${ROOT}" && find . -print | COPYFILE_DISABLE=1 cpio -o --format odc 2>"${UNPACK}/payload-cpio.log" | gzip -c > "${UNPACK}/Payload")
mkbom "${ROOT}" "${UNPACK}/Bom"

FILE_COUNT="$(cd "${ROOT}" && find . -print | wc -l | tr -d ' ')"
INSTALL_KB="$(du -sk "${ROOT}" | awk '{print $1}')"
perl -0pi -e "s/<payload numberOfFiles=\"\d+\" installKBytes=\"\d+\"\/>/<payload numberOfFiles=\"${FILE_COUNT}\" installKBytes=\"${INSTALL_KB}\"\/>/" "${UNPACK}/PackageInfo"

(cd "${UNPACK}" && xar -cf "${CLEAN_PKG}" --no-compress '^Payload$' --no-compress '^Scripts$' Bom Payload Scripts PackageInfo)

ditto --norsrc "${CLEAN_PKG}" "${DMGROOT}/FanControl Installer.pkg"
hdiutil create -volname "FanControl Installer" -srcfolder "${DMGROOT}" -ov -format UDZO "${OUT}"
hdiutil verify "${OUT}"

echo "Created ${OUT}"
shasum -a 256 "${OUT}"
