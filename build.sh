#!/bin/bash
set -euo pipefail

# FanControl Build Script
# Usage: ./build.sh [--install]

APP_NAME="FanControl"
BUILD_DIR="build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
INSTALL_DIR="/Applications"

SOURCES=(
    "FanControl/SMCService.swift"
    "FanControl/HIDSensorService.swift"
    "FanControl/HelperClient.swift"
    "FanControl/FanManager.swift"
    "FanControl/PopoverView.swift"
    "FanControl/AppDelegate.swift"
    "FanControl/main.swift"
)

HELPER_SOURCES=(
    "FanControl/SMCService.swift"
    "FanControl/FanControlHelper.swift"
)

echo "╔══════════════════════════════════════╗"
echo "║     Fan Control — Build Script       ║"
echo "╚══════════════════════════════════════╝"
echo ""

# Clean
echo "→ Cleaning build directory..."
rm -rf "${BUILD_DIR}"

# Create .app bundle structure
echo "→ Creating app bundle..."
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"
mkdir -p "${BUILD_DIR}/ModuleCache"

# Copy Info.plist
cp Info.plist "${APP_BUNDLE}/Contents/"

# Generate .icns if iconset exists and iconutil is available
if [ -d "AppIcon.iconset" ] && command -v iconutil &>/dev/null; then
    echo "→ Generating app icon..."
    iconutil -c icns "AppIcon.iconset" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
elif [ -f "AppIcon.icns" ]; then
    echo "→ Copying app icon..."
    cp "AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/"
fi

# Detect architecture
ARCH=$(uname -m)
echo "→ Building for ${ARCH}..."

# Compile
echo "→ Compiling Swift sources..."
swiftc \
    -target "${ARCH}-apple-macosx12.0" \
    -module-cache-path "${BUILD_DIR}/ModuleCache" \
    -O \
    -framework IOKit \
    -framework Cocoa \
    -framework SwiftUI \
    -o "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" \
    "${SOURCES[@]}"

echo "→ Compiling privileged helper..."
swiftc \
    -target "${ARCH}-apple-macosx12.0" \
    -module-cache-path "${BUILD_DIR}/ModuleCache" \
    -O \
    -framework IOKit \
    -o "${BUILD_DIR}/FanControlHelper" \
    "${HELPER_SOURCES[@]}"

echo "→ Build complete: ${APP_BUNDLE}"
echo ""

# Optional install
if [[ "${1:-}" == "--install" ]]; then
    echo "→ Installing to ${INSTALL_DIR}..."
    cp -R "${APP_BUNDLE}" "${INSTALL_DIR}/"
    echo "→ Installed! Run from Applications or:"
    echo "  open -a FanControl"
    echo ""
fi

# Print usage
echo "╔══════════════════════════════════════╗"
echo "║  Usage                               ║"
echo "╠══════════════════════════════════════╣"
echo "║                                      ║"
echo "║  View and control Apple Silicon fans:║"
echo "║    open ${APP_BUNDLE}                ║"
echo "║                                      ║"
echo "║  Manual fan control is clamped to    ║"
echo "║  the SMC-reported min/max RPM range. ║"
echo "║                                      ║"
echo "║  Install to /Applications:           ║"
echo "║    ./build.sh --install              ║"
echo "║                                      ║"
echo "║  Install root helper for control:    ║"
echo "║    sudo ./install-helper.sh          ║"
echo "║                                      ║"
echo "╚══════════════════════════════════════╝"
