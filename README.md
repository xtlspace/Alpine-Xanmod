# Alpine-Xanmod

将 [XanMod](https://xanmod.org/) 内核移植到 Alpine Linux edge，并通过 GitHub Actions
每周检查上游新版本、在 Alpine 容器中构建三套 x86-64 微架构变体，发布为可被 `apk`
直接使用的本地/在线 APK 仓库。

> 当前为 **无头 KVM/QEMU + virtio 专用裁剪版**：以 Alpine 官方 `virt.x86_64.config`
> 为基础，移除了与 virt 无关的 XanMod 补丁，并关闭图形/音频/USB/输入设备/
> 物理网卡与无线驱动、全部 DEBUG_INFO/DWARF/BTF，以及大部分防火墙与文件系统扩展。
> 仅保留 virtio 与最小 QEMU 兼容驱动（`e1000`/`e1000e`、`ata_piix`、`BLK_DEV_SR`、
> `ISO9660_FS`）。**不适用于裸机**。

## 构建产物

每次成功构建会生成 6 个 APK：

| 包 | 适用 CPU |
| --- | --- |
| `linux-xanmod-x64v3` | x86-64-v3（Haswell/Excavator 及以后，AVX2、BMI2、FMA 等） |
| `linux-xanmod-x64v2` | x86-64-v2（SSE4.2、POPCNT、CMPXCHG16B 等） |
| `linux-xanmod-x64v1` | 通用 x86-64 基线 |
| `linux-xanmod-x64v3-dev` | x64v3 内核头文件与模块构建环境 |
| `linux-xanmod-x64v2-dev` | x64v2 内核头文件与模块构建环境 |
| `linux-xanmod-x64v1-dev` | x64v1 内核头文件与模块构建环境 |

内核版本示例：`7.3.9-xanmod1-x64v3`。APK 包版本为 `7.3.9-r11`
（`pkgrel = _xanmod * 10 + _pkgrev`：XanMod 的 `-xanmodN` 后缀保证同一内核版本的
`xanmod2` 可升级 `xanmod1`，`_pkgrev` 用于当前裁剪配置从旧的 `r1` 升级到 `r11`）。
安装后对应文件：

- `/boot/vmlinuz-x64v3`、`/boot/initramfs-x64v3`
- `/boot/config-7.3.9-xanmod1-x64v3`、`/boot/System.map-7.3.9-xanmod1-x64v3`
- `/lib/modules/7.3.9-xanmod1-x64v3/`
- `/usr/share/kernel/x64v3/kernel.release`

`-dev` 包头文件目录：`/usr/src/linux-headers-7.3.9-xanmod1-x64v3/`，并带有
`/lib/modules/<release>/build` 符号链接（与 Alpine 官方内核包一致）。

## 配置来源与裁剪内容

内核配置以仓库中的 Alpine edge `main/linux-lts/virt.x86_64.config`
（`configs/virt.x86_64.config`）为基础，由 `scripts/generate-configs.sh`
自动生成三份变体配置（约 **533 个模块 / 1451 个内置项**，裁剪前约 890 / 1720），
并合入 XanMod 中仍适合 virt 的选项：

- `CONFIG_X86_64_VERSION=1/2/3`
- 抢占与调度：`CONFIG_PREEMPT_DYNAMIC=y`、`CONFIG_PREEMPT_LAZY=y`、
  `CONFIG_HZ=250`、`CONFIG_NO_HZ_IDLE=y`、`CONFIG_SCHED_AUTOGROUP=y`、
  `CONFIG_SCHED_CORE=y`、`CONFIG_SCHED_CLASS_EXT=y`
- 网络默认：`CONFIG_TCP_CONG_BBR=y` + 默认 BBRv3，`CONFIG_NET_SCH_FQ=y` +
  默认 `fq` qdisc
- Alpine VM 适配：gzip 内核镜像/模块压缩、`UEVENT_HELPER`、`IKCONFIG_PROC`（`/proc/config.gz`）、
  gzip initramfs 支持、virtio/EFI stub/initramfs 等启动必需项

### 回退的 XanMod 提交

`scripts/xanmod-drop.txt` 列出与无头 virt 无关的提交；`scripts/trim-xanmod.py`
在 `prepare` 阶段从 XanMod GitLab 拉取对应反向补丁，生成 `kernel/xanmod-trim.patch`
（APKBUILD `prepare()` 自动正向应用）。当前回退 27 个提交：

- Steam Deck 硬件支持（6 个提交）
- Android Binder 模块化及配套导出（4 个提交）
- `xt_FLOWOFFLOAD`、nf_tables fullcone
- Debian 打包 `-dbg`、GPLv2 LICENSE 文件、`.gitlab-ci.yml`
- 500Hz HZ 配置项、cpufreq ondemand/conservative 调优
- stateless firmware 路径、ATA/GPU 初始化顺序、PCI ACS override、
  `CLONE_NEWUSER` sysctl、evdev `call_rcu`、dm-crypt workqueue 优化
- 两个 `scripts/setlocalversion` 改动、blk-wbt 调优、外部模块 `.config` 补丁

保留的 XanMod 改动：x86-64 ISA/uarch 与 AVX2 FP 防护、调度/内存/VFS 优化、
rq_affinity/mq-deadline、BBRv3、TCP collapse sysctl、编译优化标志、
默认关闭 `SYMBOLIC_ERRNAME`/`DEBUG_BUGVERBOSE`。

### 关闭的功能/驱动

- **DEBUG_INFO / DWARF5 / BTF / BTF_MODULES 全部关闭**（`CONFIG_DEBUG_INFO_NONE=y`），
  因此构建更快、包更小，`-dev` 包不再提供 `vmlinux.h`，也没有 `bpftool`/`pahole` 构建依赖；
  无 bpftrace/eBPF CO-RE 类型信息
- 图形/显示：`DRM`、`FB`（保留 `VT` + `VGA_CONSOLE` 文本控制台兜底）
- 音频：`SOUND` / `SND`
- USB、输入设备驱动（`INPUT_EVDEV`/鼠标/键盘等）与 `HID`
- 物理网卡/无线网卡：仅保留 `virtio-net` 和 QEMU 兼容 `e1000`/`e1000e`
- 非 KVM 客户机：关闭 Xen、Hyper-V、VMware、VirtualBox、KVM 宿主模块；
  保留 `KVM_GUEST`/`PARAVIRT`/virtio
- 物理硬件支持：传感器、风扇、热管理驱动、cpufreq、看门狗、MFD、LED、电源、
  I2C/SPI/MMC/MTD/IIO、物理加密加速卡（CCP/QAT/Padlock）等
- 文件系统：移除 NFS/NFSD/CIFS/SMB、F2FS、JFS、GFS2、OCFS2、NILFS2、EROFS、
  NTFS/NTFS3、exFAT、UDF、MSDOS 等；保留 ext4/xfs/btrfs/vfat/ISO9660（QEMU CDROM
  兜底）/overlayfs/squashfs/FUSE/9p/virtiofs
- netfilter：仅保留 nftables 常用核心（`NF_TABLES`、conntrack、NAT、ct/log/limit/
  masq/redir/reject 等）；关闭 legacy iptables/ip6tables/ebtables、xtables、
  flowtable、协议 helper 与冷门 NFT 扩展

`configs/virt.x86_64.config` 可随 Alpine 官方 virt 配置更新而替换；XanMod 新版本
如导致反向补丁上下文冲突，`prepare` job 会失败并提示更新 `scripts/xanmod-drop.txt`
或补丁生成逻辑。

## 首次配置 GitHub

仓库已包含：

- `kernel/APKBUILD`、`kernel/xanmod-trim.patch`、`kernel/objtool-sigstack.patch`、
  三份配置、`configs/virt.x86_64.config`
- `scripts/`：版本探测、XanMod 反向补丁生成、配置生成、APKBUILD 更新、容器内构建、仓库签名
- `.github/workflows/build.yml`：每周一 03:00 UTC 检查 + 手动触发
- `keys/alpine-xanmod.rsa.pub`：APK 仓库签名公钥（公钥，可公开）

需要你手动设置三处：

### 1. 添加签名私钥 Secret

本地已生成 abuild 签名密钥对（不要提交私钥）：

- 私钥：`.secrets/alpine-xanmod.rsa`（已被 `.gitignore` 忽略）
- 公钥：`keys/alpine-xanmod.rsa.pub`（已提交）

在 GitHub 仓库页面：

`Settings -> Secrets and variables -> Actions -> New repository secret`

- Name: `ABUILD_PRIVATE_KEY`
- Secret: 运行以下命令输出的内容

```sh
base64 -w0 .secrets/alpine-xanmod.rsa
```

或者使用 GitHub CLI：

```sh
gh secret set ABUILD_PRIVATE_KEY --body "$(base64 -w0 .secrets/alpine-xanmod.rsa)"
```

> 私钥只存在于 Actions Secret 和本地 `.secrets/` 中。若私钥泄露，请重新生成密钥、
> 更新 `keys/` 中的公钥和 Secret，并重新构建已发布包。

### 2. 启用 GitHub Pages

`Settings -> Pages -> Build and deployment -> Source` 选择 **GitHub Actions**。

发布后的 GitHub Pages 站点根地址（写入 `/etc/apk/repositories`，`apk` 会自动追加
`x86_64/`）：

```text
https://<github用户名>.github.io/Alpine-Xanmod
```

实际 APK 索引地址：

```text
https://<github用户名>.github.io/Alpine-Xanmod/x86_64/APKINDEX.tar.gz
```

公钥地址：

```text
https://<github用户名>.github.io/Alpine-Xanmod/keys/alpine-xanmod.rsa.pub
```

> 公开仓库免费支持 Pages；私有仓库使用 Pages 需要 GitHub 付费方案。

### 3. 开启工作流写权限

`Settings -> Actions -> General -> Workflow permissions` 选择
**Read and write permissions**（工作流需要创建 Release 并把更新后的
`kernel/APKBUILD`、`kernel/xanmod-trim.patch` 和三份配置提交回 `main`）。

### 4. 首次构建

在 `Actions` 页面选择 **Build XanMod APK repository**，点击
**Run workflow** 手动触发一次；之后**每周一 UTC 03:00** 自动检查上游
`xanmod/linux` 的最新主线稳定 tag（排除 RT 分支），只有出现新版本且对应
GitHub Release 不存在时才会编译。

工作流也可以手动指定版本：

```sh
gh workflow run build.yml -f version=7.3.9-xanmod1
```

如果同一个 tag 需要强制重建并覆盖 Release 资产：

```sh
gh workflow run build.yml -f version=7.3.9-xanmod1 -f force=true
```

## 在 Alpine 上安装

### 方式一：一键安装脚本（推荐）

脚本位于仓库根目录 `install-xanmod.sh`，会自动：

- 根据 `/proc/cpuinfo` 判定 `x64v3` / `x64v2` / `x64v1`
- 从 GitHub Pages 的 APKINDEX 解析当前最新版本
- 下载对应 `linux-xanmod-<level>-<version>.apk`（可加 `--with-dev` 同时装 `-dev`）
- 以如下方式安装：

```sh
apk add --upgrade --allow-untrusted ./linux-xanmod-<level>-<version>.apk
```

- 自动更新 **extlinux**（通过 `update-extlinux` + `default=<level>`）或
  **GRUB**（通过 `grub-mkconfig` + `GRUB_DEFAULT`），将新内核设为默认启动项
- 修改 `/etc/update-extlinux.conf`、`/boot/extlinux.conf`、`/etc/default/grub`、
  `/boot/grub/grub.cfg` 前自动备份为 `*.xanmod-bak.<timestamp>`

在 Alpine 中以 root 执行：

```sh
wget -O /tmp/install-xanmod.sh \
  https://raw.githubusercontent.com/xtlspace/Alpine-Xanmod/main/install-xanmod.sh
sh /tmp/install-xanmod.sh
# 重启后验证
reboot
```

可用参数：

```text
--level v1|v2|v3      手动指定指令集等级（覆盖自动检测）
--with-dev            同时下载安装对应 -dev 头文件包
--version <pkgver>    指定版本（默认从 Pages APKINDEX 获取最新版本）
--dry-run             只打印检测结果、下载 URL、将执行的命令和引导器计划
--skip-bootloader     只安装内核，不修改 bootloader（会打印手动配置提示）
--bootloader MODE     auto（默认）/ extlinux / grub / none
```

示例：

```sh
# 预演，不修改系统
sh /tmp/install-xanmod.sh --dry-run

# 同时安装 -dev 包
sh /tmp/install-xanmod.sh --with-dev

# 手动指定 v2 并跳过引导器自动更新
sh /tmp/install-xanmod.sh --level v2 --skip-bootloader
```

注意：

- `--allow-untrusted` 会跳过 APK 包签名验证，请仅使用可信的 GitHub Pages/Release 文件；
  脚本始终从 `https://xtlspace.github.io/Alpine-Xanmod` 下载最新 APK
- `apk` 仍会从本机已配置的 Alpine 仓库解析 `initramfs-generator`、
  `linux-firmware-any` 等依赖，因此需要可用的 `/etc/apk/repositories`
- 安装后脚本检查 `/boot/vmlinuz-<level>`、`/boot/initramfs-<level>` 和
  `/usr/share/kernel/<level>/kernel.release`，并确保引导器默认项指向新内核；
  重启后 `uname -r` 应显示例如 `7.3.9-xanmod1-x64v3`
- 若同时检测到 extlinux 和 GRUB，UEFI 系统优先 GRUB，其余优先 extlinux；
  无法识别引导器时脚本会报错，可先用 `--skip-bootloader` 安装后手动处理
- 如需回滚引导配置，可使用对应目录下的 `*.xanmod-bak.<timestamp>` 备份文件

### 方式二：配置 APK 仓库后安装

根据 CPU 支持级别选择 `x64v3`、`x64v2` 或 `x64v1`。

```sh
# 1. 安装仓库公钥
wget -O /etc/apk/keys/alpine-xanmod.rsa.pub \
  https://<owner>.github.io/Alpine-Xanmod/keys/alpine-xanmod.rsa.pub

# 2. 添加 APK 仓库（apk 会自动在地址后追加 x86_64/）
echo "https://<owner>.github.io/Alpine-Xanmod" >> /etc/apk/repositories

# 3. 更新索引并安装（以 x64v3 为例）
apk update
apk add linux-xanmod-x64v3
```

安装后确认 initramfs 与启动文件：

```sh
ls -l /boot/vmlinuz-x64v3 /boot/initramfs-x64v3
cat /usr/share/kernel/x64v3/kernel.release
```

然后在 bootloader 配置中新增一项，使用：

- 内核：`/boot/vmlinuz-x64v3`
- initramfs：`/boot/initramfs-x64v3`

重启后验证：

```sh
uname -r                 # 7.3.9-xanmod1-x64v3
zcat /proc/config.gz | grep X86_64_VERSION
```

如需编译第三方内核模块，额外安装对应架构的 `-dev` 包：

```sh
apk add linux-xanmod-x64v3-dev
```

### 如何判断 CPU 支持级别

- **x64v3**：`/proc/cpuinfo` 中包含 `avx2`、`bmi1`、`bmi2`、`fma`、`movbe`、`f16c`
- **x64v2**：包含 `sse4_2`、`popcnt`、`cx16`（但不满足 v3 时选 v2）
- **x64v1**：所有 x86-64 CPU，或不确定时使用

## 工作流结构

1. `resolve`：调用 GitLab API 获取 `xanmod/linux` tags，选出最高版本的主线稳定
   tag（匹配 `^[0-9]+\.[0-9]+\.[0-9]+-xanmod[0-9]+$`，自动排除 `-rt`），与已有
   GitHub Release 比较决定是否构建
2. `prepare`：在 `alpine:edge` 容器中下载对应 tag 的 GitLab 归档，调用
   `scripts/trim-xanmod.py` 生成/应用反向补丁 `kernel/xanmod-trim.patch`，基于
   `configs/virt.x86_64.config` 重新生成三份配置并更新 `kernel/APKBUILD` 的
   `pkgver`、`_xanmod` 和 `sha512sums`
3. `build`：矩阵并行构建 `x64v3` / `x64v2` / `x64v1`，每个变体独立 runner，通过
   `abuild` 测试并打包，产物上传为 workflow artifact
4. `publish`：合并所有 APK，生成并签名 `APKINDEX.tar.gz`；创建/更新 GitHub
   Release（含 APK、索引、公钥、SHA256SUMS 与整包 tar.gz）；将更新后的
   `kernel/APKBUILD`、`kernel/xanmod-trim.patch` 与配置提交回 `main`；
   上传 Pages 站点 artifact
5. `pages`：使用官方 Pages Actions 将 `site/` 部署到 GitHub Pages

## 本地验证脚本（可选）

仓库中的脚本可在任意 `alpine:edge` 容器中复用。例如：

```sh
# 生成配置并更新 APKBUILD（需要 alpine:edge）
docker run --rm -v "$PWD:/workspace" -w /workspace alpine:edge sh -c '
  apk add --no-cache bash curl ca-certificates git patch tar bzip2 make build-base \
    flex bison bc perl python3 clang lld llvm gmp-dev mpc1-dev mpfr-dev \
    diffutils findutils grep sed mawk >/dev/null
  sh scripts/prepare-version.sh 7.3.9-xanmod1
'

# 构建单个变体
FLAVOR=x64v3 ABUILD_PRIVATE_KEY="$(base64 -w0 .secrets/alpine-xanmod.rsa)" \
  docker run --rm -e FLAVOR -e ABUILD_PRIVATE_KEY \
  -v "$PWD:/workspace" -w /workspace alpine:edge sh scripts/build-variant.sh
```

## 说明

- 内核源码来自 XanMod 官方 GitLab：`https://gitlab.com/xanmod/linux`
- 内核许可证：GPL-2.0-only
- 该内核为无头 KVM/QEMU + virtio 裁剪版（保留 `e1000`/`e1000e`、`ata_piix`、
  `BLK_DEV_SR`、`ISO9660_FS` 兜底），不适用于裸机；其他虚拟化平台或物理硬件的
  支持需要自行补充配置
- 关闭了全部 `DEBUG_INFO`/DWARF/BTF，不提供 `vmlinux.h`、bpftrace/eBPF CO-RE 类型信息；
  `-dev` 包仍可编译普通外部内核模块
- `kernel/objtool-sigstack.patch` 是 Alpine/musl 构建兼容补丁：musl 的 `SIGSTKSZ`
  是固定小值，在支持 AMX/AVX-512 扩展状态的宿主 CPU 上新内核要求更大的最小信号栈，
  会把 objtool 的 `sigaltstack()` 置为 `ENOMEM`；补丁将 objtool 备用信号栈至少设为
  64 KiB
- 由于内核对模块签名默认开启（`CONFIG_MODULE_SIG=y`，`CONFIG_MODULE_SIG_ALL=y`），
  树外模块若未使用内核构建证书签名，加载时会提示 taint；`CONFIG_MODULE_SIG_FORCE`
  未启用，不影响加载未签名第三方模块
- APK 仓库仅保留当前最新版本在 GitHub Pages，历史版本保存在对应的 GitHub Release 中
