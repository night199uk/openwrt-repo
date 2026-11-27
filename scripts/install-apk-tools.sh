#!/bin/sh
# Install a host-side apk-tools 3 binary for building OpenWrt 25.12+ packages.
#
# The binary is built from the official apk-tools source and installed as
# .tools/apk. It is not added to PATH automatically; build-apk.sh looks there
# first.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)

APK_TOOLS_VERSION=${APK_TOOLS_VERSION:-3.0.5}
TOOLS_DIR=${TOOLS_DIR:-"$ROOT_DIR/.tools"}
DEST="$TOOLS_DIR/apk"
APK_BINARY="$TOOLS_DIR/apk-bin"
PREFIX="$TOOLS_DIR/apk-tools"
SRC_DIR="$TOOLS_DIR/src"
BUILD_DIR="$TOOLS_DIR/build"
ARCHIVE="$SRC_DIR/apk-tools-v$APK_TOOLS_VERSION.tar.gz"
SOURCE_DIR="$SRC_DIR/apk-tools-$APK_TOOLS_VERSION"
MESON=
NINJA=

usage() {
	cat <<'EOF'
Usage: scripts/install-apk-tools.sh

Environment:
  APK_TOOLS_VERSION   apk-tools version to build (default: 3.0.5)
  TOOLS_DIR           local tool directory (default: <repo>/.tools)
  APK_BIN             if set, use this apk binary instead of building

Host requirements:
  C compiler, pkg-config, curl, tar, and OpenSSL/zlib development headers.
  Meson and Ninja are installed into <repo>/.tools/venv when unavailable.
EOF
}

case "${1:-}" in
	-h|--help) usage; exit 0 ;;
	'') ;;
	*) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
esac

if [ -n "${APK_BIN:-}" ] && [ -x "$APK_BIN" ]; then
	printf 'Using existing apk: %s\n' "$APK_BIN"
	"$APK_BIN" --version
	exit 0
fi

if [ -x "$DEST" ] && "$DEST" --version >/dev/null 2>&1; then
	printf 'apk-tools already installed: %s\n' "$DEST"
	"$DEST" --version
	exit 0
fi

require() {
	command -v "$1" >/dev/null 2>&1 || {
		printf 'error: required command not found: %s\n' "$1" >&2
		exit 1
	}
}

require tar
require curl
require pkg-config

if ! command -v cc >/dev/null 2>&1 && ! command -v gcc >/dev/null 2>&1; then
	echo 'error: no C compiler found (install gcc or clang)' >&2
	exit 1
fi

if ! pkg-config --exists openssl; then
	echo 'error: OpenSSL development headers not found' >&2
	echo '  Fedora: sudo dnf install openssl-devel zlib-devel' >&2
	echo '  Debian: sudo apt install libssl-dev zlib1g-dev' >&2
	echo '  Arch:   sudo pacman -S openssl zlib' >&2
	exit 1
fi

if ! pkg-config --exists zlib; then
	echo 'error: zlib development headers not found' >&2
	echo '  Fedora: sudo dnf install zlib-devel' >&2
	echo '  Debian: sudo apt install zlib1g-dev' >&2
	echo '  Arch:   sudo pacman -S zlib' >&2
	exit 1
fi

if command -v meson >/dev/null 2>&1 && command -v ninja >/dev/null 2>&1; then
	MESON=$(command -v meson)
	NINJA=$(command -v ninja)
else
	require python3
	mkdir -p "$TOOLS_DIR"
	VENV="$TOOLS_DIR/venv"
	if [ ! -x "$VENV/bin/meson" ] || [ ! -x "$VENV/bin/ninja" ]; then
		printf 'Creating local Python environment in %s\n' "$VENV"
		python3 -m venv "$VENV"
		"$VENV/bin/pip" install --upgrade pip
		"$VENV/bin/pip" install meson ninja
	fi
	MESON="$VENV/bin/meson"
	NINJA="$VENV/bin/ninja"
fi

mkdir -p "$SRC_DIR" "$BUILD_DIR"

if [ ! -d "$SOURCE_DIR" ]; then
	if [ ! -f "$ARCHIVE" ]; then
		printf 'Downloading apk-tools v%s\n' "$APK_TOOLS_VERSION"
		curl -fL --retry 3 -o "$ARCHIVE" \
			"https://github.com/alpinelinux/apk-tools/archive/refs/tags/v$APK_TOOLS_VERSION.tar.gz"
	fi
	tar -xzf "$ARCHIVE" -C "$SRC_DIR"
fi

rm -rf "$BUILD_DIR/apk-tools-$APK_TOOLS_VERSION"
printf 'Building apk-tools v%s\n' "$APK_TOOLS_VERSION"
VERSION="$APK_TOOLS_VERSION" "$MESON" setup \
	"$BUILD_DIR/apk-tools-$APK_TOOLS_VERSION" "$SOURCE_DIR" \
	--buildtype=release \
	--prefix="$PREFIX" \
	-Ddocs=disabled \
	-Dhelp=disabled \
	-Dlua=disabled \
	-Dpython=disabled \
	-Dtests=disabled \
	-Dzstd=disabled \
	-Dcrypto_backend=openssl \
	-Durl_backend=wget

"$NINJA" -C "$BUILD_DIR/apk-tools-$APK_TOOLS_VERSION" src/apk

install -d "$TOOLS_DIR/lib"
install -m 0755 "$BUILD_DIR/apk-tools-$APK_TOOLS_VERSION/src/apk" "$APK_BINARY"
for lib in "$BUILD_DIR/apk-tools-$APK_TOOLS_VERSION"/src/libapk.so.*; do
	[ -f "$lib" ] || continue
	install -m 0755 "$lib" "$TOOLS_DIR/lib/"
done

cat > "$DEST" <<'EOF'
#!/bin/sh
TOOLS_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
LD_LIBRARY_PATH="$TOOLS_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LD_LIBRARY_PATH
exec "$TOOLS_DIR/apk-bin" "$@"
EOF
chmod 0755 "$DEST"

printf 'Installed %s\n' "$DEST"
"$DEST" --version
