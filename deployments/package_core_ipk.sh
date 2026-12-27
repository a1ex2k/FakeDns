#!/usr/bin/env bash
# Usage: ./deployments/package_core_ipk.sh <arch> <version>

set -Eeuo pipefail

ARCH=${1:-}
VERSION=${2:-}
PACKAGE_NAME="fakedns-lite"

if [[ "$ARCH" != "mipsel_24kc" || -z "$VERSION" ]]; then
    echo "Usage: $0 mipsel_24kc <version>" >&2
    exit 1
fi

PKG_ARCH="mipsel_24kc"
CUR_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$CUR_DIR/dist"
BUILD_DIR="$(mktemp -d "$CUR_DIR/.ipk-build.XXXXXX")"
STAGING_DIR="$(mktemp -d "$CUR_DIR/.ipk-staging.XXXXXX")"
OUTPUT="$DIST_DIR/${PACKAGE_NAME}_${VERSION}_${PKG_ARCH}.ipk"

cleanup() {
    rm -rf -- "$BUILD_DIR" "$STAGING_DIR"
}
trap cleanup EXIT

mkdir -p "$DIST_DIR"

install -Dm755 "$CUR_DIR/bin/$ARCH/$PACKAGE_NAME" "$BUILD_DIR/usr/bin/$PACKAGE_NAME"
install -Dm755 "$CUR_DIR/deployments/$PACKAGE_NAME/$PACKAGE_NAME.init" "$BUILD_DIR/etc/init.d/$PACKAGE_NAME"
install -Dm644 "$CUR_DIR/deployments/$PACKAGE_NAME/$PACKAGE_NAME.uciconf" "$BUILD_DIR/etc/config/$PACKAGE_NAME"

mkdir -p "$BUILD_DIR/CONTROL"
printf '%s\n' "/etc/config/$PACKAGE_NAME" > "$BUILD_DIR/CONTROL/conffiles"

cat > "$BUILD_DIR/CONTROL/control" <<EOF
Package: $PACKAGE_NAME
Version: $VERSION
Section: net
Priority: optional
Architecture: $PKG_ARCH
Maintainer: a1ex2k
Depends: nftables, kmod-nft-nat, libstdcpp
Description: FakeDNS C++ core server for OpenWrt 22.03
 Redirects fake IP traffic through nftables DNAT and per-handler routing marks.
EOF
chmod 644 "$BUILD_DIR/CONTROL/control" "$BUILD_DIR/CONTROL/conffiles"

cat > "$BUILD_DIR/CONTROL/postinst" <<'EOF'
#!/bin/sh
if [ -z "${IPKG_INSTROOT:-}" ]; then
    /etc/init.d/fakedns-lite enable >/dev/null 2>&1 || true
    /etc/init.d/fakedns-lite restart >/dev/null 2>&1 || true
fi
exit 0
EOF

cat > "$BUILD_DIR/CONTROL/prerm" <<'EOF'
#!/bin/sh
if [ -z "${IPKG_INSTROOT:-}" ]; then
    /etc/init.d/fakedns-lite stop >/dev/null 2>&1 || true
    /etc/init.d/fakedns-lite disable >/dev/null 2>&1 || true
fi
exit 0
EOF
chmod 755 "$BUILD_DIR/CONTROL/postinst" "$BUILD_DIR/CONTROL/prerm"

tar --numeric-owner --owner=0 --group=0 -czf "$STAGING_DIR/data.tar.gz" \
    -C "$BUILD_DIR" --exclude='./CONTROL' .
tar --numeric-owner --owner=0 --group=0 -czf "$STAGING_DIR/control.tar.gz" \
    -C "$BUILD_DIR/CONTROL" .
printf '2.0\n' > "$STAGING_DIR/debian-binary"

tar -czf "$OUTPUT" -C "$STAGING_DIR" debian-binary control.tar.gz data.tar.gz
echo "IPK complete: $OUTPUT"
