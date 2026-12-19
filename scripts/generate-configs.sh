#!/bin/sh
# Generate the x64v1/x64v2/x64v3 VM-oriented kernel configs from Alpine's
# virt.x86_64.config base and merge the selected XanMod performance settings.
#
# Target: headless KVM/QEMU + virtio guest, with minimal QEMU compatibility
# drivers (e1000/e1000e, ata_piix, sr_mod, ISO9660), BBRv3 + fq default and
# common nftables firewall modules.  No DEBUG_INFO/DWARF/BTF.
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

	# Start from Alpine's VM-oriented virt config and apply:
	#   - XanMod performance settings worth keeping for a virt guest
	#   - Alpine packaging compatibility (gzip kernel/modules, uevent helper)
	#   - headless KVM/QEMU + virtio trimming
	#   - DEBUG_INFO/DWARF/BTF disabled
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
		--disable DEBUG_KERNEL \
		--enable DEBUG_INFO_NONE \
		--disable DEBUG_INFO \
		--disable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT \
		--disable DEBUG_INFO_DWARF4 \
		--disable DEBUG_INFO_DWARF5 \
		--disable DEBUG_INFO_REDUCED \
		--disable DEBUG_INFO_BTF \
		--disable DEBUG_INFO_BTF_MODULES \
		--disable GDB_SCRIPTS \
		--disable DRM \
		--disable FB \
		--disable SOUND \
		--disable SND \
		--disable MEDIA_SUPPORT \
		--disable MEDIA \
		--disable USB_SUPPORT \
		--disable USB \
		--disable INPUT \
		--disable HID_SUPPORT \
		--disable HID \
		--disable INPUT_MOUSEDEV \
		--disable INPUT_EVDEV \
		--disable INPUT_UINPUT \
		--disable INPUT_KEYBOARD \
		--disable INPUT_MOUSE \
		--disable INPUT_MISC \
		--disable INPUT_JOYDEV \
		--disable INPUT_TABLET \
		--disable INPUT_TOUCHSCREEN \
		--disable HWMON \
		--disable THERMAL \
		--disable CPU_FREQ \
		--disable CPU_THERMAL \
		--disable WATCHDOG \
		--disable MFD \
		--disable NEW_LEDS \
		--disable LEDS_CLASS \
		--disable POWER_SUPPLY \
		--disable BACKLIGHT_CLASS_DEVICE \
		--disable LCD_CLASS_DEVICE \
		--disable I2C \
		--disable SPI \
		--disable MMC \
		--disable MTD \
		--disable IIO \
		--disable XEN \
		--disable SCHED_MC_PRIO \
		--disable HYPERV \
		--disable HYPERV_STORAGE \
		--disable HYPERV_NET \
		--disable HYPERV_KEYBOARD \
		--disable HYPERV_VSOCKETS \
		--disable VMWARE_BALLOON \
		--disable VMWARE_PVSCSI \
		--disable VMWARE_VMCI \
		--disable VMWARE_VMCI_VSOCKETS \
		--disable VBOXGUEST \
		--disable KVM \
		--disable KVM_INTEL \
		--disable KVM_AMD \
		--enable PARAVIRT \
		--enable PARAVIRT_CLOCK \
		--enable KVM_GUEST \
		--disable WLAN \
		--disable CFG80211 \
		--disable MAC80211 \
		--disable VIRTIO_INPUT \
		--disable ACPI_AC \
		--disable ACPI_BATTERY \
		--disable ACPI_BUTTON \
		--disable ACPI_TINY_POWER_BUTTON \
		--disable ACPI_FAN \
		--disable ACPI_THERMAL \
		--disable ACPI_PROCESSOR_AGGREGATOR \
		--disable ACPI_SBS \
		--disable ACPI_EC \
		--disable ACPI_EC_DEBUGFS \
		--disable ACPI_NFIT \
		--disable ACPI_APEI \
		--disable VMXNET3 \
		--disable NET_VENDOR_ALIBABA \
		--disable NET_VENDOR_AMAZON \
		--disable NET_VENDOR_ASIX \
		--disable NET_VENDOR_DAVICOM \
		--disable NET_VENDOR_ENGLEDER \
		--disable NET_VENDOR_FUNGIBLE \
		--disable NET_VENDOR_GOOGLE \
		--disable NET_VENDOR_HISILICON \
		--disable NET_VENDOR_MELLANOX \
		--disable NET_VENDOR_META \
		--disable NET_VENDOR_MICROCHIP \
		--disable NET_VENDOR_MICROSOFT \
		--disable NET_VENDOR_MUCSE \
		--disable NET_VENDOR_PENSANDO \
		--disable NET_VENDOR_VERTEXCOM \
		--disable NET_VENDOR_WANGXUN \
		--disable NET_VENDOR_XILINX \
		--disable NET_VENDOR_ZTE \
		--disable F2FS_FS \
		--disable EROFS_FS \
		--disable JFS_FS \
		--disable REISERFS_FS \
		--disable OCFS2_FS \
		--disable GFS2_FS \
		--disable NILFS2_FS \
		--disable ZONEFS_FS \
		--disable UDF_FS \
		--disable EXFAT_FS \
		--disable NTFS3_FS \
		--disable NTFS_FS \
		--disable MSDOS_FS \
		--disable NFS_FS \
		--disable NFSD \
		--disable CIFS \
		--disable SMB_SERVER \
		--disable CEPH_FS \
		--disable AFS_FS \
		--disable CRYPTO_DEV_CCP \
		--disable CRYPTO_DEV_CCP_DD \
		--disable CRYPTO_DEV_SP_CCP \
		--disable CRYPTO_DEV_QAT \
		--disable CRYPTO_DEV_QAT_DH895xCC \
		--disable CRYPTO_DEV_QAT_C3XXX \
		--disable CRYPTO_DEV_QAT_C62X \
		--disable CRYPTO_DEV_QAT_4XXX \
		--disable CRYPTO_DEV_QAT_420XX \
		--disable CRYPTO_DEV_QAT_6XXX \
		--disable CRYPTO_DEV_QAT_DH895xCCVF \
		--disable CRYPTO_DEV_QAT_C3XXXVF \
		--disable CRYPTO_DEV_QAT_C62XVF \
		--disable CRYPTO_DEV_QAT_ERROR_INJECTION \
		--disable CRYPTO_DEV_PADLOCK \
		--disable CRYPTO_DEV_PADLOCK_AES \
		--disable CRYPTO_DEV_PADLOCK_SHA \
		--disable NF_FLOW_TABLE \
		--disable NF_FLOW_TABLE_INET \
		--disable NF_FLOW_TABLE_PROCFS \
		--disable NFT_FLOW_OFFLOAD \
		--disable NFT_COMPAT \
		--disable NETFILTER_XTABLES \
		--disable IP_NF_IPTABLES \
		--disable IP6_NF_IPTABLES \
		--disable BRIDGE_NF_EBTABLES \
		--disable NF_TABLES_NETDEV \
		--disable NF_TABLES_BRIDGE \
		--disable NF_TABLES_ARP \
		--disable NF_CT_NETLINK_TIMEOUT \
		--disable NF_CT_NETLINK_HELPER \
		--disable NF_CONNTRACK_BRIDGE \
		--disable NF_CONNTRACK_AMANDA \
		--disable NF_CONNTRACK_FTP \
		--disable NF_CONNTRACK_H323 \
		--disable NF_CONNTRACK_IRC \
		--disable NF_CONNTRACK_BROADCAST \
		--disable NF_CONNTRACK_NETBIOS_NS \
		--disable NF_CONNTRACK_SNMP \
		--disable NF_CONNTRACK_PPTP \
		--disable NF_CONNTRACK_SANE \
		--disable NF_CONNTRACK_SIP \
		--disable NF_CONNTRACK_TFTP \
		--disable NF_NAT_AMANDA \
		--disable NF_NAT_FTP \
		--disable NF_NAT_IRC \
		--disable NF_NAT_SIP \
		--disable NF_NAT_TFTP \
		--disable NF_NAT_SNMP_BASIC \
		--disable NF_NAT_PPTP \
		--disable NF_NAT_H323 \
		--disable NFT_NUMGEN \
		--disable NFT_CONNLIMIT \
		--disable NFT_TUNNEL \
		--disable NFT_QUEUE \
		--disable NFT_QUOTA \
		--disable NFT_HASH \
		--disable NFT_FIB \
		--disable NFT_FIB_INET \
		--disable NFT_XFRM \
		--disable NFT_SOCKET \
		--disable NFT_OSF \
		--disable NFT_TPROXY \
		--disable NFT_SYNPROXY \
		--disable NFT_DUP_NETDEV \
		--disable NFT_FWD_NETDEV \
		--disable NFT_FIB_NETDEV \
		--disable NFT_REJECT_NETDEV

	# Resolve new/changed Kconfig symbols with the Alpine edge Clang toolchain.
	make -s -C "$srctree" O="$build" ARCH=x86_64 LLVM=1 CC=clang olddefconfig

	# Validate XanMod profile and KVM/virtio essentials.
	for opt in \
		BLK_DEV_INITRD DEVTMPFS DEVTMPFS_MOUNT \
		VIRTIO VIRTIO_PCI VIRTIO_BLK VIRTIO_NET VIRTIO_CONSOLE \
		SCSI_VIRTIO VIRTIO_FS \
		E1000 E1000E ATA_PIIX BLK_DEV_SR ISO9660_FS \
		EXT4_FS XFS_FS BTRFS_FS OVERLAY_FS SQUASHFS VFAT_FS \
		EFI EFI_STUB IKCONFIG IKCONFIG_PROC \
		SERIAL_8250 SERIAL_8250_CONSOLE VT VGA_CONSOLE \
		RD_GZIP MODULE_COMPRESS MODULE_COMPRESS_GZIP \
		UEVENT_HELPER PREEMPT_DYNAMIC PREEMPT_LAZY \
		TCP_CONG_BBR NET_SCH_FQ \
		NF_TABLES NF_CONNTRACK NF_NAT \
		NFT_CT NFT_LOG NFT_LIMIT NFT_NAT NFT_MASQ NFT_REDIR NFT_REJECT \
		KVM_GUEST PARAVIRT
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

	# Reject leftover unwanted features/drivers.
	for opt in \
		DEBUG_INFO DEBUG_INFO_DWARF5 DEBUG_INFO_BTF DEBUG_INFO_BTF_MODULES \
		DRM FB SOUND SND MEDIA_SUPPORT USB_SUPPORT USB HID_SUPPORT HID \
		INPUT_EVDEV INPUT_MOUSEDEV INPUT_UINPUT INPUT_KEYBOARD INPUT_MOUSE \
		HWMON CPU_FREQ WATCHDOG MFD LEDS_CLASS POWER_SUPPLY \
		XEN HYPERV VMWARE_BALLOON VBOXGUEST KVM KVM_INTEL KVM_AMD \
		F2FS_FS JFS_FS GFS2_FS OCFS2_FS NFS_FS NFSD CIFS SMB_SERVER \
		NTFS_FS NTFS3_FS EXFAT_FS \
		IP_NF_IPTABLES IP6_NF_IPTABLES BRIDGE_NF_EBTABLES NETFILTER_XTABLES \
		NF_FLOW_TABLE NFT_FLOW_OFFLOAD NFT_COMPAT \
		CRYPTO_DEV_CCP CRYPTO_DEV_QAT CRYPTO_DEV_PADLOCK \
		NF_CONNTRACK_FTP NF_CONNTRACK_SIP NF_CONNTRACK_IRC \
		NFT_QUOTA NFT_SOCKET NFT_XFRM NFT_TPROXY
	do
		if grep -Eq "^CONFIG_${opt}=[ym]$" "$build/.config"; then
			echo "ERROR: unwanted option CONFIG_${opt} is still enabled for $flavor" >&2
			exit 1
		fi
	done

	cp "$build/.config" "$outdir/$flavor.config"
	echo ">> Generated $outdir/$flavor.config (CONFIG_X86_64_VERSION=$level, trimmed virt base)"
done
