#!/usr/bin/env bash
# Usage: ./deployments/package_full_deb.sh <amd64|arm64> <version>

set -Eeuo pipefail

ARCH=${1:-}
VERSION=${2:-}
PACKAGE_NAME="fakedns-lite"

if [[ ( "$ARCH" != "amd64" && "$ARCH" != "arm64" ) || -z "$VERSION" ]]; then
    echo "Usage: $0 <amd64|arm64> <version>" >&2
    exit 1
fi

CUR_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$CUR_DIR/dist"
ROOT="$(mktemp -d "$CUR_DIR/.deb-root.XXXXXX")"
OUTPUT="$DIST_DIR/${PACKAGE_NAME}_${VERSION}_${ARCH}.deb"

cleanup() {
    rm -rf -- "$ROOT"
}
trap cleanup EXIT

mkdir -p "$DIST_DIR"
install -Dm755 "$CUR_DIR/bin/$ARCH/$PACKAGE_NAME" "$ROOT/usr/bin/$PACKAGE_NAME"
install -Dm644 "$CUR_DIR/deployments/$PACKAGE_NAME/$PACKAGE_NAME.service" \
    "$ROOT/lib/systemd/system/$PACKAGE_NAME.service"
mkdir -p "$ROOT/DEBIAN"

cat > "$ROOT/DEBIAN/control" <<EOF
Package: $PACKAGE_NAME
Version: $VERSION
Section: net
Priority: optional
Architecture: $ARCH
Maintainer: a1ex2k
Depends: nftables, libstdc++6
Description: FakeDNS C++ core server
 Redirects fake IP traffic through nftables DNAT and per-handler routing marks.
EOF
chmod 644 "$ROOT/DEBIAN/control"

cat > "$ROOT/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = "configure" ]; then
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable fakedns-lite >/dev/null 2>&1 || true
    systemctl start fakedns-lite >/dev/null 2>&1 || true
fi
exit 0
EOF

cat > "$ROOT/DEBIAN/prerm" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = "remove" ]; then
    systemctl stop fakedns-lite >/dev/null 2>&1 || true
    systemctl disable fakedns-lite >/dev/null 2>&1 || true
fi
exit 0
EOF
chmod 755 "$ROOT/DEBIAN/postinst" "$ROOT/DEBIAN/prerm"

dpkg-deb --build --root-owner-group "$ROOT" "$OUTPUT"
echo "DEB complete: $OUTPUT"
