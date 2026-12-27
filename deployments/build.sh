#!/usr/bin/env bash
# Usage: ./deployments/build.sh <arch> <component>

set -Eeuo pipefail

ARCH=${1:-}
COMPONENT=${2:-}

if [[ -z "$ARCH" || -z "$COMPONENT" ]]; then
    echo "Usage: $0 <arch> <component>" >&2
    exit 1
fi

if [[ "$COMPONENT" != "fakedns-lite" ]]; then
    echo "Build failed: only component 'fakedns-lite' is supported." >&2
    exit 1
fi

CPP_DIR="./cmd/fakedns_cpp"
OUTPUT_DIR="bin/$ARCH"
mkdir -p "$OUTPUT_DIR"

if [[ ! -d "$CPP_DIR" ]] || ! compgen -G "$CPP_DIR/*.cpp" > /dev/null; then
    echo "Build failed: C++ sources not found in $CPP_DIR" >&2
    exit 1
fi

if [[ -n "${CXX:-}" ]]; then
    CXX_BIN="$CXX"
else
    case "$ARCH" in
        amd64) CXX_BIN="g++" ;;
        arm64) CXX_BIN="aarch64-linux-gnu-g++" ;;
        mipsel_24kc|mipsel_24kc_apk) CXX_BIN="mipsel-openwrt-linux-musl-g++" ;;
        aarch64_cortex-a53) CXX_BIN="aarch64-openwrt-linux-musl-g++" ;;
        *)
            echo "Build failed: unsupported architecture '$ARCH'." >&2
            exit 1
            ;;
    esac
fi

CXX_FLAGS="${CXXFLAGS:--O3 -DNDEBUG -flto -pipe -std=c++17 -pthread}"
EXTRA_LDFLAGS="${FAKEDNS_LDFLAGS:-}"

case "$ARCH" in
    mipsel_24kc|mipsel_24kc_apk|aarch64_cortex-a53)
        if [[ -z "${CXXFLAGS:-}" ]]; then
            CXX_FLAGS="-O2 -DNDEBUG -pipe -std=c++17 -pthread"
        fi
        ;;
esac

if ! command -v "$CXX_BIN" >/dev/null 2>&1; then
    echo "Build failed: compiler '$CXX_BIN' not found in PATH." >&2
    exit 1
fi

TARGET_TRIPLE="$("$CXX_BIN" -dumpmachine)"
case "$ARCH" in
    mipsel_24kc|mipsel_24kc_apk|aarch64_cortex-a53)
        if [[ "$TARGET_TRIPLE" != *"musl"* ]]; then
            echo "Build failed: $ARCH requires an OpenWrt musl toolchain." >&2
            echo "Detected target triple: ${TARGET_TRIPLE:-unknown}" >&2
            exit 1
        fi
        ;;
    arm64)
        if [[ "$TARGET_TRIPLE" != *"aarch64"* ]]; then
            echo "Build failed: Debian arm64 requires an AArch64 GNU toolchain." >&2
            echo "Detected target triple: ${TARGET_TRIPLE:-unknown}" >&2
            exit 1
        fi
        ;;
esac

echo "Compiling $COMPONENT for $ARCH with $CXX_BIN ($TARGET_TRIPLE)"
"$CXX_BIN" --version | head -n 1
echo "Compile flags: $CXX_FLAGS"

# Flags are intentionally word-split into compiler arguments.
"$CXX_BIN" $CXX_FLAGS -I"$CPP_DIR" -o "$OUTPUT_DIR/$COMPONENT" "$CPP_DIR"/*.cpp $EXTRA_LDFLAGS

echo "Build complete: $OUTPUT_DIR/$COMPONENT"
