#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
echo "Installing FanControl root helper..."
echo "macOS will ask for your password."
echo ""
sudo ./install-helper.sh
echo ""
echo "Done. You can close this window."
read -r -p "Press Return to exit." _
