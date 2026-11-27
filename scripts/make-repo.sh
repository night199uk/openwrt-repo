#!/bin/sh
# Build versioned OpenWrt package repositories from a shared dist/ directory.
#
# Layout:
#   repo/25.12/apk/                 signed apk feed for OpenWrt 25.12+
#   repo/snapshot/apk/              signed apk feed for development snapshots
#   repo/24.10/opkg/                signed opkg feed for OpenWrt 24.10
#   repo/23.05/opkg/                signed opkg feed for OpenWrt 23.05
#   repo/22.03/opkg/                signed opkg feed for OpenWrt 22.03
#   repo/21.02-glinet/opkg/         signed opkg feed for GL.iNet 21.02 stock
#   repo/apk/                       compatibility alias for 25.12/snapshot
#   repo/opkg/                      compatibility alias for 24.10
#   repo/keys/apk.pem               apk public key
#   repo/keys/opkg.pub              opkg usign public key
#   repo/keys/opkg.fingerprint      opkg key fingerprint
#   repo/index.html                 user-facing package index

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
PROJECTS_DIR=${PROJECTS_DIR:-"$(CDPATH= cd -- "$ROOT_DIR/.." && pwd)"}
PROJECTS_CONF=${PROJECTS_CONF:-"$ROOT_DIR/projects.conf"}
INPUT_DIR=${INPUT_DIR:-"$ROOT_DIR/dist"}
REPO_DIR=${REPO_DIR:-"$ROOT_DIR/repo"}
ASSETS_DIR=${ASSETS_DIR:-"$ROOT_DIR/assets"}
KEY_DIR=${KEY_DIR:-}
OPKG_SIGN_KEY=${OPKG_SIGN_KEY:-}
APK_SIGN_KEY=${APK_SIGN_KEY:-}
OPKG_PUBLIC_KEY=${OPKG_PUBLIC_KEY:-}
APK_PUBLIC_KEY=${APK_PUBLIC_KEY:-}
USIGN=${USIGN:-}

