#!/bin/sh
# Install the latest Alpine XanMod virt kernel from GitHub Pages.
#
# - Detects x86-64-v1/v2/v3 from /proc/cpuinfo (can be overridden with --level)
# - Resolves the latest package version from the Pages APKINDEX
# - Downloads the matching APK(s) and installs with:
#     apk add --upgrade --allow-untrusted ./linux-xanmod-<level>-<version>.apk
# - Updates extlinux or GRUB so the new kernel becomes the default boot entry
# - Supports --with-dev, --version, --dry-run, --skip-bootloader
set -eu
PATH="${PATH:-/usr/bin:/bin}:/usr/sbin:/sbin:/usr/bin:/bin"
export PATH

REPO_URL="${XANMOD_REPO_URL:-https://xtlspace.github.io/Alpine-Xanmod}"
REPO_URL="${REPO_URL%/}"

LEVEL_OVERRIDE=""
VERSION_OVERRIDE=""
WITH_DEV=0
DRY_RUN=0
SKIP_BOOTLOADER=0
BOOTLOADER="auto"
TMP_DIR=""

usage() {
	cat <<'EOF'
Usage: install-xanmod.sh [options]

Downloads the latest XanMod virt APK matching this CPU from GitHub Pages and
installs it with "apk add --upgrade --allow-untrusted". By default it also
updates extlinux or GRUB so the installed kernel becomes the default boot entry.

Options:
  --level v1|v2|v3       Override automatic x86-64 level detection
  --with-dev             Also download and install the matching -dev package
  --version <pkgver>     Install a specific package version instead of latest
  --dry-run              Show detected level, version, URLs and planned actions
  --skip-bootloader      Install kernel only; do not update bootloader config
  --bootloader MODE      auto (default), extlinux, grub or none
  -h, --help             Show this help

Environment:
  XANMOD_REPO_URL        Override repository base (default: GitHub Pages site)
EOF
}

info() {
	printf '>>> %s\n' "$*" >&2
}

warn() {
	printf 'WARNING: %s\n' "$*" >&2
}

die() {
	printf 'ERROR: %s\n' "$*" >&2
	exit 1
}

cleanup() {
	if [ -n "${TMP_DIR:-}" ] && [ -d "$TMP_DIR" ]; then
		rm -rf "$TMP_DIR"
	fi
}
trap cleanup EXIT HUP INT TERM

need_arg() {
	[ "$#" -ge 2 ] || die "option $1 requires a value"
}

while [ "$#" -gt 0 ]; do
	case "$1" in
		--level)
			need_arg "$1" "$@"
			LEVEL_OVERRIDE="$2"
			shift 2
			;;
		--level=*)
			LEVEL_OVERRIDE="${1#--level=}"
			shift
			;;
		--version)
			need_arg "$1" "$@"
			VERSION_OVERRIDE="$2"
			shift 2
			;;
		--version=*)
			VERSION_OVERRIDE="${1#--version=}"
			shift
			;;
		--with-dev)
			WITH_DEV=1
			shift
			;;
		--dry-run)
			DRY_RUN=1
			shift
			;;
		--skip-bootloader)
			SKIP_BOOTLOADER=1
			shift
			;;
		--bootloader)
			need_arg "$1" "$@"
			BOOTLOADER="$2"
			shift 2
			;;
		--bootloader=*)
			BOOTLOADER="${1#--bootloader=}"
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		--)
			shift
			break
			;;
		*)
			die "unknown argument: $1 (use --help)"
			;;
	esac
done

case "$BOOTLOADER" in
	auto|extlinux|grub|none) ;;
	*) die "invalid --bootloader value: $BOOTLOADER (expected auto, extlinux, grub or none)" ;;
esac

if [ -n "$LEVEL_OVERRIDE" ]; then
	case "$LEVEL_OVERRIDE" in
		v1|x64v1) LEVEL_OVERRIDE="x64v1" ;;
		v2|x64v2) LEVEL_OVERRIDE="x64v2" ;;
		v3|x64v3) LEVEL_OVERRIDE="x64v3" ;;
		*) die "invalid --level value: $LEVEL_OVERRIDE (expected v1, v2 or v3)" ;;
	esac
fi

if [ -n "$VERSION_OVERRIDE" ]; then
	case "$VERSION_OVERRIDE" in
		*[!0-9A-Za-z._-]*|"")
			die "invalid --version value: $VERSION_OVERRIDE"
			;;
	esac
