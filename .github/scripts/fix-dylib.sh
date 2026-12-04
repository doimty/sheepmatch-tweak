#!/usr/bin/env bash
set -euo pipefail
dylib="$1"
name="$(basename "$dylib")"
echo "  fixing $dylib"
chmod 0755 "$dylib"
/usr/bin/install_name_tool -id "@rpath/${name}" "$dylib" 2>/dev/null || true
if command -v ldid >/dev/null 2>&1; then ldid -S "$dylib"; else echo "  !! ldid missing" >&2; exit 1; fi
echo "  --- deps:"
otool -L "$dylib" | tail -n +2 | sed 's/^/    /'
