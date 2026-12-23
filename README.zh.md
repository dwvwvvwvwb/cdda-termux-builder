# CDDA Termux 构建器（中文版）

**语言 / Language:** [English](README.md) · 简体中文

在 Android 手机（通过 Termux）上一条命令构建 Cataclysm: Dark Days Ahead (CDDA) 游戏客户端，生成 Android APK。

脚本自动完成：安装依赖、下载 NDK/SDK、获取最新源码、配置环境、构建 APK，并内置重试机制。

## 功能特点

- **一条命令安装** – 在全新 Termux 粘贴一条命令，自动补齐 `git`、克隆仓库、跑完整构建。
- **源码管理** – 自动克隆 CDDA 并切换到最新标签（或任意指定标签）。
- **自动配置** – 设置 `buildToolsVersion`、`override_ndkVersion` 和 SDK 版本。
- **可选 NDK** – `--ndk r28b`（默认，CDDA 对标版本）、`r30`（lzhiyong 当前构建，clang 21，全量构建比 r28b 快约 15%）或 `r29`（上游已删除，需自备压缩包）。
- **失败重试** – 构建失败自动重试最多 3 次。
- **APK 验证** – 拒绝空文件或小于 1MB 的无效 APK。
- **可选通知** – 使用 Termux:API 在构建完成时发送通知。
- **界面本地化** – 支持英文和简体中文，运行时切换。
- **可定制** – 通过环境变量自定义源码目录、构建变体、通知开关、语言等。
- **复用本地仓库** – 如果 `~/cdda-termux-builder` 已经是本仓库的 clone，`install.sh` 直接复用，不再拉取更新。
- **SSH 优先克隆** – `config` 会先探测 GitHub SSH；`ssh-agent` 中已有密钥时通过 `git@github.com:...` 克隆 CDDA，否则回退到 HTTPS。
- **自动读取令牌** – 安装了 `pass` 且存有 `github_token` 条目时，`config` 与 `patch` 会自动读取；只有想把令牌放在别处时才需要 `export GITHUB_TOKEN`。

## 系统要求

- Android 设备（建议 6GB+ 内存，剩余存储空间 15GB+）
- Termux（推荐 [F-Droid 版本](https://f-droid.org/packages/com.termux)）
- 稳定的网络连接（首次运行需下载约 600MB 的 NDK/SDK）

## 快速开始

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cdda-termux-builder/main/install.sh)"
```

就这样。引导脚本会在缺少 git 时自动安装，克隆或更新构建器，然后执行 ./scripts/cdda.sh all --yes latest。

如果希望先检查引导脚本再执行：

```bash
curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cdda-termux-builder/main/install.sh -o install.sh
less install.sh
bash install.sh
```

可以通过引导脚本透传任意子命令或选项：

```bash
# 构建指定标签
bash -c "$(curl -fsSL .../install.sh)" all --yes cdda-experimental-2026-03-24-2310

# 仅安装依赖
bash -c "$(curl -fsSL .../install.sh)" setup --yes
```

构建成功后，APK 位于 ~/Cataclysm-DDA/android/app/build/outputs/apk/。

## 使用说明

```
./cdda.sh [命令] [选项]

命令:
  setup [--yes]              安装系统依赖和 SDK/NDK（首次运行）
  config [--yes] [tag]       配置项目（tag 可以是具体标签名或 "latest" 获取最新）
  build [--clean] [--yes]    构建 APK（--clean 可清理后构建）
  patch [--yes] [tag]        用官方 libmain.so + libc++_shared.so 修补已构建的 APK
  all [--yes] [tag] [--patch] 依次执行 setup, config, build（--patch 额外执行 patch）
  clean                      仅清理构建产物
  lang [zh_CN|en]            设置或显示界面语言
  help                       显示帮助

选项:
  --ndk r28b|r29|r30         NDK 选择：r28b（默认，CDDA 对标版本）、
                             r30（lzhiyong 当前构建，clang 21，只能在 Android 上跑）
                             或 r29（上游已删除，需自备压缩包）