fi

CPU_FLAGS=""

has_flag() {
	case "$CPU_FLAGS" in
		*" $1 "*) return 0 ;;
		*) return 1 ;;
	esac
}

has_all_flags() {
	for flag in "$@"; do
		has_flag "$flag" || return 1
	done
	return 0
}

detect_cpu_level() {
	arch="$(uname -m 2>/dev/null || true)"
	[ "$arch" = "x86_64" ] || die "unsupported architecture '$arch'; only x86_64 is supported"
	[ -r /proc/cpuinfo ] || die "cannot read /proc/cpuinfo"

	flags="$(sed -n '/^flags[[:space:]]*:/{s/^[^:]*:[[:space:]]*//p;q;}' /proc/cpuinfo)"
	[ -n "$flags" ] || die "could not read CPU flags from /proc/cpuinfo"
	CPU_FLAGS=" $flags "

	if [ -n "$LEVEL_OVERRIDE" ]; then
		printf '%s\n' "$LEVEL_OVERRIDE"
		return 0
	fi

	if has_all_flags cx16 lahf_lm popcnt pni sse4_1 sse4_2 ssse3; then
		if has_all_flags abm avx avx2 bmi1 bmi2 f16c fma movbe xsave; then
			printf 'x64v3\n'
		else
			printf 'x64v2\n'
		fi
	else
		printf 'x64v1\n'
	fi
}

fetch_url() {
	url="$1"
	out="$2"
	if command -v curl >/dev/null 2>&1; then
		if curl -fsSL --retry 3 --connect-timeout 15 -o "$out" "$url"; then
			return 0
		fi
	fi
	if command -v wget >/dev/null 2>&1; then
		if wget -q -O "$out" "$url"; then
			return 0
		fi
	fi
	return 1
}

resolve_latest_version() {
	pkg_level="$1"
	index_url="$REPO_URL/x86_64/APKINDEX.tar.gz"
	index_file="$TMP_DIR/APKINDEX.tar.gz"

	info "Fetching $index_url"
	fetch_url "$index_url" "$index_file" || die "failed to download $index_url"

	index_text="$(gzip -dc "$index_file" 2>/dev/null | tar -xOf - APKINDEX 2>/dev/null || true)"
	if [ -z "$index_text" ]; then
		index_text="$(tar -xOzf "$index_file" APKINDEX 2>/dev/null || true)"
	fi
	[ -n "$index_text" ] || die "could not extract APKINDEX from $index_url"

	version="$(printf '%s\n' "$index_text" | awk -v pkg="linux-xanmod-${pkg_level}" '
		BEGIN { found = 0 }
		/^P:/ { p = substr($0, 3); v = ""; next }
		/^V:/ { v = substr($0, 3); next }
		/^$/ {
			if (p == pkg && v != "") {
				print v
				found = 1
				exit
			}
			p = ""; v = ""; next
		}
		END {
			if (!found && p == pkg && v != "")
				print v
		}
	')"
	version="$(printf '%s' "$version" | tr -d '\r\n')"
	[ -n "$version" ] || die "package linux-xanmod-${pkg_level} not found in APKINDEX"
	printf '%s\n' "$version"
}

detect_bootloader() {
	extlinux_present=0
	grub_ready=0

	if [ -f /boot/extlinux.conf ] && command -v update-extlinux >/dev/null 2>&1; then
		extlinux_present=1
	fi
	if command -v grub-mkconfig >/dev/null 2>&1 && [ -f /etc/default/grub ]; then
		if [ -f /boot/grub/grub.cfg ] || [ -f /boot/grub2/grub.cfg ]; then
			grub_ready=1
		fi
	fi

	case "$BOOTLOADER" in
		none)
			printf 'none\n'
			return 0
			;;
		extlinux)
			command -v update-extlinux >/dev/null 2>&1 || die "extlinux requested but update-extlinux was not found"
			[ -f /etc/update-extlinux.conf ] || die "extlinux requested but /etc/update-extlinux.conf was not found"
			[ -f /boot/extlinux.conf ] || die "extlinux requested but /boot/extlinux.conf was not found"
			printf 'extlinux\n'
			return 0
			;;
		grub)
			[ "$grub_ready" = "1" ] || die "GRUB requested but grub-mkconfig/grub.cfg was not found"
			printf 'grub\n'
			return 0
			;;
	esac

	if [ "$extlinux_present" = "1" ] && [ "$grub_ready" = "1" ]; then
		# On UEFI systems GRUB is the common Alpine choice; otherwise extlinux.
		if [ -d /sys/firmware/efi ]; then
			printf 'grub\n'
		else
			printf 'extlinux\n'
		fi
	elif [ "$grub_ready" = "1" ]; then
		printf 'grub\n'
	elif [ "$extlinux_present" = "1" ]; then
		printf 'extlinux\n'
	else
		printf 'none\n'
	fi
}

