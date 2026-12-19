#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v xcodegen >/dev/null || ! command -v iproxy >/dev/null; then
    echo "Install prerequisites with brew install xcodegen libusbmuxd"
    exit 1
fi
# Generate in a disposable copy to preserve local iPhone signing settings.
work=$(mktemp -d)
cp -R Apps Sources project.yml "$work/"
(
    cd "$work"
    xcodegen generate
    xcodebuild -quiet -project CableLab.xcodeproj -scheme CableMac -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath DerivedData \
        CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build
)
out=$(mktemp -d "$HOME/Desktop/CableLab.XXXXXX")
ditto "$work/DerivedData/Build/Products/Release/CableMac.app" "$out/CableMac.app"
echo "Drag CableMac.app from $out to Applications."
open "$out"