环境变量:
  WORK_DIR        源码目录（默认 ~/Cataclysm-DDA）
  BUILD_VARIANT   构建变体 release/debug（默认 release）
  NOTIFY          是否发送通知 true/false（默认 true）
  EXT_HOOK        构建结束后调用 ext/ext-hook.sh（MacroDroid 信号上报）true/false（默认 false）
  CDDA_NDK        NDK 选择，等同 --ndk（默认 r28b）
  CDDA_NDK_TARBALL  本地 NDK 压缩包，不下载
  CDDA_NDK_URL    NDK 压缩包的镜像地址
  CDDA_NDK_SHA256 该压缩包的校验和（留空则不校验）
  CDDA_LANG       界面语言 en/zh_CN（默认自动检测）
  GITHUB_TOKEN    可选的 GitHub Personal Access Token（见下方"GitHub 令牌"）
```

## 界面语言

界面文本通过 main 分支下的单一 locales/zh_CN.po 文件维护。首次运行时，语言按以下顺序解析：

1. CDDA_LANG 环境变量
2. ~/.config/cdda-termux-builder/lang（由 ./cdda.sh lang ... 写入）
3. getprop persist.sys.locale（Android / Termux）
4. LANG 前缀（标准 Linux）
5. en

可用语言由 locales/*.po 自动发现。新增语言只需把 .po 文件放进该目录，无需改代码。

### 维护翻译

`setup` 已经会装 Python（上游着色器编译步骤需要 `python3`），翻译者不必额外安装任何东西。然后：

```bash
# 从源码提取 msgid，合并现有翻译，写回 .po（保留已翻译内容与 #. 注释）
./scripts/i18n.sh extract zh_CN

# 检查：缺失 / 未翻译 / 多余 / 重复 / 格式错误 / printf 格式符不一致
./scripts/i18n.sh check

# 翻译完成度
./scripts/i18n.sh stats

# 新建语言（生成所有 msgid，msgstr 留空）
./scripts/i18n.sh init ja

# 列出源码中所有 msgid
./scripts/i18n.sh list

# 找出绕过 log_* / get_txt 的硬编码英文 echo
./scripts/i18n.sh lint
```

典型流程：改 .sh 里的文案 → extract → 翻新增的 msgstr → check 变绿。

### 日志与翻译约定

日志函数内部自动完成 get_txt + printf，新代码无需手写 get_txt：

```bash
log_info "Build succeeded!"
log_warn "Retry %s/%s" "$r" "$m"
log_error "Unknown LIBS_ARCH: %s" "$LIBS_ARCH"
send_notification "CDDA Build Complete" "APK generated" "$apk"
```

· 变量一律用 %s 占位，不要把 $VAR 拼进 msgid——shell 会先展开，get_txt 查不到原文。
· get_txt 本身也支持同样写法：get_txt "x %s" "$a"。
· 译文必须保持原文的 %s 顺序：bash 的 printf 不支持 %1$s 这种位置参数，要换语序就改写译文。
· ./scripts/i18n.sh lint 会列出绕过 `log_*` / `get_txt` 的硬编码英文 `echo`。按单个命令 + 单个字符串判断：输出到文件（`>file` / `>>file`）、pipe 到 `sha256sum`、剥离 `$VAR` / `$(...)` / `${...}` 后为空的一律跳过；`printf` 不扫描；工具自身文件不扫描。
· 全仓库已统一用上面的写法。`log_*` 和 `send_notification` 直接收 msgid，不要再套 `$(get_txt ...)` 或 `$(printf ...)`。

持久切换语言：

```bash
./cdda.sh lang zh_CN
./cdda.sh lang en
```

或临时切换：

```bash
CDDA_LANG=zh_CN ./cdda.sh all --yes latest
```

## 示例

```bash
# 交互式构建最新版本
./cdda.sh all latest

# 自动确认并构建指定标签
./cdda.sh all --yes cdda-experimental-2026-03-24-2310

# 仅配置项目（切换到最新标签）
./cdda.sh config latest

# 构建 debug 版本，不发送通知
BUILD_VARIANT=debug NOTIFY=false ./cdda.sh build

# 改用 lzhiyong 的 r30（clang 21，只能在 Android 上跑）
./cdda.sh all --yes latest --ndk r30

# r29 已被上游删除，指定自己的那份
CDDA_NDK_TARBALL=~/android-ndk-r29-aarch64.tar.xz ./cdda.sh all --yes latest --ndk r29

