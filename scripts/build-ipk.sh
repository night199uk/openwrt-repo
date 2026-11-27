#!/bin/sh
# Build an OpenWrt .ipk without an OpenWrt source tree.
#
# Usage:
#   scripts/build-ipk.sh --project ../luci-app-ocean-mode [--output DIR]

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
			sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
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

require_command tar
require_command gzip

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT INT TERM

stage="$work/ipkg"
stage_package "$stage"

control="$stage/CONTROL"
mkdir -p "$control"

cat > "$control/control" <<EOF
Package: $PKG_NAME
Version: $VERSION
Depends: $(pkg_depends)
Source: $SOURCE_NAME
Section: luci
Priority: optional
Architecture: $PKG_ARCH
Installed-Size: 0
Description: $(pkg_description)
EOF

conffiles=$(stage_conffiles "$stage")
if [ -n "$conffiles" ]; then
	printf '%s\n' "$conffiles" > "$control/conffiles"
else
	: > "$control/conffiles"
fi
chmod 0644 "$control/control" "$control/conffiles"

(
	cd "$stage"
	tar_repro --exclude=./CONTROL -cf - . | gzip -n > "$work/data.tar.gz"
)

installed_size=$(gzip -dc "$work/data.tar.gz" | wc -c)
sed -i "s/^Installed-Size: .*/Installed-Size: $installed_size/" "$control/control"

(
	cd "$control"
	tar_repro -cf - . | gzip -n > "$work/control.tar.gz"
)

printf '2.0\n' > "$work/debian-binary"

mkdir -p "$OUT_DIR"
ipk="$OUT_DIR/${PKG_NAME}_${VERSION}_${PKG_ARCH}.ipk"
rm -f "$ipk"
(
	cd "$work"
	tar_repro -cf - ./debian-binary ./data.tar.gz ./control.tar.gz | gzip -n > "$ipk"
)

printf 'Built %s\n' "$ipk"
