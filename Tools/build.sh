#!/bin/zsh
# Builds Halo.app into ./build. Needs Xcode and XcodeGen (brew install xcodegen).
#   Tools/build.sh                 Release build
#   CONFIGURATION=Debug Tools/build.sh
set -euo pipefail
cd "${0:A:h}/.."
config="${CONFIGURATION:-Release}"

xcodegen generate --quiet
xcodebuild -project Halo.xcodeproj -scheme Halo -configuration "$config" \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' -quiet build

rm -rf build/Halo.app
cp -R "build/DerivedData/Build/Products/$config/Halo.app" build/Halo.app
echo "Built $(pwd)/build/Halo.app"
