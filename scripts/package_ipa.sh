#!/usr/bin/env bash
# 把 .app 打成未签名 IPA（Payload/ 结构），供 Sideloadly / AltStore / TrollStore 重签安装。
# 用法: ./scripts/package_ipa.sh <path-to-App.app> <output.ipa>
set -euo pipefail

APP_PATH="${1:?usage: package_ipa.sh <App.app> <out.ipa>}"
OUT_IPA="${2:?usage: package_ipa.sh <App.app> <out.ipa>}"

if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: not a .app bundle: $APP_PATH" >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/Payload"
cp -R "$APP_PATH" "$WORK/Payload/"

# 未签名包：确保没有残留的 _CodeSignature 干扰重签
rm -rf "$WORK/Payload/$(basename "$APP_PATH")/_CodeSignature"
rm -f  "$WORK/Payload/$(basename "$APP_PATH")/embedded.mobileprovision"

( cd "$WORK" && zip -qry "$OLDPWD/$OUT_IPA" Payload )

echo "OK -> $OUT_IPA"
/usr/bin/unzip -l "$OUT_IPA" | head -20
