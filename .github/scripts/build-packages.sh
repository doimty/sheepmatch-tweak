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

ls -la packages