backup_file() {
	file="$1"
	LAST_BACKUP=""
	[ -e "$file" ] || return 0
	stamp="$(date +%Y%m%d%H%M%S)"
	backup="${file}.xanmod-bak.${stamp}"
	cp -p "$file" "$backup"
	LAST_BACKUP="$backup"
	info "Backed up $file -> $backup"
}

set_conf_key() {
	file="$1"
	key="$2"
	value="$3"
	if grep -q "^[[:space:]]*${key}=" "$file"; then
		sed -i "s|^[[:space:]]*${key}=.*|${key}=${value}|" "$file"
	else
		printf '\n%s=%s\n' "$key" "$value" >> "$file"
	fi
}

update_extlinux_boot() {
	level="$1"
	command -v update-extlinux >/dev/null 2>&1 || die "update-extlinux command not found"
	[ -f /etc/update-extlinux.conf ] || die "/etc/update-extlinux.conf not found"

	backup_file /etc/update-extlinux.conf
	extlinux_conf_backup="$LAST_BACKUP"
	extlinux_boot_backup=""
	if [ -f /boot/extlinux.conf ]; then
		backup_file /boot/extlinux.conf
		extlinux_boot_backup="$LAST_BACKUP"
	fi

	set_conf_key /etc/update-extlinux.conf default "$level"
	# update-extlinux only updates /boot/extlinux.conf when overwrite=1.
	set_conf_key /etc/update-extlinux.conf overwrite 1

	info "Regenerating extlinux configuration"
	if ! update-extlinux; then
		cp -p "$extlinux_conf_backup" /etc/update-extlinux.conf
		[ -n "$extlinux_boot_backup" ] && cp -p "$extlinux_boot_backup" /boot/extlinux.conf
		die "update-extlinux failed"
	fi

	[ -f /boot/extlinux.conf ] || die "/boot/extlinux.conf was not generated"
	if ! awk -v label="$level" -v kernel="vmlinuz-${level}" '
		function finish_block() {
			if (in_block && is_default && kernel_name == kernel)
				ok = 1
		}
		/^[[:space:]]*LABEL[[:space:]]+/ {
			finish_block()
			in_block = ($2 == label)
			is_default = 0
			kernel_name = ""
			next
		}
		in_block && /^[[:space:]]*LINUX[[:space:]]+/ {
			kernel_name = $2
			next
		}
		in_block && /^[[:space:]]*MENU[[:space:]]+DEFAULT/ {
			is_default = 1
			next
		}
		END {
			finish_block()
			exit (ok ? 0 : 1)
		}
	' /boot/extlinux.conf; then
		cp -p "$extlinux_conf_backup" /etc/update-extlinux.conf
		[ -n "$extlinux_boot_backup" ] && cp -p "$extlinux_boot_backup" /boot/extlinux.conf
		die "extlinux default entry for $level was not set correctly"
	fi
	info "extlinux default is now LABEL $level (vmlinuz-$level)"
}

