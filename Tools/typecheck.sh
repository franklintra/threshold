#!/bin/bash
# Checks the types of the app and the widgets against the iOS SDK, on a Mac, without building (15 s, 300 MB).
# Usage: Tools/typecheck.sh [App|Widgets ...]
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
mods=build/typecheck
mkdir -p "$mods"
flags=(-swift-version 6 -target arm64-apple-ios26.0-simulator -sdk "$sdk" -parse-as-library)
sources=$(find ThresholdKit/Sources -name '*.swift' | sort)
sum=$(cat $sources | shasum | cut -d' ' -f1)
if [ "$(cat "$mods/kit.sum" 2>/dev/null)" != "$sum" ]; then
  # Bundle.module is made by SwiftPM: give the checker one of its own.
  echo 'import Foundation; extension Foundation.Bundle { static let module = Bundle.main }' > "$mods/bundle.swift"
  xcrun swiftc -emit-module -module-name ThresholdKit "${flags[@]}" -emit-module-path "$mods/ThresholdKit.swiftmodule" $sources "$mods/bundle.swift"
  echo "$sum" > "$mods/kit.sum"
fi
for target in "${@:-App}"; do
  extra=(); [ "$target" = Widgets ] && extra=(-application-extension)
  # The debug app also holds the widgets, for its gallery.
  more=""; [ "$target" = App ] && more=$(find Widgets -name '*.swift' ! -name ThresholdWidgets.swift ! -name TodayControl.swift)
  echo "== $target"
  xcrun swiftc -emit-sil -wmo -Onone -DDEBUG -o /dev/null -module-name "Threshold$target" "${flags[@]}" -I "$mods" ${extra[@]+"${extra[@]}"} $(find "$target" Shared -name '*.swift') $more
done
echo "TYPECHECK OK"
