#!/bin/zsh
set -euo pipefail

REPO_DIR="${0:A:h:h}"
BUILD_DIR="/Volumes/t7_ssd/build-cache/arisoo-release"
DEST="/usr/local/bin/arisoo"
SIGN_ID="${ARISOO_CODESIGN_ID:-Apple Development: kuzmin.vv@yahoo.com (YQH9329NUG)}"
BUNDLE_ID="com.aquiferlabs.arisoo"

if [ ! -d "/Volumes/t7_ssd" ]; then
  echo "Error: /Volumes/t7_ssd is not mounted." >&2
  exit 1
fi

"$HOME/Documents/homelab/bin/heavy-run" -- /bin/zsh -c "cd '$REPO_DIR' && swift build -c release --scratch-path '$BUILD_DIR'"
install -m 755 "$BUILD_DIR/release/arisoo" "$DEST"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$SIGN_ID"; then
  codesign --force --sign "$SIGN_ID" --identifier "$BUNDLE_ID" "$DEST"
  echo "Signed $DEST with '$SIGN_ID' (identifier=$BUNDLE_ID)"
else
  echo "Warning: identity '$SIGN_ID' not found; leaving linker signature." >&2
fi
"$DEST" version
