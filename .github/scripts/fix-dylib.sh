#!/usr/bin/env bash
# 在 Theos stage 之后、打包之前修正 dylib：
#  1. install_name -> @rpath（roothide 可解析）
#  2. CydiaSubstrate 绝对依赖 -> @rpath
#  3. 重新签名（iOS 15 拒绝未签名 dylib）
set -euo pipefail

dylib="$1"
name="$(basename "$dylib")"

echo "  fixing $dylib"

chmod 0755 "$dylib"

/usr/bin/install_name_tool -id "@rpath/${name}" "$dylib" 2>/dev/null || true

for bad in \
  "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate" \
  "/usr/lib/libsubstrate.dylib" \
  "/var/jb/usr/lib/libsubstrate.dylib"
do
  /usr/bin/install_name_tool -change "$bad" \
    "@rpath/CydiaSubstrate.framework/CydiaSubstrate" "$dylib" 2>/dev/null || true
done

if command -v ldid >/dev/null 2>&1; then
  ldid -S "$dylib"
  echo "  signed"
else
  echo "  !! ldid missing" >&2
  exit 1
fi
