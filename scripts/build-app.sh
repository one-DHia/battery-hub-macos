#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"
TOOLCHAIN_BIN="${HOME}/.rustup/toolchains/stable-aarch64-apple-darwin/bin"
export PATH="${TOOLCHAIN_BIN}:${PATH}"
export RUSTC="${TOOLCHAIN_BIN}/rustc"

echo "==> 1. Building Rust core (release staticlib + dylib for bindgen)"
cargo build --release --manifest-path "${ROOT}/Cargo.toml"

echo "==> 2. Generating UniFFI Swift bindings"
OUT_SWIFT="${ROOT}/app/Sources/BatteryHub/Generated"
OUT_FFI_INC="${ROOT}/app/Sources/battery_hub_coreFFI/include"
mkdir -p "${OUT_SWIFT}" "${OUT_FFI_INC}"

"${ROOT}/target/release/uniffi-bindgen" \
  generate --library "${ROOT}/target/release/libbattery_hub_core.dylib" \
  --language swift \
  --no-format \
  --out-dir "${OUT_SWIFT}"

# Move C header and modulemap into SwiftPM C target
mv "${OUT_SWIFT}/battery_hub_coreFFI.h" "${OUT_FFI_INC}/"
mv "${OUT_SWIFT}/battery_hub_coreFFI.modulemap" "${OUT_FFI_INC}/module.modulemap"

# Create empty C file so SwiftPM builds the header-only C target cleanly
cat > "${ROOT}/app/Sources/battery_hub_coreFFI/shim.c" <<'EOF'
void battery_hub_core_ffi_shim(void) {}
EOF

echo "==> 3. Building SwiftUI macOS app (release)"
swift build --disable-sandbox -c release --package-path "${ROOT}/app"

echo "==> 4. Assembling Battery Hub.app bundle"
APP_DIR="${ROOT}/dist/Battery Hub.app"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${ROOT}/app/.build/release/BatteryHub" "${APP_DIR}/Contents/MacOS/BatteryHub"
strip -x "${APP_DIR}/Contents/MacOS/BatteryHub" || true
cp "${ROOT}/app/Info.plist" "${APP_DIR}/Contents/Info.plist"
if [[ -f "${ROOT}/app/Resources/AppIcon.icns" ]]; then
  cp "${ROOT}/app/Resources/AppIcon.icns" "${APP_DIR}/Contents/Resources/AppIcon.icns"
fi

echo "==> 5. Ad-hoc signing bundle"
codesign --force --deep --sign - "${APP_DIR}"

echo "==> Done!"
ls -lh "${APP_DIR}/Contents/MacOS/BatteryHub"
du -sh "${APP_DIR}"
