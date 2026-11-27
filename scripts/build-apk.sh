#!/bin/sh
# Build an OpenWrt .apk package.
#
# Usage:
#   scripts/build-apk.sh --project ../luci-app-ocean-mode [--output DIR]
#
# OpenWrt 25.12+ uses apk-tools and builds packages with the host-side
# `apk mkpkg` command. Install a local build with
# scripts/install-apk-tools.sh, or point APK_BIN at an existing apk binary.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=${PROJECT_DIR:-}
OUT_DIR=${OUT_DIR:-}

while [ $# -gt 0 ]; do
	case "$1" in
		--project)
			[ $# -ge 2 ] || { echo 'error: --project requires a directory' >&2; exit 2; }
			PROJECT_DIR=$2
			shift 2
			;;
		--output)
			[ $# -ge 2 ] || { echo 'error: --output requires a directory' >&2; exit 2; }
			OUT_DIR=$2
			shift 2
			;;
		-h|--help)
			sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
			exit 0
			;;
		-*)
			echo "error: unknown argument: $1" >&2
			exit 2
			;;
		*)
			PROJECT_DIR=$1
			shift
			;;
	esac
done

[ -n "$PROJECT_DIR" ] || {
	echo 'error: specify a project with --project DIR' >&2
	exit 2
}

[ -n "$OUT_DIR" ] && export OUT_DIR
export PROJECT_DIR
. "$SCRIPT_DIR/build-common.sh"

find_apk() {
	if [ -n "${APK_BIN:-}" ]; then
		printf '%s\n' "$APK_BIN"
		return 0
	fi
	if [ -x "$REPO_ROOT/.tools/apk" ]; then
		printf '%s\n' "$REPO_ROOT/.tools/apk"
		return 0
	fi
	if command -v apk >/dev/null 2>&1; then
		command -v apk
		return 0
	fi
	return 1
}

APK=$(find_apk) || {
	cat >&2 <<'EOF'
error: apk mkpkg not found.

Install a local apk-tools 3 build:

  scripts/install-apk-tools.sh

Or point APK_BIN at an existing apk binary:

  APK_BIN=/path/to/apk scripts/build-apk.sh --project DIR
EOF
	exit 1
}

"$APK" --version >/dev/null 2>&1 || {
	printf 'error: apk binary is not runnable: %s\n' "$APK" >&2
	printf '       re-run scripts/install-apk-tools.sh\n' >&2
	exit 1
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT INT TERM

stage="$work/apk"
stage_package "$stage"

mkdir -p "$stage/lib/apk/packages"
(
	cd "$stage"
	find . -type f,l -printf '/%P\n' | sort
) > "$work/${PKG_NAME}.list"
mv "$work/${PKG_NAME}.list" "$stage/lib/apk/packages/${PKG_NAME}.list"

conffiles=$(stage_conffiles "$stage")
: > "$stage/lib/apk/packages/${PKG_NAME}.conffiles"
: > "$stage/lib/apk/packages/${PKG_NAME}.conffiles_static"
if [ -n "$conffiles" ]; then
	printf '%s\n' "$conffiles" > "$stage/lib/apk/packages/${PKG_NAME}.conffiles"
	for file in $conffiles; do
		sha256sum "$stage$file" |
			awk -v file="$file" '{ print file " " $1 }' \
			>> "$stage/lib/apk/packages/${PKG_NAME}.conffiles_static"
	done
fi

mkdir -p "$OUT_DIR"
apk_file="$OUT_DIR/${PKG_NAME}-${VERSION}.apk"
rm -f "$apk_file"

FAKEROOT=
if command -v fakeroot >/dev/null 2>&1; then
	FAKEROOT=fakeroot
else
	echo "warning: fakeroot not found; package files may not be owned by root" >&2
fi

$FAKEROOT "$APK" mkpkg \
	--info "name:${PKG_NAME}" \
	--info "version:${VERSION}" \
	--info "arch:${PKG_APK_ARCH}" \
	--info "description:$(pkg_description)" \
	--info "depends:$(pkg_depends | sed 's/, / /g')" \
	--info "origin:${PKG_NAME}" \
	--files "$stage" \
	--output "$apk_file"

printf 'Built %s\n' "$apk_file"
