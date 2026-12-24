#!/bin/zsh
set -euo pipefail

REPO_DIR="${0:A:h:h}"
: "${ARISOO_BUILD_DIR:?Set ARISOO_BUILD_DIR to a scratch directory on an external volume.}"
BUILD_DIR="$ARISOO_BUILD_DIR"
BUILD_WRAPPER="${ARISOO_BUILD_WRAPPER:-heavy-run}"
DEST="${ARISOO_INSTALL_PATH:-/usr/local/bin/arisoo}"
SIGN_ID="${ARISOO_CODESIGN_ID:-}"
BUNDLE_ID="com.aquiferlabs.arisoo"

if ! command -v "$BUILD_WRAPPER" >/dev/null; then
  echo "Set ARISOO_BUILD_WRAPPER to the path of the build lock wrapper." >&2
  exit 1
fi

cd "$REPO_DIR"
"$BUILD_WRAPPER" -- swift build -c release --scratch-path "$BUILD_DIR"
install -m 755 "$BUILD_DIR/release/arisoo" "$DEST"
if [[ -n "$SIGN_ID" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -Fq -- "$SIGN_ID"; then
  codesign --force --sign "$SIGN_ID" --identifier "$BUNDLE_ID" "$DEST"
  echo "Signed $DEST (identifier=$BUNDLE_ID)"
else
  echo "Code-signing identity unavailable. The binary retains its linker signature." >&2
fi
"$DEST" version
