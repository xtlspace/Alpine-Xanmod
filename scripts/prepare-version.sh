#!/bin/sh
# Prepare a XanMod tag inside an Alpine edge environment:
#   1. download and extract the tagged source archive
#   2. generate x64v1/x64v2/x64v3 kernel configs
#   3. update pkgver, _xanmod and sha512sums in kernel/APKBUILD
#
# Usage: prepare-version.sh <tag>   (run from the repository root)
set -eu

tag="${1:?usage: prepare-version.sh <tag>}"
case "$tag" in
	*-xanmod[0-9]*) ;;
	*)
		echo "ERROR: invalid XanMod tag: $tag" >&2
		exit 1
		;;
esac
case "$tag" in
	*[!0-9A-Za-z.-]*)
		echo "ERROR: invalid characters in tag: $tag" >&2
		exit 1
		;;
esac

repo_root="$(pwd)"
pkgver="${tag%-xanmod*}"
xanmod="${tag##*-xanmod}"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

url="https://gitlab.com/xanmod/linux/-/archive/${tag}/linux-${tag}.tar.bz2"
tarball="$tmp/linux-${tag}.tar.bz2"

echo ">> Downloading $url"
curl -fsSL --retry 3 --retry-delay 2 -o "$tarball" "$url"

mkdir -p "$tmp/src"
tar -xjf "$tarball" -C "$tmp/src"

srctree="$(find "$tmp/src" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
if [ -z "$srctree" ]; then
	echo "ERROR: extracted source tree not found" >&2
	exit 1
fi

echo ">> Trimming non-virt XanMod commits"
python3 "$repo_root/scripts/trim-xanmod.py" \
	"$srctree" "$tag" "$repo_root/scripts/xanmod-drop.txt" \
	"$repo_root/kernel/xanmod-trim.patch"

sh "$repo_root/scripts/generate-configs.sh" "$srctree" "$repo_root/kernel"
python3 "$repo_root/scripts/update-apkbuild.py" \
	"$repo_root/kernel/APKBUILD" \
	"$pkgver" "$xanmod" \
	"$tarball" \
	"$repo_root/kernel/xanmod-trim.patch" \
	"$repo_root/kernel/objtool-sigstack.patch" \
	"$repo_root/kernel/x64v1.config" \
	"$repo_root/kernel/x64v2.config" \
	"$repo_root/kernel/x64v3.config"
