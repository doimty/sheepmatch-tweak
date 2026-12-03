#!/usr/bin/env bash
set -euo pipefail

rm -rf packages
mkdir -p packages

echo "### roothide"
THEOS_PACKAGE_SCHEME=roothide make package FINALPACKAGE=1 DEBUG=0
mv packages/*.deb packages/pkg-roothide.deb 2>/dev/null || true

echo "### rootless"
make clean >/dev/null 2>&1 || true
THEOS_PACKAGE_SCHEME=rootless make package FINALPACKAGE=1 DEBUG=0
mv packages/*.deb packages/pkg-rootless.deb 2>/dev/null || true

echo "### rootful"
make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1 DEBUG=0
mv packages/*.deb packages/pkg-rootful.deb 2>/dev/null || true

echo "### fix deps in all built dylibs"
for deb in packages/*.deb; do
  echo "--- $deb"
  work=$(mktemp -d)
  ( cd "$work" && ar x "$OLDPWD/$deb" )
  tar xf "$work"/data.tar.* -C "$work"
  find "$work" -name '*.dylib' -print0 | while IFS= read -r -d '' dylib; do
    python3 .github/scripts/fix-roothide-deps.py "$dylib" || true
  done
  # 重新打包
  ( cd "$work" && rm -f "$OLDPWD/$deb" && tar cf data.tar --format=gnu . 2>/dev/null && gzip -9 data.tar && rm -f data.tar.* && tar cf control.tar ./control 2>/dev/null && gzip -9 control.tar )
  echo "repack skipped for $deb"
  rm -rf "$work"
done

ls -la packages