find_grub_target_path() {
	cfg="$1"
	target="$2"
	awk -v target="$target" '
		function join_path(n,   i, p) {
			p = ""
			for (i = 0; i < n; i++) {
				if (i > 0)
					p = p ">"
				p = p sub_idx[i]
			}
			return p
		}
		BEGIN {
			brace_depth = 0
			menu_level = 0
			target_path = ""
			cur_entry_path = ""
		}
		{
			raw = $0
			clean = raw
			# Ignore ${var} expansions when counting braces.
			gsub(/\$\{[^}]*\}/, "", clean)

			if (raw ~ /^[[:space:]]*(menuentry|submenu)[[:space:]]/) {
				is_sub = (raw ~ /^[[:space:]]*submenu[[:space:]]/)
				if (is_sub) {
					sub_idx[menu_level] = sub_cnt[menu_level]
					sub_cnt[menu_level]++
					block_type[brace_depth] = "submenu"
					menu_level++
					sub_cnt[menu_level] = 0
				} else {
					entry_idx = sub_cnt[menu_level]
					sub_cnt[menu_level]++
					cur_entry_path = join_path(menu_level)
					if (menu_level > 0)
						cur_entry_path = cur_entry_path ">"
					cur_entry_path = cur_entry_path entry_idx
					block_type[brace_depth] = "menuentry"
				}
			}

			if (cur_entry_path != "" &&
			    raw ~ /^[[:space:]]*(linux|linuxefi|linux16)[[:space:]]/ &&
			    index(raw, target) > 0) {
				target_path = cur_entry_path
			}

			opens = gsub(/\{/, "{", clean)
			closes = gsub(/\}/, "}", clean)
			for (i = 0; i < opens; i++) {
				if (block_type[brace_depth] == "")
					block_type[brace_depth] = "other"
				brace_depth++
			}
			for (i = 0; i < closes; i++) {
				if (brace_depth > 0) {
					brace_depth--
					if (block_type[brace_depth] == "submenu" && menu_level > 0)
						menu_level--
					if (block_type[brace_depth] == "menuentry")
						cur_entry_path = ""
					block_type[brace_depth] = ""
				}
			}
		}
		END {
			if (target_path != "")
				print target_path
		}
	' "$cfg"
}

set_grub_default() {
	file="$1"
	value="$2"
	if grep -q '^[[:space:]]*GRUB_DEFAULT=' "$file"; then
		sed -i "s|^[[:space:]]*GRUB_DEFAULT=.*|GRUB_DEFAULT=\"${value}\"|" "$file"
	else
		printf '\nGRUB_DEFAULT="%s"\n' "$value" >> "$file"
	fi
}

update_grub_boot() {
	level="$1"
	command -v grub-mkconfig >/dev/null 2>&1 || die "grub-mkconfig command not found"
	[ -f /etc/default/grub ] || die "/etc/default/grub not found"

	grub_cfg=""
	for candidate in /boot/grub/grub.cfg /boot/grub2/grub.cfg; do
		if [ -f "$candidate" ]; then
			grub_cfg="$candidate"
			break
		fi
	done
	[ -n "$grub_cfg" ] || die "GRUB configuration (grub.cfg) not found"

	tmp_cfg="$TMP_DIR/grub.cfg.candidate"
	info "Generating temporary GRUB configuration"
	grub-mkconfig -o "$tmp_cfg" >/dev/null 2>&1 || die "grub-mkconfig failed"

	target_path="$(find_grub_target_path "$tmp_cfg" "vmlinuz-${level}")"
	if [ -z "$target_path" ]; then
		die "grub-mkconfig did not detect /boot/vmlinuz-${level}; refusing to change boot config"
	fi
	info "Found GRUB entry path for vmlinuz-${level}: $target_path"

	backup_file /etc/default/grub
	grub_default_backup="$LAST_BACKUP"
	backup_file "$grub_cfg"
	grub_cfg_backup="$LAST_BACKUP"

	set_grub_default /etc/default/grub "$target_path"
	info "Regenerating $grub_cfg"
	if ! grub-mkconfig -o "$grub_cfg" >/dev/null 2>&1; then
		# Restore previous boot files if regeneration fails.
		[ -n "$grub_default_backup" ] && cp -p "$grub_default_backup" /etc/default/grub
		[ -n "$grub_cfg_backup" ] && cp -p "$grub_cfg_backup" "$grub_cfg"
		die "grub-mkconfig failed while writing $grub_cfg"
	fi

	actual_path="$(find_grub_target_path "$grub_cfg" "vmlinuz-${level}")"
	if [ "$actual_path" != "$target_path" ]; then
		[ -n "$grub_default_backup" ] && cp -p "$grub_default_backup" /etc/default/grub
		[ -n "$grub_cfg_backup" ] && cp -p "$grub_cfg_backup" "$grub_cfg"
		die "GRUB default entry verification failed (got '$actual_path', expected '$target_path'); previous config restored"
	fi
	info "GRUB default is now entry $target_path (vmlinuz-${level})"
}

