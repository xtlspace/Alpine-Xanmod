#!/bin/sh
# Generate the x64v1/x64v2/x64v3 VM-oriented kernel configs from Alpine's
# virt.x86_64.config base and merge the key XanMod performance settings.
#
# Usage: generate-configs.sh <extracted-source-tree> [output-dir] [base-config]
set -eu

srctree="${1:?usage: generate-configs.sh <extracted-source-tree> [output-dir] [base-config]}"
outdir="${2:-$(pwd)/kernel}"
script_dir="$(cd -- "$(dirname "$0")" && pwd)"
base_config="${3:-$script_dir/../configs/virt.x86_64.config}"

srctree="$(cd "$srctree" && pwd)"
mkdir -p "$outdir"
outdir="$(cd "$outdir" && pwd)"

[ -f "$base_config" ] || {
	echo "ERROR: missing Alpine virt base config: $base_config" >&2
	exit 1
}
[ -x "$srctree/scripts/config" ] || [ -f "$srctree/scripts/config" ] || {
	echo "ERROR: kernel scripts/config not found in $srctree" >&2
	exit 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for flavor in x64v1 x64v2 x64v3; do
	case "$flavor" in
		x64v1) level=1 ;;
		x64v2) level=2 ;;
		x64v3) level=3 ;;
	esac

	build="$tmp/build-$flavor"
	mkdir -p "$build"
	cp "$base_config" "$build/.config"

	# Start from Alpine's VM-oriented virt config (virtio/scsi/nvme/9p,
	# virtiofs, basic networking and filesystems) and merge the important
	# XanMod performance settings that are controlled by kernel config.
	"$srctree/scripts/config" --file "$build/.config" \
		--enable GENERIC_CPU \
		--set-val X86_64_VERSION "$level" \
		--set-str LOCALVERSION "" \
		--disable LOCALVERSION_AUTO \
		--enable IKCONFIG \
		--enable IKCONFIG_PROC \
		--enable MODULE_COMPRESS \
		--disable MODULE_COMPRESS_XZ \
		--disable MODULE_COMPRESS_ZSTD \
		--enable MODULE_COMPRESS_GZIP \
		--enable MODULE_COMPRESS_ALL \
		--disable KERNEL_ZSTD \
		--disable KERNEL_XZ \
		--disable KERNEL_LZ4 \
		--disable KERNEL_LZO \
		--enable KERNEL_GZIP \
		--enable UEVENT_HELPER \
		--set-str UEVENT_HELPER_PATH "/sbin/hotplug" \
		--enable PREEMPT_DYNAMIC \
		--disable PREEMPT_NONE \
		--disable PREEMPT_VOLUNTARY \
		--enable PREEMPT_LAZY \
		--enable HZ_250 \
		--disable HZ_100 \
		--disable HZ_300 \
		--disable HZ_500 \
		--disable HZ_1000 \
		--enable NO_HZ_IDLE \
		--disable NO_HZ_FULL \
		--disable NO_HZ \
		--enable SCHED_AUTOGROUP \
		--enable SCHED_CORE \
		--enable SCHED_CLASS_EXT \
		--enable TCP_CONG_BBR \
		--enable DEFAULT_BBR \
		--enable NET_SCH_FQ \
		--enable NET_SCH_DEFAULT \
		--enable DEFAULT_FQ

	# Resolve new/changed Kconfig symbols with the Alpine edge Clang toolchain.
	make -s -C "$srctree" O="$build" ARCH=x86_64 LLVM=1 CC=clang olddefconfig

	# Validate XanMod profile and Alpine VM essentials.
	for opt in \
		BLK_DEV_INITRD DEVTMPFS DEVTMPFS_MOUNT \
		VIRTIO VIRTIO_PCI VIRTIO_BLK VIRTIO_NET VIRTIO_CONSOLE \
		EXT4_FS XFS_FS BTRFS_FS OVERLAY_FS SQUASHFS VFAT_FS \
		EFI EFI_STUB IKCONFIG IKCONFIG_PROC \
		SERIAL_8250 SERIAL_8250_CONSOLE \
		RD_GZIP MODULE_COMPRESS MODULE_COMPRESS_GZIP \
		UEVENT_HELPER PREEMPT_DYNAMIC PREEMPT_LAZY \
		TCP_CONG_BBR NET_SCH_FQ
	do
		if ! grep -Eq "^CONFIG_${opt}=[ym]$" "$build/.config"; then
			echo "ERROR: required option CONFIG_${opt} is missing for $flavor" >&2
			exit 1
		fi
	done
	grep -q "^CONFIG_X86_64_VERSION=${level}$" "$build/.config" || {
		echo "ERROR: CONFIG_X86_64_VERSION=${level} was not kept for $flavor" >&2
		exit 1
	}
	grep -q '^CONFIG_LOCALVERSION=""$' "$build/.config" || {
		echo "ERROR: CONFIG_LOCALVERSION was not cleared for $flavor" >&2
		exit 1
	}
	grep -q '^CONFIG_KERNEL_GZIP=y$' "$build/.config" || {
		echo "ERROR: CONFIG_KERNEL_GZIP is not enabled for $flavor" >&2
		exit 1
	}
	grep -q '^CONFIG_HZ=250$' "$build/.config" || {
		echo "ERROR: CONFIG_HZ=250 was not applied for $flavor" >&2
		exit 1
	}
	grep -q '^CONFIG_DEFAULT_TCP_CONG="bbr"$' "$build/.config" || {
		echo "ERROR: BBR is not the default TCP congestion control for $flavor" >&2
		exit 1
	}
	grep -q '^CONFIG_DEFAULT_FQ=y$' "$build/.config" || {
		echo "ERROR: fq is not the default qdisc for $flavor" >&2
		exit 1
	}

	cp "$build/.config" "$outdir/$flavor.config"
	echo ">> Generated $outdir/$flavor.config (CONFIG_X86_64_VERSION=$level, Alpine virt base)"
done
