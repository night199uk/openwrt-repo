#!/bin/sh
# Build packages for the projects listed in projects.conf.
#
# Usage:
#   scripts/build.sh ipk [project ...]
#   scripts/build.sh apk [project ...]
#   scripts/build.sh all
#   scripts/build.sh repo [make-repo options]
#   scripts/build.sh serve-repo [repo-directory]
#   scripts/build.sh openwrt <project> [--openwrt DIR]
#   scripts/build.sh install-apk-tools

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
PROJECTS_DIR=${PROJECTS_DIR:-"$(CDPATH= cd -- "$REPO_ROOT/.." && pwd)"}
PROJECTS_CONF=${PROJECTS_CONF:-"$REPO_ROOT/projects.conf"}

list_projects() {
	sed -e 's/#.*//' -e 's/[[:space:]]//g' "$PROJECTS_CONF" | sed '/^$/d'
}

resolve_project() {
	name=$1
	case "$name" in
		/*)
			[ -d "$name" ] && (CDPATH= cd -- "$name" && pwd)
			;;
		*)
			[ -d "$PROJECTS_DIR/$name" ] &&
				(CDPATH= cd -- "$PROJECTS_DIR/$name" && pwd)
			;;
	esac
}

prebuild_project() {
	dir=$1
	if [ -x "$dir/scripts/prebuild.sh" ]; then
		printf 'Prebuilding %s\n' "$(basename "$dir")"
		(
			cd "$dir"
			./scripts/prebuild.sh
		)
	fi
}

build_format() {
	format=$1
	shift

	if [ $# -eq 0 ]; then
		set -- $(list_projects)
	fi

	for name in "$@"; do
		dir=$(resolve_project "$name") || {
			echo "error: project not found: $name" >&2
			exit 1
		}
		if [ "${SKIP_PREBUILD:-0}" != 1 ]; then
			prebuild_project "$dir"
		fi
		PROJECT_DIR=$dir "$SCRIPT_DIR/build-$format.sh"
	done
}

case "${1:-}" in
	ipk)
		shift
		build_format ipk "$@"
		;;
	apk)
		shift
		build_format apk "$@"
		;;
	all|packages)
		shift
		SKIP_PREBUILD=0 build_format ipk "$@"
		SKIP_PREBUILD=1 build_format apk "$@"
		;;
	install-apk-tools)
		shift
		exec "$SCRIPT_DIR/install-apk-tools.sh" "$@"
		;;
	repo)
		shift
		exec "$SCRIPT_DIR/make-repo.sh" "$@"
		;;
	serve-repo)
		shift
		exec "$SCRIPT_DIR/serve-repo.sh" "$@"
		;;
	openwrt)
		shift
		[ $# -ge 1 ] || {
			echo 'error: specify a project, for example: build.sh openwrt luci-app-signalk' >&2
			exit 2
		}
		name=$1
		shift
		dir=$(resolve_project "$name") || {
			echo "error: project not found: $name" >&2
			exit 1
		}
		prebuild_project "$dir"
		PROJECT_DIR=$dir "$SCRIPT_DIR/build-openwrt.sh" "$@"
		;;
	*)
		cat >&2 <<'EOF'
Usage: scripts/build.sh <command>

Commands:
  ipk [project ...]       Build .ipk packages, all projects by default
  apk [project ...]       Build .apk packages, all projects by default
  all                     Build both formats for all projects
  repo                    Generate the shared signed repository
  serve-repo              Serve the generated repository locally
  openwrt <project>       Build a project inside an OpenWrt tree
  install-apk-tools       Build a local apk-tools 3 binary in .tools/apk

Examples:
  scripts/build.sh all
  scripts/build.sh ipk luci-app-ocean-mode
  scripts/build.sh apk luci-app-signalk
  scripts/build.sh repo
  scripts/build.sh openwrt luci-app-ocean-mode --openwrt ~/Development/github/openwrt
EOF
		exit 2
		;;
esac