# 或者用环境变量
CDDA_NDK=r28b ./cdda.sh all --yes latest
```

## 打补丁（官方 libmain.so）

自编译的 `libmain.so` 曾在部分 NDK 版本下存在本地化不加载的问题，现在构建里已经修好了，所以打补丁这一步是**可选、默认关闭**的——留着是为了以后出现类似疑难时能当应急手段。如果换成 `--ndk r29` 后出现本地化不加载，先切回默认的 r28b 重试；确认是 NDK 版本引起的话，再用下面的 `--patch` 兜底。`patch` 子命令会从构建器仓库的 release 里下载已提取的官方 `libmain.so` + `libc++_shared.so`，替换进你构建的 APK 并重新签名，输出一个可直接安装的 `.apk`。

产物由 `Extract official Android libs` 工作流生成，**只能手动触发**（`workflow_dispatch`，已去掉定时任务）：指定官方 tag 后提取两个 `.so`、7z 打包、以同一 tag 发到本仓库的 release。需要新的一份时去 Actions 页面手动跑。

```bash
# 常规流程：setup -> config -> build
./cdda.sh all --yes latest

# 同上，附带可选的打补丁步骤
./cdda.sh all --yes latest --patch

# 只打补丁（已构建过）
./cdda.sh patch --yes

