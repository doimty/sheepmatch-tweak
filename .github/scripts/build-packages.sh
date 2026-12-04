#!/usr/bin/env bash
set -euo pipefail

rm -rf packages
mkdir -p packages

# 包名取自 control；每次构建只产生一个新 .deb，用包名前缀匹配它。
# 旧写法 mv packages/*.deb 会在第二个包起同时命中已改名的 pkg-*.deb，
# mv 因“目标不是目录”静默失败（2>/dev/null || true 把它藏起来了），
# 导致三个包混用原始文件名，且 roothide 与 rootful 同名会互相覆盖。
pkg_name=$(awk -F': *' '$1 == "Package" { print $2; exit }' control)
[[ -z "$pkg_name" ]] && { echo "no Package in control" >&2; exit 1; }

echo "### roothide"
THEOS_PACKAGE_SCHEME=roothide make package FINALPACKAGE=1 DEBUG=0
mv "packages/${pkg_name}_"*_iphoneos-arm64e.deb packages/pkg-roothide.deb

echo "### rootless"
make clean >/dev/null 2>&1 || true
THEOS_PACKAGE_SCHEME=rootless make package FINALPACKAGE=1 DEBUG=0
mv "packages/${pkg_name}_"*_iphoneos-arm64.deb packages/pkg-rootless.deb

echo "### rootful"
make clean >/dev/null 2>&1 || true
make package FINALPACKAGE=1 DEBUG=0
mv "packages/${pkg_name}_"*_iphoneos-arm64e.deb packages/pkg-rootful.deb

# 校验（只读，不改包）：dylib 不得再链接绝对路径的 CydiaSubstrate。
# Tweak.x 已改为运行时 dlopen/dlsym 解析 MSHookFunction，不再链接 substrate，
# 所以正常情况下这里全部是 replaced 0；一旦某次改动重新引入了链接期依赖，
# --check 会直接让构建失败，而不是静默打出一个 roothide 装不上的包。
# 注意：不要在这里“解包—改 dylib—重打包”。旧的重打包逻辑是坏的：
# data.tar.gz 已存在导致 gzip 拒绝覆盖、rm -f data.tar.* 会删掉刚打好的包、
# ./control 从未从 control.tar 里解出来导致 tar 失败、最后也没有 ar 回组装，
# 而 rm -f "$OLDPWD/$deb" 已经先把原包删了——整段就是删包再以 exit 1 退出。
echo "### verify: no absolute CydiaSubstrate path in any dylib"
for deb in packages/*.deb; do
  echo "--- $deb"
  work=$(mktemp -d)
  ( cd "$work" && ar x "$OLDPWD/$deb" )
  tar xf "$work"/data.tar.* -C "$work"
  find "$work" -name '*.dylib' -print0 | while IFS= read -r -d '' dylib; do
    python3 .github/scripts/fix-roothide-deps.py --check "$dylib"
  done
  rm -rf "$work"
done

ls -la packages
