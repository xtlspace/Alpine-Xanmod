#!/bin/sh
# Generate the x64v1/x64v2/x64v3 configs from Alpine's virt.x86_64.config
# base, preserving all capabilities of the Alpine virt kernel and adding the
# selected XanMod performance settings plus Incus-compatible quota support.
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

	# Keep the full Alpine virt feature set. Only apply XanMod performance
	# tuning, Alpine packaging settings, explicit quota support and the
	# agreed DEBUG_INFO/BTF disablement.
	"$srctree/scripts/config" --file "$build/.config" \
		--keep-case \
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
		--enable DEFAULT_FQ \
		--enable DEBUG_INFO_NONE \
		--disable DEBUG_INFO \
		--disable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT \
		--disable DEBUG_INFO_DWARF4 \
		--disable DEBUG_INFO_DWARF5 \
		--disable DEBUG_INFO_REDUCED \
		--disable DEBUG_INFO_BTF \
		--disable DEBUG_INFO_BTF_MODULES \
		--disable GDB_SCRIPTS \
		--enable QUOTA \
		--module QFMT_V1 \
		--module QFMT_V2 \
		--module QUOTA_TREE \
		--enable QUOTA_NETLINK_INTERFACE

	# Resolve new/changed Kconfig symbols with the Alpine edge Clang toolchain.
	make -s -C "$srctree" O="$build" ARCH=x86_64 LLVM=1 CC=clang olddefconfig

	# Validate XanMod profile, full Alpine virt support and Incus quota support.
	for opt in \
		BLK_DEV_INITRD DEVTMPFS DEVTMPFS_MOUNT \
		VIRTIO VIRTIO_PCI VIRTIO_BLK VIRTIO_NET VIRTIO_CONSOLE \
		SCSI_VIRTIO VIRTIO_FS \
		DRM FB SOUND SND USB USB_SUPPORT INPUT HID \
		EXT4_FS XFS_FS BTRFS_FS F2FS_FS OVERLAY_FS SQUASHFS VFAT_FS \
		EFI EFI_STUB IKCONFIG IKCONFIG_PROC \
		SERIAL_8250 SERIAL_8250_CONSOLE VT VGA_CONSOLE \
		RD_GZIP MODULE_COMPRESS MODULE_COMPRESS_GZIP \
		UEVENT_HELPER PREEMPT_DYNAMIC PREEMPT_LAZY \
		TCP_CONG_BBR NET_SCH_FQ \
		NF_TABLES NF_CONNTRACK NF_NAT \
		NFT_CT NFT_LOG NFT_LIMIT NFT_NAT NFT_MASQ NFT_REDIR NFT_REJECT \
		NETFILTER_XTABLES IP_NF_IPTABLES IP6_NF_IPTABLES \
		KVM KVM_INTEL KVM_AMD KVM_GUEST PARAVIRT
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
	grep -q '^CONFIG_DEBUG_INFO_NONE=y$' "$build/.config" || {
		echo "ERROR: DEBUG_INFO_NONE was not applied for $flavor" >&2
		exit 1
	}
	# Match the quota options of the original Alpine virt config after
	# Kconfig expansion: QUOTA=y, quota format v1/v2 and quota tree as modules.
	grep -q '^CONFIG_QUOTA=y$' "$build/.config" || {
		echo "ERROR: CONFIG_QUOTA=y is required for ext4 prjquota/Incus support ($flavor)" >&2
		exit 1
	}
	for opt in QFMT_V1 QFMT_V2 QUOTA_TREE; do
		grep -q "^CONFIG_${opt}=m$" "$build/.config" || {
			echo "ERROR: CONFIG_${opt}=m is required to match Alpine virt quota config ($flavor)" >&2
			exit 1
		}
	done
	grep -q '^CONFIG_QUOTA_NETLINK_INTERFACE=y$' "$build/.config" || {
		echo "ERROR: CONFIG_QUOTA_NETLINK_INTERFACE=y is required ($flavor)" >&2
		exit 1
	}
	grep -q '^CONFIG_QUOTACTL=y$' "$build/.config" || {
		echo "ERROR: CONFIG_QUOTACTL=y is required ($flavor)" >&2
		exit 1
	}

	# Reject debug info/BTF leakage.
	for opt in DEBUG_INFO DEBUG_INFO_DWARF5 DEBUG_INFO_BTF DEBUG_INFO_BTF_MODULES; do
		if grep -Eq "^CONFIG_${opt}=[ym]$" "$build/.config"; then
			echo "ERROR: unwanted option CONFIG_${opt} is enabled for $flavor" >&2
			exit 1
		fi
	done

	cp "$build/.config" "$outdir/$flavor.config"
	echo ">> Generated $outdir/$flavor.config (CONFIG_X86_64_VERSION=$level, full Alpine virt base)"
done
