#!/bin/zsh
# Compiles every anatomy layer (.usdz) into RealityKit's precompiled runtime format (.reality), which the
# app loads without re-processing USD on the device (USD processing took from 1 to 37 s per launch on an
# iPhone 14, depending on whether iOS still had its cache).
#
# usage: Tools/compile_reality.sh            (from the repository root)
set -e
ANATOMY="VitaScope/Resources/Anatomy"
WORK="$(mktemp -d)"
for usdz in "$ANATOMY"/*.usdz; do
  name="${usdz:t:r}"
  mkdir -p "$WORK/$name.rkassets"
  cp "$usdz" "$WORK/$name.rkassets/"
  xcrun realitytool compile --output-reality "$ANATOMY/$name.reality" \
    --platform iphoneos --deployment-target 18.0 "$WORK/$name.rkassets" >/dev/null
  echo "compiled $name.reality ($(du -h "$ANATOMY/$name.reality" | cut -f1))"
done
rm -rf "$WORK"
