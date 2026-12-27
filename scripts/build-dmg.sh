#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="2.1.4"
APP_NAME="Battery Hub.app"
APP_SRC="${ROOT}/dist/${APP_NAME}"
DMG_NAME="Battery-Hub-macOS-${VERSION}-arm64.dmg"
DMG_OUT="${ROOT}/dist/${DMG_NAME}"
STAGE="${ROOT}/dist/dmg-stage"

if [[ ! -d "${APP_SRC}" ]]; then
  echo "App bundle not found at ${APP_SRC}; run scripts/build-app.sh first." >&2
  exit 1
fi

rm -rf "${STAGE}" "${DMG_OUT}" "${DMG_OUT}.sha256"
mkdir -p "${STAGE}"
cp -R "${APP_SRC}" "${STAGE}/${APP_NAME}"
ln -s /Applications "${STAGE}/Applications"

hdiutil create \
  -volname "Battery Hub" \
  -srcfolder "${STAGE}" \
  -ov \
  -format UDZO \
  "${DMG_OUT}"

rm -rf "${STAGE}"
shasum -a 256 "${DMG_OUT}" > "${DMG_OUT}.sha256"
echo "==> DMG ready: ${DMG_OUT}"
ls -lh "${DMG_OUT}"
cat "${DMG_OUT}.sha256"
