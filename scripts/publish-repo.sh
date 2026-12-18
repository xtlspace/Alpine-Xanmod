#!/bin/sh
# Build and sign the APK repository for GitHub Pages inside alpine:edge.
# Expects downloaded APKs in /workspace/incoming (flat).
# Writes the repository site to /workspace/site.
# Required environment: ABUILD_PRIVATE_KEY
set -eu

workspace="${WORKSPACE:-/workspace}"
cd "$workspace"

if [ -z "${ABUILD_PRIVATE_KEY:-}" ]; then
	echo "ERROR: ABUILD_PRIVATE_KEY secret is not set" >&2
	exit 1
fi

apk add --no-cache abuild ca-certificates >/dev/null

rm -rf "$workspace/site"
site="$workspace/site"
mkdir -p "$site/x86_64" "$site/keys"

apk_count=0
for apk in "$workspace"/incoming/*.apk; do
	[ -f "$apk" ] || continue
	cp "$apk" "$site/x86_64/"
	apk_count=$((apk_count + 1))
done
if [ "$apk_count" -lt 6 ]; then
	echo "ERROR: expected at least 6 APKs (3 kernels + 3 dev packages), got $apk_count" >&2
	exit 1
fi

tmpkey="$(mktemp)"
trap 'rm -f "$tmpkey"' EXIT
printf '%s' "$ABUILD_PRIVATE_KEY" | base64 -d > "$tmpkey"
chmod 600 "$tmpkey"

mkdir -p /etc/apk/keys
cp "$workspace/keys/alpine-xanmod.rsa.pub" /etc/apk/keys/alpine-xanmod.rsa.pub

cd "$site/x86_64"
apk index --rewrite-arch x86_64 -o APKINDEX.tar.gz ./*.apk
abuild-sign -k "$tmpkey" -p alpine-xanmod.rsa.pub APKINDEX.tar.gz

cp "$workspace/keys/alpine-xanmod.rsa.pub" "$site/keys/alpine-xanmod.rsa.pub"

cat > "$site/index.html" <<'EOF'
<!doctype html>
<html>
<head><meta charset="utf-8"><title>Alpine XanMod APK repository</title></head>
<body>
<h1>Alpine XanMod APK repository</h1>
<p>Public signing key: <a href="keys/alpine-xanmod.rsa.pub">keys/alpine-xanmod.rsa.pub</a></p>
<p>Repository URL: add this Pages site root URL (no <code>/x86_64</code> suffix;
apk appends the architecture automatically) to <code>/etc/apk/repositories</code>.
The signed index is served from <code>x86_64/APKINDEX.tar.gz</code>.</p>
<p>Install the key into <code>/etc/apk/keys/</code>, add this repository URL to
<code>/etc/apk/repositories</code>, then run <code>apk update</code> and install
<code>linux-xanmod-x64v3</code> (or <code>x64v2</code> / <code>x64v1</code>).</p>
</body>
</html>
EOF

echo ">> Repository site ready at $site"
ls -lh "$site/x86_64"