manual_bootloader_help() {
	level="$1"
	cat <<EOF
Manual bootloader setup:
  extlinux: set "default=${level}" in /etc/update-extlinux.conf, then run:
    update-extlinux
  GRUB: set GRUB_DEFAULT in /etc/default/grub to the entry for vmlinuz-${level},
    then run:
    grub-mkconfig -o /boot/grub/grub.cfg
EOF
}

level="$(detect_cpu_level)"
info "Detected CPU level: $level"

if [ "$DRY_RUN" -eq 0 ]; then
	[ "$(id -u)" -eq 0 ] || die "this script must be run as root"
	command -v apk >/dev/null 2>&1 || die "apk command not found; run this script on Alpine Linux"
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/xanmod-install.XXXXXX")"

if [ -n "$VERSION_OVERRIDE" ]; then
	version="$VERSION_OVERRIDE"
else
	version="$(resolve_latest_version "$level")"
fi

main_apk="linux-xanmod-${level}-${version}.apk"
dev_apk="linux-xanmod-${level}-dev-${version}.apk"
main_url="$REPO_URL/x86_64/$main_apk"
dev_url="$REPO_URL/x86_64/$dev_apk"

info "Package version: $version"
info "APK URL: $main_url"

if [ "$DRY_RUN" -eq 1 ]; then
	printf 'CPU level: %s\n' "$level"
	printf 'Version: %s\n' "$version"
	printf 'Main APK: %s\n' "$main_url"
	if [ "$WITH_DEV" -eq 1 ]; then
		printf 'Dev APK: %s\n' "$dev_url"
	fi
	if [ "$SKIP_BOOTLOADER" -eq 1 ]; then
		printf 'Bootloader update: skipped\n'
	else
		detected="$(detect_bootloader)"
		if [ "$detected" = "none" ]; then
			printf 'Bootloader: none detected (actual install would fail unless --skip-bootloader)\n'
		else
			printf 'Bootloader update: %s (would set %s as default)\n' "$detected" "$level"
		fi
	fi
	if [ "$WITH_DEV" -eq 1 ]; then
		printf 'Install command: apk add --upgrade --allow-untrusted ./%s ./%s\n' "$main_apk" "$dev_apk"
	else
		printf 'Install command: apk add --upgrade --allow-untrusted ./%s\n' "$main_apk"
	fi
	exit 0
fi

info "Downloading $main_apk"
fetch_url "$main_url" "$TMP_DIR/$main_apk" || die "failed to download $main_url"
[ -s "$TMP_DIR/$main_apk" ] || die "downloaded APK is empty: $main_apk"

if [ "$WITH_DEV" -eq 1 ]; then
	info "Downloading $dev_apk"
	fetch_url "$dev_url" "$TMP_DIR/$dev_apk" || die "failed to download $dev_url"
	[ -s "$TMP_DIR/$dev_apk" ] || die "downloaded APK is empty: $dev_apk"
fi

(
	cd "$TMP_DIR"
	if [ "$WITH_DEV" -eq 1 ]; then
		info "Installing $main_apk and $dev_apk"
		apk add --upgrade --allow-untrusted "./$main_apk" "./$dev_apk"
	else
		info "Installing $main_apk"
		apk add --upgrade --allow-untrusted "./$main_apk"
	fi
)

vmlinuz="/boot/vmlinuz-${level}"
initramfs="/boot/initramfs-${level}"
release_file="/usr/share/kernel/${level}/kernel.release"
[ -f "$vmlinuz" ] || die "installed kernel image not found: $vmlinuz"
[ -f "$initramfs" ] || die "initramfs not found: $initramfs (mkinitfs trigger may have failed)"
release="$(cat "$release_file" 2>/dev/null || printf 'unknown')"
info "Installed kernel: $release"

if [ "$SKIP_BOOTLOADER" -eq 1 ]; then
	warn "Bootloader update skipped (--skip-bootloader)."
	manual_bootloader_help "$level"
	exit 0
fi

bootloader="$(detect_bootloader)"
case "$bootloader" in
	extlinux)
		update_extlinux_boot "$level"
		;;
	grub)
		update_grub_boot "$level"
		;;
	none)
		die "no supported bootloader (extlinux/GRUB) detected; kernel installed but not set as default. Use --skip-bootloader to suppress this error or configure bootloader manually."
		;;
esac

info "Done. Reboot, then verify with: uname -r"
info "Expected release: $release"
