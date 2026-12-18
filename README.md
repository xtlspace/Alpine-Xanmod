# Alpine-Xanmod

将 [XanMod](https://xanmod.org/) 内核移植到 Alpine Linux edge，并通过 GitHub Actions
每日检查上游新版本、在 Alpine 容器中构建三套 x86-64 微架构变体，发布为可被 `apk`
直接使用的本地/在线 APK 仓库。

> 配置以 Alpine 官方 `virt.x86_64.config` 为基础（面向 KVM/QEMU、云主机等虚拟机），
> 并合入 XanMod 的关键性能设置；**不适用于裸机**，可能缺少物理网卡、WiFi、GPU、
> 声卡、传感器等驱动。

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

内核版本示例：`7.3.9-xanmod1-x64v3`。APK 包版本为 `7.3.9-r1`
（XanMod 的 `-xanmod1` 后缀映射到 Alpine 的 `pkgrel`，这样同一内核版本的
`xanmod2` 也能正常升级 `xanmod1`）。安装后对应文件：

- `/boot/vmlinuz-x64v3`、`/boot/initramfs-x64v3`
- `/boot/config-7.3.9-xanmod1-x64v3`、`/boot/System.map-7.3.9-xanmod1-x64v3`
- `/lib/modules/7.3.9-xanmod1-x64v3/`
- `/usr/share/kernel/x64v3/kernel.release`

`-dev` 包头文件目录：`/usr/src/linux-headers-7.3.9-xanmod1-x64v3/`，并带有
`/lib/modules/<release>/build` 符号链接（与 Alpine 官方内核包一致）。

## 配置来源与 Alpine 适配

内核配置以仓库中的 Alpine edge `main/linux-lts/virt.x86_64.config`
（`configs/virt.x86_64.config`）为基础，由 `scripts/generate-configs.sh`
自动生成三份变体配置，并合入 XanMod 的关键性能选项：

- `CONFIG_X86_64_VERSION=1/2/3`
- 抢占与调度：`CONFIG_PREEMPT_DYNAMIC=y`、`CONFIG_PREEMPT_LAZY=y`、
  `CONFIG_HZ=250`、`CONFIG_NO_HZ_IDLE=y`、`CONFIG_SCHED_AUTOGROUP=y`、
  `CONFIG_SCHED_CORE=y`、`CONFIG_SCHED_CLASS_EXT=y`
- 网络默认：`CONFIG_TCP_CONG_BBR=y` + 默认 BBR，`CONFIG_NET_SCH_FQ=y` +
  默认 `fq` qdisc
- Alpine VM 适配：
  - 内核镜像使用 gzip 压缩（`CONFIG_KERNEL_GZIP=y`），兼容 Alpine 常用的
    extlinux/syslinux、GRUB 等引导方式
  - 内核模块启用 gzip 压缩（`CONFIG_MODULE_COMPRESS=y` +
    `CONFIG_MODULE_COMPRESS_GZIP=y`），减小 APK 体积并匹配 Alpine mkinitfs
  - 启用 `CONFIG_UEVENT_HELPER=y` 与 `/sbin/hotplug`
  - 启用 `CONFIG_IKCONFIG=y` / `CONFIG_IKCONFIG_PROC=y`（`/proc/config.gz`）
  - 启用并校验 virtio、EFI stub、initramfs、ext4/xfs/btrfs/overlayfs/squashfs 等
    VM 启动必需项

由于使用 virt 配置，编译目标数量相比 XanMod 官方全功能配置大幅减少（约 900 个模块、
1700 个内置项），构建速度和 APK 体积都会明显下降。`configs/virt.x86_64.config`
可随 Alpine 官方 virt 配置更新而替换，随后重新生成 `kernel/x64v*.config`。

## 首次配置 GitHub

仓库已包含：

- `kernel/APKBUILD`、三份配置
- `scripts/`：版本探测、配置生成、APKBUILD 更新、容器内构建、仓库签名
- `.github/workflows/build.yml`：每日 03:00 UTC 检查 + 手动触发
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
`kernel/APKBUILD` 和三份配置提交回 `main`）。

### 4. 首次构建

在 `Actions` 页面选择 **Build XanMod APK repository**，点击
**Run workflow** 手动触发一次；之后每天 UTC 03:00 自动检查上游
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
2. `prepare`：在 `alpine:edge` 容器中下载对应 tag 的 GitLab 归档，基于
   `configs/virt.x86_64.config` 重新生成三份配置并更新 `kernel/APKBUILD` 的
   `pkgver`、`_xanmod` 和 `sha512sums`
3. `build`：矩阵并行构建 `x64v3` / `x64v2` / `x64v1`，每个变体独立 runner，通过
   `abuild` 测试并打包，产物上传为 workflow artifact
4. `publish`：合并所有 APK，生成并签名 `APKINDEX.tar.gz`；创建/更新 GitHub
   Release（含 APK、索引、公钥、SHA256SUMS 与整包 tar.gz）；将更新后的
   `kernel/APKBUILD` 与配置提交回 `main`；上传 Pages 站点 artifact
5. `pages`：使用官方 Pages Actions 将 `site/` 部署到 GitHub Pages

## 本地验证脚本（可选）

仓库中的脚本可在任意 `alpine:edge` 容器中复用。例如：

```sh
# 生成配置并更新 APKBUILD（需要 alpine:edge）
docker run --rm -v "$PWD:/workspace" -w /workspace alpine:edge sh -c '
  apk add --no-cache bash curl ca-certificates tar bzip2 make build-base \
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
- 该内核基于 Alpine virt 配置，仅面向虚拟机/云主机；如需裸机使用，需要自行补充
  对应硬件驱动并重新生成配置
- 由于内核对模块签名默认开启（`CONFIG_MODULE_SIG=y`，`CONFIG_MODULE_SIG_ALL=y`），
  树外模块若未使用内核构建证书签名，加载时会提示 taint；`CONFIG_MODULE_SIG_FORCE`
  未启用，不影响加载未签名第三方模块
- APK 仓库仅保留当前最新版本在 GitHub Pages，历史版本保存在对应的 GitHub Release 中
