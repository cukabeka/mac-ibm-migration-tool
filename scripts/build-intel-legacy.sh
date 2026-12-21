#!/usr/bin/env bash

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project="$root/migrator.xcodeproj"
scheme="Data Shift"
configuration="${CONFIGURATION:-Release}"
output="$root/build/IntelLegacy"
derived_data="$output/DerivedData"
products="$output/Products"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild is unavailable; run this script on macOS with Xcode." >&2
  exit 2
fi

rm -rf "$derived_data" "$products"
mkdir -p "$products"

xcodebuild \
  -project "$project" \
  -scheme "$scheme" \
  -configuration "$configuration" \
  -destination "platform=macOS,arch=x86_64" \
  -derivedDataPath "$derived_data" \
  clean build \
  ARCHS=x86_64 \
  ONLY_ACTIVE_ARCH=NO \
  CONFIGURATION_BUILD_DIR="$products" \
  MACOSX_DEPLOYMENT_TARGET=12.0 \
  CLANG_X86_VECTOR_INSTRUCTIONS=sse4.2 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) INTEL_LEGACY'

app="$products/$scheme.app"
binary="$app/Contents/MacOS/$scheme"
if [[ ! -x "$binary" ]]; then
  echo "error: expected executable was not produced at $binary" >&2
  exit 1
fi

architectures="$(xcrun lipo -archs "$binary")"
if [[ "$architectures" != "x86_64" ]]; then
  echo "error: Intel Legacy binary architectures are '$architectures', expected 'x86_64'" >&2
  exit 1
fi

build_version="$(xcrun vtool -show-build "$binary" 2>&1)"
echo "$build_version" | grep -Eq 'minos[[:space:]]+12\.0'

if [[ -d "$app/Contents/Frameworks" ]]; then
  native_dependencies="$(find "$app/Contents/Frameworks" \( -type f -o -type l \) -print)"
  if [[ -n "$native_dependencies" ]]; then
    echo "error: native embedded dependencies require an explicit compatibility review:" >&2
    echo "$native_dependencies" >&2
    exit 1
  fi
fi

disassembly="$output/x86_64-disassembly.txt"
xcrun otool -arch x86_64 -tvV "$binary" > "$disassembly"
if grep -Eq '([[:space:]]vzeroupper|[[:space:]]v[a-z0-9.]+[[:space:]].*%[xyz]mm[0-9]+)' "$disassembly"; then
  echo "error: AVX/AVX2/AVX-512 vector instructions were found in the Intel Legacy executable" >&2
  exit 1
fi

echo "Intel Legacy app: $app"
echo "Architectures: $architectures"
echo "Minimum macOS: 12.0"
echo "Executable is intentionally unsigned."
