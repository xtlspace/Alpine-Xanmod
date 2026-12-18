#!/bin/sh
# Resolve the latest stable mainline XanMod tag from GitLab.
# RT tags (e.g. 7.3.9-rt1-xanmod1) and non-matching tags are excluded.
# LTS series have lower major/minor versions than the mainline series, so
# choosing the highest semantic version among matching tags yields mainline.
set -eu

api="${GITLAB_API:-https://gitlab.com/api/v4}"
project="${UPSTREAM_PROJECT:-xanmod%2Flinux}"

if ! command -v curl >/dev/null 2>&1; then
	echo "ERROR: curl is required" >&2
	exit 1
fi
if ! command -v jq >/dev/null 2>&1; then
	echo "ERROR: jq is required" >&2
	exit 1
fi

tags_json="$(curl -fsSL --retry 3 --retry-delay 2 \
	"$api/projects/$project/repository/tags?per_page=100&order_by=updated&sort=desc")"

tag="$(printf '%s' "$tags_json" \
	| jq -r '.[].name' \
	| grep -E '^[0-9]+\.[0-9]+\.[0-9]+-xanmod[0-9]+$' \
	| sort -V \
	| tail -n 1)"

if [ -z "$tag" ]; then
	echo "ERROR: no stable XanMod tag found" >&2
	exit 1
fi

printf '%s\n' "$tag"
