#!/bin/sh
# Shared helpers for standalone OpenWrt package builders.
#
# A project directory is supplied with PROJECT_DIR. It must contain a LuCI
# Makefile and the usual root/, htdocs/, and optional bin/<arch>/ trees.

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
PROJECTS_DIR=${PROJECTS_DIR:-"$(CDPATH= cd -- "$REPO_ROOT/.." && pwd)"}
PROJECT_DIR=${PROJECT_DIR:-}
OUT_DIR=${OUT_DIR:-"$REPO_ROOT/dist"}
SOURCE_NAME=${SOURCE_NAME:-openwrt-projects}
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-0}

[ -n "$PROJECT_DIR" ] || {
	echo 'error: PROJECT_DIR is not set' >&2
	exit 1
}

[ -f "$PROJECT_DIR/Makefile" ] || {
	echo "error: not a package project: $PROJECT_DIR" >&2
	exit 1
}

PROJECT_DIR=$(CDPATH= cd -- "$PROJECT_DIR" && pwd)

PKG_NAME=$(sed -n 's/^PKG_NAME:=//p' "$PROJECT_DIR/Makefile" | head -n1)
PKG_VERSION=$(sed -n 's/^PKG_VERSION:=//p' "$PROJECT_DIR/Makefile" | head -n1)
PKG_RELEASE=$(sed -n 's/^PKG_RELEASE:=//p' "$PROJECT_DIR/Makefile" | head -n1)
PKG_ARCH=$(sed -n 's/^[[:space:]]*PKGARCH:=//p' "$PROJECT_DIR/Makefile" | head -n1)
PKG_NAME=${PKG_NAME:-$(basename "$PROJECT_DIR")}
PKG_VERSION=${PKG_VERSION:-1.0.0}
PKG_RELEASE=${PKG_RELEASE:-1}
PKG_ARCH=${PKG_ARCH:-all}
VERSION="${PKG_VERSION}-r${PKG_RELEASE}"

if [ "$PKG_ARCH" = "all" ]; then
	PKG_APK_ARCH=noarch
else
	PKG_APK_ARCH=$PKG_ARCH
fi

pkg_depends() {
	sed -n 's/^[[:space:]]*DEPENDS:=//p' "$PROJECT_DIR/Makefile" | head -n1 |
		sed 's/^+//; s/[[:space:]]*+/, /g'
}

pkg_description() {
	sed -n "/^define Package\/${PKG_NAME}\/description/,/^endef/p" "$PROJECT_DIR/Makefile" |
		sed '1d;$d' |
		sed 's/^[[:space:]]*//' |
		sed '/^$/d' |
		tr '\n' ' ' |
		sed 's/[[:space:]]*$//'
}

stage_package() {
	stage=$1

	mkdir -p "$stage"

	if [ -d "$PROJECT_DIR/root" ]; then
		cp -a "$PROJECT_DIR/root/." "$stage/"
	fi

	if [ -d "$PROJECT_DIR/htdocs" ]; then
		mkdir -p "$stage/www"
		cp -a "$PROJECT_DIR/htdocs/." "$stage/www/"
	fi

	if [ -d "$PROJECT_DIR/bin/$PKG_ARCH" ]; then
		mkdir -p "$stage/usr/bin"
		cp -a "$PROJECT_DIR/bin/$PKG_ARCH/." "$stage/usr/bin/"
	fi

	for dir in etc/init.d etc/uci-defaults usr/libexec usr/bin usr/sbin; do
		if [ -d "$stage/$dir" ]; then
			find "$stage/$dir" -type f -exec chmod 0755 {} +
		fi
	done

	for dir in etc/config www usr/share; do
		if [ -d "$stage/$dir" ]; then
			find "$stage/$dir" -type f -exec chmod 0644 {} +
		fi
	done
}

stage_conffiles() {
	stage=$1

	if [ -d "$stage/etc/config" ]; then
		(
			cd "$stage"
			find etc/config -type f | sort | sed 's#^#/#'
		)
	fi
}

tar_repro() {
	tar --format=gnu --numeric-owner --owner=0 --group=0 \
		--sort=name --mtime="@$SOURCE_DATE_EPOCH" "$@"
}

require_command() {
	command -v "$1" >/dev/null 2>&1 || {
		printf 'error: required command not found: %s\n' "$1" >&2
		exit 1
	}
}