# 指定 tag
./cdda.sh patch --yes --tag cdda-experimental-2026-10-28-2013
```

输出：`~/.cdda_patch_cache/cdda-termux-patched-<tag>.apk`

直接安装：

```bash
termux-open ~/.cdda_patch_cache/cdda-termux-patched-<tag>.apk
```

### 相关环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `LIBS_REPO` | `dwvwvvwvwb/cdda-termux-builder` | 存放已提取 `.so` 的仓库 |
| `LIBS_ARCH` | `arm64` | `arm64`（64 位）或 `arm32`（32 位） |
| `PATCH_CACHE_DIR` | `~/.cdda_patch_cache` | 下载和中间文件的缓存目录 |
| `GITHUB_TOKEN_PASS_ENTRY` | `github_token Git/github.com` | 依次尝试的 pass 条目名，空格分隔，取第一个命中的 |

### 前置条件

- 已运行过 `./cdda.sh build`，`~/Cataclysm-DDA/android/app/build/outputs/apk/` 下存在 APK；
- 如需签名，`~/Cataclysm-DDA/android/keystore.properties` 存在且 `apksigner` 可用（否则输出未签名 APK）。

## GitHub 令牌（推荐）

当 TAG=latest 时，脚本会请求 GitHub Releases API 解析最新标签。该端点可匿名访问，但限流差异很大：

方式 限流 说明
设置 GITHUB_TOKEN 5000 次/小时 按令牌计
匿名 60 次/小时 按 IP 计；VPS、CI runner、代理池等共享 IP 极易被连坐限流

如果在获取最新标签时遇到莫名的 403，几乎都是匿名限流。设置令牌即可避免：

```bash
export GITHUB_TOKEN=ghp_xxxxxxxxxxxxxxxxxxxx
./cdda.sh all --yes latest
```

如果安装了 `pass` 且存有 `github_token` 条目，`config` 和 `patch` 会自动读取，无需手动 `export`。默认依次尝试 `github_token` 和 `Git/github.com`——后者正是 `setup-keychain-pass.sh` 给它安装的 `git-credential-pass` 助手写入的条目。可用 GITHUB_TOKEN_PASS_ENTRY 指定空格分隔的候选列表来调整顺序。

两种条目格式都支持：传统格式（首行是密钥，下面跟元数据）和 `key=value` 键值对格式（取 `password=` 那一行）。形如 `key=value` 的行不会被当成密钥本身。

```bash
pass insert -m Git/github.com     # username=dwvwvvwvwb / password=github_pat_...
./cdda.sh config --yes latest     # 会自动读到
```

· classic token：勾选 repo 即可（公开仓库不勾通常也能读，但勾了更稳）。
· fine-grained token：选择 CleverRaven/Cataclysm-DDA，权限给 Contents: Read。
· 不设令牌脚本也能跑，只是会警告限流较低并继续匿名请求。

## 签名 APK（可选）

如需生成已签名的 APK，请在构建前将 keystore.properties 文件放入 Cataclysm-DDA/android/ 目录。

文件内容示例：

```
storeFile=/path/to/keystore.jks
storePassword=your_store_password
keyAlias=your_key_alias
keyPassword=your_key_password
```

构建时 Gradle 会自动读取并签名。

## 使用 ccache 加速后续构建

ccache 已自动安装，并在构建时默认启用。它可以缓存编译产物，显著减少重复构建的时间。

1. 如需调整缓存行为（如压缩或限制大小），可以在运行脚本前设置环境变量：
   ```bash
   export CCACHE_COMPRESS=1          # 启用压缩，节省空间
   export CCACHE_MAXSIZE=5G          # 限制缓存大小为 5GB
   ```
2. 缓存默认保存在 ~/.ccache 目录。使用 ccache -s 查看统计，ccache -C 清理缓存。
3. 正常执行构建命令（如 ./cdda.sh all --yes latest）。

## 工作原理

1. 引导 – install.sh 在缺少 git 时安装；如果 ~/cdda-termux-builder 已存在本仓库的 checkout 就直接复用（不拉取更新），否则浅克隆构建器仓库；随后 exec 进入 ./scripts/cdda.sh。
2. 安装阶段 – 通过 pkg 安装 git、make、clang、curl、jq、xz-utils、gettext、openjdk-17、coreutils、which、cmake、ninja、ccache、7zip、zip、python、glslang（着色器编译步骤需要 python3 和 glslangValidator；Debian 上该验证器包名为 glslang-tools）。下载并校验 SDK（lzhiyong/termux-ndk）。NDK 有三种来源：

   - **r28b（默认）**：下载并校验 `dwvwvvwvwb/android-ndk-aarch64`（aarch64 宿主的 r28b），解包进 `$ANDROID_HOME/ndk/28.1.13356709`。这是 CDDA 对标的版本，提交 issue/PR 时用它能保证可复现。
   - **r30**：下载并校验 `lzhiyong/termux-ndk` 的 `android-ndk-r30-aarch64.tar.xz`（clang 21），解包进 `$ANDROID_HOME/ndk/30.0.16248370`。它的宿主机工具是**动态链接 bionic**，解释器写死 `/system/bin/linker64`，所以只能在 Android/Termux 上跑，proot 或普通 aarch64 Linux 里起不来。同一台设备实测：全量 `assembleRelease` 用 r30 耗时 50 分钟，旧 r29 是 49 分钟，自建的 r28b（clang 19）是 59 分钟——慢的原因是 clang 版本，不是“自建”这件事。
   - **r29**：上游在 2026-12-09 发布 r30 时删掉了这个附件，并复用 `android-ndk` 标签，原地址已经 404。已装好的不受影响；要重装必须自备 `android-ndk-r29-aarch64.tar.xz`，用 `CDDA_NDK_TARBALL=/path/to.tar.xz` 或 `CDDA_NDK_URL=<镜像>` 指定。

   无论哪种，Gradle 都通过 `override_ndkVersion` 定位它，不再依赖已废弃的 `ndk.dir`。同时自动创建 cmake/ninja 符号链接到 SDK 目录。
3. 配置阶段 – git ls-remote git@github.com:CleverRaven/Cataclysm-DDA.git 成功时（ssh-agent 中已有密钥）通过 SSH 浅克隆 CDDA 源码，否则回退到 HTTPS；切换到指定标签。GITHUB_TOKEN 未设置且装有 pass 时自动读取令牌。创建 local.properties，写入 SDK/NDK 路径和版本覆盖。
4. 构建阶段 – 临时向 app/build.gradle 添加 buildToolsVersion，强制使用实际存在的 NDK 宿主机目录（r28b 和 r30 是 linux-x86_64，旧 r29 包是 linux-aarch64），运行 ./gradlew assembleRelease（或 debug）。成功后定位 APK（>1MB）并发送通知。

## 常见问题

**NDK 中 clang++ 权限被拒绝**

脚本会自动修复符号链接。如果问题持续，删除 $ANDROID_HOME/ndk/28.1.13356709 并重新运行 ./cdda.sh setup。

**--ndk r29 提示 "no download URL"**

上游把 r29 附件删了。三条路：用 `CDDA_NDK_TARBALL=/path/to.tar.xz` 把原始 `android-ndk-r29-aarch64.tar.xz` 交给脚本；用 `CDDA_NDK_URL` 指向自己的镜像（同时保留 `CDDA_NDK_SHA256`，原始校验和是 `02e10e4ddfe8deaeb0bd0cf29d04c981ed5bc8a5d6b560ebb9e7661f472d684b`）；或者改用 `--ndk r30`（同为 clang 21，只能在 Android 上跑）或默认的 r28b。

**r30 下出现 `CXX5304`、"Found corrupted package.xml"**

无害。r30 的 `package.xml` 用了 `repo/common/03` 这版 schema，CDDA 锁的 AGP 8.7.3 不认识；AGP 会回退去读 `source.properties`，照样识别出 30.0.16248370，构建正常继续。想让它闭嘴就改名——Termux 里没有别的程序读这个文件：

```bash
mv $ANDROID_HOME/ndk/30.0.16248370/package.xml $ANDROID_HOME/ndk/30.0.16248370/package.xml.bak
```

不要手改 namespace：元素结构不同，会从"警告"变成真正的失败。

**源码更新后 `ld.lld: error: undefined symbol:`**

新增的 `.cpp` 没被旧的 CMake 配置写进 `build.ninja`，链接时自然找不到实现。构建脚本会在失败后自动读取日志识别这类错误并分级修复：阶段 1 只删除 `android/app/.cxx` 下的 `CMakeCache.txt`、`*.ninja` 和 AGP 生成清单（保留 `.o` 目标文件，通常只需重编新增文件），阶段 2 才整个删除 `.cxx` 彻底重建。修复后的日志会带上 `_autorepairN` 后缀，文件内和终端输出都有 `auto-repair` 标记，成功与失败都会明确写出；设 `AUTO_REPAIR=false` 可关闭该功能。Ctrl+C 中断按失败处理：不再重试，仍会发送失败通知，日志写入 `[interrupted]` 标记，脚本以 130 退出（普通构建失败为 1）。

**源码更新后 `ninja: error: ... missing and no known rule to make it`**

反过来也一样：上游删除或回滚了某个 `.cpp`（比如 2026 年 12 月先合入又回滚的 `src/water_splash.cpp`），本地源码树里已经没有这个文件，但缓存里的 `build.ninja` 还把它当输入，ninja 直接报错退出，根本轮不到 CMake 重新配置。脚本现在也会识别这类错误：只要 ninja 指向的文件在磁盘上不存在、且 git 已不再跟踪它，就按同样的阶段 1 / 阶段 2 清理缓存后重试。如果文件仍被 git 跟踪却从磁盘上消失了，则视为源码树损坏，不会自动修复。想手动处理就删掉旧缓存再构建：

```bash
rm -rf ~/Cataclysm-DDA/android/app/.cxx
```

**使用自己的 NDK 压缩包**

```bash
CDDA_NDK_TARBALL=~/android-ndk-r29-aarch64.tar.xz ./cdda.sh setup --ndk r29
# 自己重打包的，校验和对不上，显式清空：
CDDA_NDK_TARBALL=~/my-ndk.tar.xz CDDA_NDK_SHA256= ./cdda.sh setup --ndk r29
```

**Gradle 试图下载 build-tools 30.0.3**

脚本会在 build.gradle 中添加 buildToolsVersion "35.0.0"（或你本地最高版本），阻止下载。请确保 SDK 中至少有一个 build-tools 版本（如 35.0.0）。

**Java 版本错误**

脚本会自动设置 JAVA_HOME 指向 OpenJDK 17。如果安装了多个 Java，确保 java -version 显示为 OpenJDK 17。

**磁盘空间不足**

清理旧构建产物和日志：rm -rf ~/Cataclysm-DDA ~/android-sdk ~/.cdda_build_logs/*。脚本启动时会检查空间并警告。

**获取最新标签时 HTTP 403**

几乎都是匿名限流（60 次/小时，按 IP 计）。按上方"GitHub 令牌"设置 GITHUB_TOKEN 即可。API 响应体（Bad credentials、API rate limit exceeded 等）会打印在日志里，便于区分认证失败与限流。

**明明有 SSH 密钥却走了 HTTPS**

config 探测 SSH 时使用 BatchMode=yes，避免卡在密码提示上。请先把密钥加载到 agent：ssh-add ~/.ssh/id_ed25519（或使用 ssha），再重新运行 ./cdda.sh config。

## 致谢

· dwvwvvwvwb 提供了本项目使用的 aarch64 宿主 r28b NDK 构建（ThinLTO + PGO，与脚本一同维护）。
· lzhiyong 提供了 Termux 兼容的 Android SDK 包，以及最早让这个项目得以成立的 aarch64 r29 NDK（该附件后来已从其 release 中移除，r30 仍在）。
· Cataclysm-DDA 开发团队。

## 许可证

本项目采用 GNU General Public License v3.0 – 详见 LICENSE 文件。