usage() {
	cat <<'EOF'
Usage: scripts/make-repo.sh [options]

Options:
  --input DIR             Directory containing .ipk/.apk files (default: dist)
  --output DIR            Repository output directory (default: repo)
  --assets DIR             Directory copied to repo/assets
  --key-dir DIR           Directory containing generated keys
  --opkg-sign-key FILE    Sign opkg Packages with a usign secret key
  --opkg-public-key FILE  Public key to publish for opkg
  --apk-sign-key FILE     Sign apk packages.adb with an OpenSSL EC key
  --apk-public-key FILE   Public key to publish for apk
  -h, --help              Show this help

Environment:
  INPUT_DIR, REPO_DIR, ASSETS_DIR, KEY_DIR, USIGN
  APK_BIN                 apk binary to use for packages.adb generation
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--input)
			[ $# -ge 2 ] || { echo 'error: --input requires a directory' >&2; exit 2; }
			INPUT_DIR=$2
			shift 2
			;;
		--output)
			[ $# -ge 2 ] || { echo 'error: --output requires a directory' >&2; exit 2; }
			REPO_DIR=$2
			shift 2
			;;
		--assets)
			[ $# -ge 2 ] || { echo 'error: --assets requires a directory' >&2; exit 2; }
			ASSETS_DIR=$2
			shift 2
			;;
		--key-dir)
			[ $# -ge 2 ] || { echo 'error: --key-dir requires a directory' >&2; exit 2; }
			KEY_DIR=$2
			shift 2
			;;
		--opkg-sign-key)
			[ $# -ge 2 ] || { echo 'error: --opkg-sign-key requires a file' >&2; exit 2; }
			OPKG_SIGN_KEY=$2
			shift 2
			;;
		--opkg-public-key)
			[ $# -ge 2 ] || { echo 'error: --opkg-public-key requires a file' >&2; exit 2; }
			OPKG_PUBLIC_KEY=$2
			shift 2
			;;
		--apk-sign-key)
			[ $# -ge 2 ] || { echo 'error: --apk-sign-key requires a file' >&2; exit 2; }
			APK_SIGN_KEY=$2
			shift 2
			;;
		--apk-public-key)
			[ $# -ge 2 ] || { echo 'error: --apk-public-key requires a file' >&2; exit 2; }
			APK_PUBLIC_KEY=$2
			shift 2
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "error: unknown argument: $1" >&2
			usage >&2
			exit 2
			;;
	esac
done

if [ -z "$KEY_DIR" ]; then
	if [ -d "$HOME/.config/openwrt-projects" ]; then
		KEY_DIR="$HOME/.config/openwrt-projects"
	else
		KEY_DIR="$HOME/.config/openwrt-starlink-offshore"
	fi
fi

[ -d "$INPUT_DIR" ] || {
	echo "error: input directory not found: $INPUT_DIR" >&2
	exit 1
}

# Reuse keys from the local key directory when options were not supplied.
[ -z "$OPKG_SIGN_KEY" ] && [ -f "$KEY_DIR/opkg.sec" ] && OPKG_SIGN_KEY="$KEY_DIR/opkg.sec"
[ -z "$OPKG_PUBLIC_KEY" ] && [ -f "$KEY_DIR/opkg.pub" ] && OPKG_PUBLIC_KEY="$KEY_DIR/opkg.pub"
[ -z "$APK_SIGN_KEY" ] && [ -f "$KEY_DIR/apk.sec" ] && APK_SIGN_KEY="$KEY_DIR/apk.sec"
[ -z "$APK_PUBLIC_KEY" ] && [ -f "$KEY_DIR/apk.pub" ] && APK_PUBLIC_KEY="$KEY_DIR/apk.pub"

find_apk() {
	if [ -n "${APK_BIN:-}" ]; then
		printf '%s\n' "$APK_BIN"
		return 0
	fi
	if [ -x "$ROOT_DIR/.tools/apk" ]; then
		printf '%s\n' "$ROOT_DIR/.tools/apk"
		return 0
	fi
	if command -v apk >/dev/null 2>&1; then
		command -v apk
		return 0
	fi
	return 1
}

find_usign() {
	if [ -n "$USIGN" ]; then
		printf '%s\n' "$USIGN"
		return 0
	fi
	if command -v usign >/dev/null 2>&1; then
		command -v usign
		return 0
	fi
	if [ -x "$ROOT_DIR/.tools/usign" ]; then
		printf '%s\n' "$ROOT_DIR/.tools/usign"
		return 0
	fi
	if [ -x "$HOME/Development/github/openwrt/staging_dir/host/bin/usign" ]; then
		printf '%s\n' "$HOME/Development/github/openwrt/staging_dir/host/bin/usign"
		return 0
	fi
	return 1
}

extract_control() {
	ipk=$1
	control_tar=$(mktemp)

	if tar -xzOf "$ipk" ./control.tar.gz > "$control_tar" 2>/dev/null; then
		tar -xzOf "$control_tar" ./control 2>/dev/null ||
			tar -xzOf "$control_tar" control 2>/dev/null
		rc=$?
		rm -f "$control_tar"
		return $rc
	fi

	if ar p "$ipk" control.tar.gz > "$control_tar" 2>/dev/null; then
		tar -xzOf "$control_tar" ./control 2>/dev/null ||
			tar -xzOf "$control_tar" control 2>/dev/null
		rc=$?
		rm -f "$control_tar"
		return $rc
	fi

	rm -f "$control_tar"
	echo "error: cannot extract control data from $ipk" >&2
	return 1
}

build_opkg_dir() {
	opkg_dir=$1
	rm -rf "$opkg_dir"
	mkdir -p "$opkg_dir"
	cp "$INPUT_DIR"/*.ipk "$opkg_dir/"
	packages="$opkg_dir/Packages"
	: > "$packages"

	for ipk in "$opkg_dir"/*.ipk; do
		{
			printf '%s\n' "$(extract_control "$ipk")"
			printf 'Filename: %s\n' "$(basename "$ipk")"
			printf 'Size: %s\n' "$(wc -c < "$ipk")"
			printf 'SHA256sum: %s\n' "$(sha256sum "$ipk" | awk '{print $1}')"
			printf '\n'
		} >> "$packages"
	done

	gzip -9n -c "$packages" > "$packages.gz"

	if [ -n "$OPKG_SIGN_KEY" ]; then
		"$USIGN_BIN" -S -m "$packages" -s "$OPKG_SIGN_KEY" -x "$packages.sig"
	fi
}

build_apk_dir() {
	apk_dir=$1
	rm -rf "$apk_dir"
	mkdir -p "$apk_dir"
	cp "$INPUT_DIR"/*.apk "$apk_dir/"

	if [ -n "$APK_SIGN_KEY" ]; then
		"$APK_BIN" mkndx --allow-untrusted --sign-key "$APK_SIGN_KEY" \
			--output "$apk_dir/packages.adb" "$apk_dir"/*.apk
	else
		"$APK_BIN" mkndx --allow-untrusted \
			--output "$apk_dir/packages.adb" "$apk_dir"/*.apk
	fi
}

project_field() {
	project=$1
	field=$2
	sed -n "s/^[[:space:]]*${field}:=//p" "$project/Makefile" | head -n1
}

list_projects() {
	sed -e 's/#.*//' -e 's/[[:space:]]//g' "$PROJECTS_CONF" | sed '/^$/d'
}

package_rows=
package_names=
package_versions=
package_count=0
if [ -f "$PROJECTS_CONF" ]; then
	for project in $(list_projects); do
		project_dir="$PROJECTS_DIR/$project"
		[ -f "$project_dir/Makefile" ] || continue
		pkg_name=$(project_field "$project_dir" PKG_NAME)
		pkg_version=$(project_field "$project_dir" PKG_VERSION)
		pkg_release=$(project_field "$project_dir" PKG_RELEASE)
		pkg_arch=$(sed -n 's/^[[:space:]]*PKGARCH:=//p' "$project_dir/Makefile" | head -n1)
		pkg_title=$(project_field "$project_dir" TITLE)
		pkg_name=${pkg_name:-$project}
		pkg_version=${pkg_version:-1.0.0}
		pkg_release=${pkg_release:-1}
		pkg_arch=${pkg_arch:-all}
		version="${pkg_version}-r${pkg_release}"
		package_rows="${package_rows}<tr><td><span class=\"inline-code\">${pkg_name}</span></td><td>${pkg_title}</td><td>${version}</td><td>${pkg_arch}</td></tr>"
		package_names="${package_names} ${pkg_name}"
		package_versions="${package_versions}${package_versions:+; }${pkg_name} ${version}"
		package_count=$((package_count + 1))
	done
fi
package_names=${package_names# }
package_versions=${package_versions:-unknown}

ipk_found=0
apk_found=0
ls "$INPUT_DIR"/*.ipk >/dev/null 2>&1 && ipk_found=1
ls "$INPUT_DIR"/*.apk >/dev/null 2>&1 && apk_found=1

if [ "$ipk_found" -eq 0 ] && [ "$apk_found" -eq 0 ]; then
	echo "error: no .ipk or .apk files found in $INPUT_DIR" >&2
	exit 1
fi

USIGN_BIN=
if [ -n "$OPKG_SIGN_KEY" ] || [ -n "$OPKG_PUBLIC_KEY" ]; then
	USIGN_BIN=$(find_usign) || {
		echo 'error: usign not found; install it or set USIGN' >&2
		exit 1
	}
fi

APK_BIN=
if [ "$apk_found" -eq 1 ]; then
	APK_BIN=$(find_apk) || {
		echo 'error: apk not found; install it with scripts/install-apk-tools.sh' >&2
		exit 1
	}
fi

mkdir -p "$REPO_DIR"

if [ -d "$ASSETS_DIR" ]; then
	rm -rf "$REPO_DIR/assets"
	cp -a "$ASSETS_DIR" "$REPO_DIR/assets"
fi

if [ "$ipk_found" -eq 1 ]; then
	for channel in 21.02-glinet 22.03 23.05 24.10; do
		build_opkg_dir "$REPO_DIR/$channel/opkg"
	done
	build_opkg_dir "$REPO_DIR/opkg"
fi

if [ "$apk_found" -eq 1 ]; then
	for channel in 25.12 snapshot; do
		build_apk_dir "$REPO_DIR/$channel/apk"
	done
	build_apk_dir "$REPO_DIR/apk"
fi

mkdir -p "$REPO_DIR/keys"
opkg_fingerprint=

if [ -n "$APK_PUBLIC_KEY" ] && [ -f "$APK_PUBLIC_KEY" ]; then
	install -m 0644 "$APK_PUBLIC_KEY" "$REPO_DIR/keys/apk.pem"
fi

if [ -n "$OPKG_PUBLIC_KEY" ] && [ -f "$OPKG_PUBLIC_KEY" ]; then
	install -m 0644 "$OPKG_PUBLIC_KEY" "$REPO_DIR/keys/opkg.pub"
	opkg_fingerprint=$("$USIGN_BIN" -F -p "$OPKG_PUBLIC_KEY")
	printf '%s\n' "$opkg_fingerprint" > "$REPO_DIR/keys/opkg.fingerprint"
	install -m 0644 "$OPKG_PUBLIC_KEY" "$REPO_DIR/keys/opkg.$opkg_fingerprint"
fi

[ -n "$opkg_fingerprint" ] || opkg_fingerprint="not-configured"

sed \
	-e "s|@OPKG_FINGERPRINT@|$opkg_fingerprint|g" \
	-e "s|@PACKAGE_VERSION@|$package_versions|g" \
	-e "s|@PACKAGE_ROWS@|$package_rows|g" \
	-e "s|@PACKAGE_NAMES@|$package_names|g" \
	-e "s|@PACKAGE_COUNT@|$package_count|g" \
	"$ROOT_DIR/scripts/repo-index.html.in" > "$REPO_DIR/index.html"

echo "Repository generated in $REPO_DIR"
find "$REPO_DIR" -maxdepth 4 -type f | sort
