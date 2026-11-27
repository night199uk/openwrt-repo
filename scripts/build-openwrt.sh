#!/bin/sh
# Build a package inside an existing OpenWrt tree or SDK.
#
# Usage:
#   scripts/build-openwrt.sh --project ../luci-app-ocean-mode --openwrt /path/to/openwrt

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=${PROJECT_DIR:-}
OPENWRT_DIR=${OPENWRT_DIR:-"$HOME/Development/github/openwrt"}

while [ $# -gt 0 ]; do
	case "$1" in
		--project)
			[ $# -ge 2 ] || { echo 'error: --project requires a directory' >&2; exit 2; }
			PROJECT_DIR=$2
			shift 2
			;;
		--openwrt)
			[ $# -ge 2 ] || { echo 'error: --openwrt requires a path' >&2; exit 2; }
			OPENWRT_DIR=$2
			shift 2
			;;
		-h|--help)
			sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		*)
			echo "error: unknown argument: $1" >&2
			exit 2
			;;
	esac
done

[ -n "$PROJECT_DIR" ] || {
	echo 'error: specify a project with --project DIR' >&2
	exit 2
}

export PROJECT_DIR
. "$SCRIPT_DIR/build-common.sh"

[ -f "$OPENWRT_DIR/rules.mk" ] || {
	echo "error: not an OpenWrt tree: $OPENWRT_DIR" >&2
	exit 1
}

dest="$OPENWRT_DIR/package/$PKG_NAME"
if [ -e "$dest" ]; then
	echo "error: $dest already exists; remove it or use the standalone builders" >&2
	exit 1
fi

mkdir -p "$dest"
cp -a "$PROJECT_DIR/Makefile" "$dest/"
if [ -f "$PROJECT_DIR/README.md" ]; then
	cp -a "$PROJECT_DIR/README.md" "$dest/"
fi
for dir in root htdocs bin; do
	if [ -d "$PROJECT_DIR/$dir" ]; then
		cp -a "$PROJECT_DIR/$dir" "$dest/"
	fi
done

if ! grep -q "^CONFIG_PACKAGE_${PKG_NAME}=y" "$OPENWRT_DIR/.config" 2>/dev/null; then
	echo "warning: $PKG_NAME is not enabled in $OPENWRT_DIR/.config" >&2
	echo "         run make -C $OPENWRT_DIR menuconfig and select it" >&2
fi

exec make -C "$OPENWRT_DIR" "package/$PKG_NAME/compile" V=s
