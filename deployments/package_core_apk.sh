#!/usr/bin/env bash
# Usage: ./deployments/package_core_apk.sh <aarch64_cortex-a53> <version>

set -Eeuo pipefail

ARCH=${1:-}
VERSION=${2:-}
PACKAGE_NAME="fakedns-lite"
case "$ARCH" in
    mipsel_24kc_apk) PKG_ARCH="mipsel_24kc" ;;
    aarch64_cortex-a53) PKG_ARCH="aarch64_cortex-a53" ;;
    *)
        echo "Usage: $0 <mipsel_24kc_apk|aarch64_cortex-a53> <version>" >&2
        exit 1
        ;;
esac

if [[ -z "$VERSION" ]]; then
    echo "Usage: $0 <mipsel_24kc_apk|aarch64_cortex-a53> <version>" >&2
    exit 1
fi

CUR_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$CUR_DIR/dist"
ROOT="$(mktemp -d "$CUR_DIR/.apk-root.XXXXXX")"
SCRIPT_DIR="$(mktemp -d "$CUR_DIR/.apk-scripts.XXXXXX")"
APK_ID_ROOT="$SCRIPT_DIR/apk-id-root"
OUTPUT="$DIST_DIR/${PACKAGE_NAME}_${VERSION}-r1_${PKG_ARCH}.apk"
APK_BIN="${APK_BIN:-${STAGING_DIR:-}/host/bin/apk}"

cleanup() {
    rm -rf -- "$ROOT" "$SCRIPT_DIR"
}
trap cleanup EXIT

if [[ ! -x "$APK_BIN" ]]; then
    echo "OpenWrt host apk tool not found: $APK_BIN" >&2
    echo "Build this package inside the matching Filogic SDK environment." >&2
    exit 1
fi

mkdir -p "$DIST_DIR"
install -Dm755 "$CUR_DIR/bin/$ARCH/$PACKAGE_NAME" "$ROOT/usr/bin/$PACKAGE_NAME"
install -Dm755 "$CUR_DIR/deployments/$PACKAGE_NAME/$PACKAGE_NAME.init" "$ROOT/etc/init.d/$PACKAGE_NAME"
install -Dm644 "$CUR_DIR/deployments/$PACKAGE_NAME/$PACKAGE_NAME.uciconf" "$ROOT/etc/config/$PACKAGE_NAME"

# apk mkpkg resolves numeric file owners through passwd/group in its --root.
# Map the staging user's UID/GID to root so packages are always installed root:root.
BUILD_UID="$(stat -c '%u' "$ROOT")"
BUILD_GID="$(stat -c '%g' "$ROOT")"
OWNER_IDS="$(find "$ROOT" -printf '%U:%G\\n' | sort -u)"
if [[ "$OWNER_IDS" != "$BUILD_UID:$BUILD_GID" ]]; then
    echo "APK staging files have inconsistent owners: $OWNER_IDS" >&2
    exit 1
fi

mkdir -p "$APK_ID_ROOT/etc"
printf 'root:x:%s:%s:root:/root:/bin/sh\\n' "$BUILD_UID" "$BUILD_GID" > "$APK_ID_ROOT/etc/passwd"
printf 'root:x:%s:\\n' "$BUILD_GID" > "$APK_ID_ROOT/etc/group"

PKG_META="$ROOT/lib/apk/packages"
mkdir -p "$PKG_META"
find "$ROOT" -type f -o -type l | while IFS= read -r file; do
    case "$file" in
        "$PKG_META"/*) continue ;;
    esac
    printf '/%s\n' "${file#"$ROOT"/}"
done | sort > "$PKG_META/$PACKAGE_NAME.list"

printf '%s\n' "/etc/config/$PACKAGE_NAME" > "$PKG_META/$PACKAGE_NAME.conffiles"
sha256sum "$ROOT/etc/config/$PACKAGE_NAME" | awk -v path="/etc/config/$PACKAGE_NAME" '{ print path, $1 }' \
    > "$PKG_META/$PACKAGE_NAME.conffiles_static"

cat > "$SCRIPT_DIR/post-install" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] && exit 0
/etc/init.d/fakedns-lite enable >/dev/null 2>&1 || true
/etc/init.d/fakedns-lite restart >/dev/null 2>&1 || true
EOF

cat > "$SCRIPT_DIR/pre-deinstall" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] && exit 0
/etc/init.d/fakedns-lite stop >/dev/null 2>&1 || true
/etc/init.d/fakedns-lite disable >/dev/null 2>&1 || true
EOF

SOURCE_DATE_EPOCH=0 "$APK_BIN" --root "$APK_ID_ROOT" mkpkg \
    --info "name:$PACKAGE_NAME" \
    --info "version:$VERSION-r1" \
    --info "arch:$PKG_ARCH" \
    --info "license:unknown" \
    --info "origin:FakeDNS" \
    --info "maintainer:a1ex2k" \
    --info "description:FakeDNS C++ core server for OpenWrt Filogic" \
    --info "depends:nftables kmod-nft-nat libstdcpp" \
    --script "post-install:$SCRIPT_DIR/post-install" \
    --script "pre-deinstall:$SCRIPT_DIR/pre-deinstall" \
    --files "$ROOT" \
    --output "$OUTPUT"

# Fail the build if apk metadata does not contain root ownership for every entry.
if ! "$APK_BIN" adbdump "$OUTPUT" | awk '
    /^[[:space:]]+user:/ {
        users++
        if ($2 != "root") invalid = 1
    }
    /^[[:space:]]+group:/ {
        groups++
        if ($2 != "root") invalid = 1
    }
    END {
        exit (invalid || users == 0 || groups == 0)
    }
'; then
    echo "APK ownership validation failed; expected every entry to be root:root." >&2
    "$APK_BIN" adbdump "$OUTPUT" >&2 || true
    exit 1
fi

echo "APK ownership verified: root:root"
echo "APK complete: $OUTPUT"
