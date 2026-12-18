#!/bin/sh
# Build one kernel flavor inside an alpine:edge container.
# Required environment:
#   FLAVOR              x64v1, x64v2 or x64v3
#   ABUILD_PRIVATE_KEY  base64 encoded abuild signing private key
# Optional:
#   WORKSPACE           repository mount point (default /workspace)
#
# All makedepends are installed explicitly here; abuild itself is invoked
# without -r so no root/abuild-apk helper is needed inside the container.
set -eu

flavor="${FLAVOR:?FLAVOR must be set to x64v1, x64v2 or x64v3}"
case "$flavor" in
	x64v1|x64v2|x64v3) ;;
	*) echo "ERROR: unsupported FLAVOR: $flavor" >&2; exit 1 ;;
esac

if [ -z "${ABUILD_PRIVATE_KEY:-}" ]; then
	echo "ERROR: ABUILD_PRIVATE_KEY secret is not set" >&2
	exit 1
fi

workspace="${WORKSPACE:-/workspace}"
cd "$workspace"

echo ">> Installing Alpine build dependencies"
apk add --no-cache \
	alpine-sdk abuild build-base clang lld llvm pahole bc perl \
	openssl openssl-dev zstd python3 bash mawk diffutils findutils grep sed \
	elfutils elfutils-dev linux-headers bpftool kmod tar xz bzip2 \
	gmp-dev mpc1-dev mpfr-dev patch git flex bison ca-certificates \
	installkernel mkinitfs >/dev/null

# Dedicated non-root abuild user.
if ! id builder >/dev/null 2>&1; then
	adduser -D -h /home/builder -s /bin/sh builder
fi

mkdir -p /home/builder/.abuild /home/builder/.cache/abuild /etc/apk/keys
printf '%s' "$ABUILD_PRIVATE_KEY" | base64 -d > /home/builder/.abuild/alpine-xanmod.rsa
chmod 600 /home/builder/.abuild/alpine-xanmod.rsa
cp "$workspace/keys/alpine-xanmod.rsa.pub" /home/builder/.abuild/alpine-xanmod.rsa.pub
cp "$workspace/keys/alpine-xanmod.rsa.pub" /etc/apk/keys/alpine-xanmod.rsa.pub

# Copy the prepared APKBUILD and configs into a writable build directory.
rm -rf /build /out
mkdir -p /build /out/repo
cp -a "$workspace/kernel/." /build/
chown -R builder:builder /build /out /home/builder

# Point abuild at the builder key and our isolated output/source caches.
cat >> /etc/abuild.conf <<'EOF'
PACKAGER="Alpine XanMod <xanmod@users.noreply.github.com>"
PACKAGER_PRIVKEY="/home/builder/.abuild/alpine-xanmod.rsa"
REPODEST="/out/repo"
SRCDEST="/home/builder/.cache/abuild"
EOF

echo ">> Building $flavor"
# All makedepends were installed above, so no -r / abuild-apk helper is needed.
su builder -c "cd /build && FLAVOR='$flavor' abuild"

mkdir -p "$workspace/out/$flavor"
find /out/repo -type f -name '*.apk' -exec cp -v {} "$workspace/out/$flavor/" \;
if [ -z "$(find "$workspace/out/$flavor" -type f -name '*.apk' -print -quit)" ]; then
	echo "ERROR: no APK was produced for $flavor" >&2
	exit 1
fi
