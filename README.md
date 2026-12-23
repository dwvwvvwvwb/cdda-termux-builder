# CDDA Termux Builder (English)

**Language / 语言:** [简体中文](README.zh.md) · English

Build the Cataclysm: Dark Days Ahead (CDDA) Android client on an Android phone via Termux with a single command, producing an Android APK.

The script handles everything automatically: installing dependencies, downloading the NDK/SDK, fetching the latest source, configuring the environment, building the APK, and retrying on failure.

## Features

- **One-command setup** – Paste one command in a fresh Termux; the bootstrap installs `git` if missing, clones the builder, and runs the full build.
- **Source management** – Clones CDDA and checks out the latest tag (or any specified tag).
- **Auto-configuration** – Sets `buildToolsVersion`, `override_ndkVersion`, and SDK versions.
- **Selectable NDK** – `--ndk r28b` (default, the version CDDA targets), `r30` (lzhiyong's current build, clang 21, about 15% faster than r28b in a full build) or `r29` (removed upstream; bring your own archive).
- **Retry on failure** – Retries the build up to 3 times.
- **APK validation** – Rejects empty or sub-1MB invalid APKs.
- **Optional notifications** – Sends a notification via Termux:API when the build finishes.
- **Localized UI** – English and Simplified Chinese, switchable at runtime.
- **Customizable** – Configure the source directory, build variant, notifications, and language via environment variables.
- **Existing checkout reuse** – If `~/cdda-termux-builder` is already a clone of this repository, `install.sh` reuses it as-is without pulling.
- **SSH-preferred clone** – `config` probes GitHub SSH first and clones CDDA over `git@github.com:...` when the key is already in `ssh-agent`; otherwise falls back to HTTPS.
- **Automatic token lookup** – If `pass` is installed and a `github_token` entry exists, `config` and `patch` load it automatically; `export GITHUB_TOKEN` is only needed if you prefer to keep the token elsewhere.

## Requirements

- An Android device (6GB+ RAM recommended, 15GB+ free storage)
- Termux (the [F-Droid version](https://f-droid.org/packages/com.termux) is recommended)
- A stable network connection (~600MB NDK/SDK download on first run)

## Quick Start

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cdda-termux-builder/main/install.sh)"
```

That's it. The bootstrap will install git if missing, clone or update the builder, then run ./scripts/cdda.sh all --yes latest.

If you prefer to inspect the bootstrap first:

```bash
curl -fsSL https://raw.githubusercontent.com/dwvwvvwvwb/cdda-termux-builder/main/install.sh -o install.sh
less install.sh
bash install.sh
```

You can pass any subcommand or options through the bootstrap:

```bash
# Build a specific tag
bash -c "$(curl -fsSL .../install.sh)" all --yes cdda-experimental-2026-03-24-2310

# Install dependencies only
bash -c "$(curl -fsSL .../install.sh)" setup --yes
```

On success, the APK is located at ~/Cataclysm-DDA/android/app/build/outputs/apk/.

## Usage

```
./cdda.sh [command] [options]

Commands:
  setup [--yes]              Install system dependencies and the SDK/NDK (first run)
  config [--yes] [tag]       Configure the project (tag can be a specific tag name or "latest")
  build [--clean] [--yes]    Build the APK (--clean cleans first)
  patch [--yes] [tag]        Patch the built APK with the official libmain.so + libc++_shared.so
  all [--yes] [tag] [--patch] Run setup, config, and build (--patch also runs patch)
  clean                      Remove build artifacts only
  lang [zh_CN|en]            Set or show the UI language
  help                       Show help

Options:
  --ndk r28b|r29|r30         NDK choice: r28b (default, the version CDDA targets),
                             r30 (lzhiyong's current build, clang 21, Android-only)
                             or r29 (removed upstream; bring your own archive)

Environment variables:
  WORK_DIR        Source directory (default: ~/Cataclysm-DDA)
  BUILD_VARIANT   Build variant: release/debug (default: release)
  NOTIFY          Send notifications: true/false (default: true)
  EXT_HOOK        Run ext/ext-hook.sh after build (MacroDroid signal): true/false (default: false)
  CDDA_NDK        NDK choice, same as --ndk (default: r28b)
  CDDA_NDK_TARBALL  Local NDK archive to use instead of downloading
  CDDA_NDK_URL    Mirror URL for the NDK archive
  CDDA_NDK_SHA256 Checksum for that archive (empty = skip verification)
  CDDA_LANG       UI language: en/zh_CN (default: auto-detect)
  GITHUB_TOKEN    Optional GitHub Personal Access Token (see "GitHub Token" below)
```

## Language

The UI is localized via a single locales/zh_CN.po file in the main branch. On first run the language is resolved in this order:

1. CDDA_LANG environment variable
2. ~/.config/cdda-termux-builder/lang (written by ./cdda.sh lang ...)
3. getprop persist.sys.locale (Android / Termux)
4. LANG prefix (standard Linux)
5. en

Available languages are discovered from `locales/*.po`. Drop a new `.po` file there to add a language; no code changes needed.

### Maintaining translations

`setup` already installs Python (the shader step upstream needs `python3`), so translators do not need to install anything extra. Then:

```bash
# Extract msgids from source, merge with existing translations, write back to .po
# (preserves translated strings and #. comments)
./scripts/i18n.sh extract zh_CN

# Check: missing / untranslated / obsolete / duplicates / format errors /
# printf specifier mismatches
./scripts/i18n.sh check

# Translation progress
./scripts/i18n.sh stats

# Create a new language (all msgids with empty msgstr)
./scripts/i18n.sh init ja

# List all msgids found in source
./scripts/i18n.sh list

# Find hardcoded English echo that bypasses log_*/get_txt
./scripts/i18n.sh lint
```

Typical workflow: edit the text in a .sh file → extract → translate the new msgstr entries → check until it is green.

The tool auto-scans scripts/*.sh for get_txt "...", get_txt "$VAR" (including multi-line variables such as HELP_EN), log_* "...", and send_notification "title" "content" — no manual .po editing required.

### Logging and translation conventions

Log functions now auto-translate and format, so new code does not need to wrap get_txt by hand:

```bash
log_info "Build succeeded!"
log_warn "Retry %s/%s" "$r" "$m"
log_error "Unknown LIBS_ARCH: %s" "$LIBS_ARCH"
send_notification "CDDA Build Complete" "APK generated" "$apk"
```

· Always use %s placeholders for variables; never splice $VAR into the msgid string — the shell expands it first, get_txt will not find the original, and the string becomes untranslatable.
· get_txt itself supports the same form: get_txt "x %s" "$a".
· A translation must keep the msgid's %s order: bash printf has no %1$s positional form, so reword instead of reordering.
· ./scripts/i18n.sh check verifies that msgid and msgstr use identical printf conversion types, so %s accidentally translated as %d is caught early.
· ./scripts/i18n.sh lint lists hardcoded English echo that bypasses log_* / get_txt. Judgement is per-command and per-string: file redirects (>file, >>file), sha256sum pipes, and strings that reduce to pure variables after $VAR / $(...) / ${...} removal are skipped. printf is not scanned. The tool does not scan itself.
· The whole tree uses the form above. log_* and send_notification take msgids directly; never wrap them in $(get_txt ...) or $(printf ...) again.

Switch persistently:

```bash
./cdda.sh lang zh_CN
./cdda.sh lang en
```

Or per run:

```bash
CDDA_LANG=zh_CN ./cdda.sh all --yes latest
```

## Examples

```bash
# Interactive build of the latest release
./cdda.sh all latest

# Non-interactive build of a specific tag
./cdda.sh all --yes cdda-experimental-2026-03-24-2310

# Configure only (switch to the latest tag)
./cdda.sh config latest

# Build a debug variant without notifications
BUILD_VARIANT=debug NOTIFY=false ./cdda.sh build

# Use lzhiyong's r30 (clang 21, Android-only)
./cdda.sh all --yes latest --ndk r30

# r29 was deleted upstream; point the script at your own copy
CDDA_NDK_TARBALL=~/android-ndk-r29-aarch64.tar.xz ./cdda.sh all --yes latest --ndk r29

# Same via the environment
CDDA_NDK=r28b ./cdda.sh all --yes latest
```

## Patching (official libmain.so)

The self-built `libmain.so` used to fail to load localization under certain NDK versions. That is fixed in the build now, so the patch step is **optional and off by default** — it stays around as a stopgap in case a similar problem shows up again. If `--ndk r29` builds end up with a missing UI translation, switch back to the default r28b first; if the NDK version really is the cause, fall back to `--patch` below. The `patch` subcommand downloads the pre-extracted official `libmain.so` and `libc++_shared.so` from this repository's releases, replaces them in your built APK, re-signs it, and produces an installable `.apk`.

The `Extract official Android libs` workflow handles the artifacts. It is **manual only** (`workflow_dispatch`, no cron): it takes an official tag, extracts the two `.so` files, packs them into a 7z archive, and publishes it to this repository's releases under the same tag. Run it from the Actions tab when you need a fresh set.

```bash
# Normal pipeline: setup -> config -> build
./cdda.sh all --yes latest

# Same, plus the optional patch step
./cdda.sh all --yes latest --patch

# Patch only (APK already built)
./cdda.sh patch --yes

# Patch a specific tag
./cdda.sh patch --yes --tag cdda-experimental-2026-10-28-2013
```

Output: `~/.cdda_patch_cache/cdda-termux-patched-<tag>.apk`

Install directly:

```bash
termux-open ~/.cdda_patch_cache/cdda-termux-patched-<tag>.apk
```

### Environment variables

| Variable | Default | Description |
|---|---|---|
| `LIBS_REPO` | `dwvwvvwvwb/cdda-termux-builder` | Repository holding the extracted `.so` files |
| `LIBS_ARCH` | `arm64` | `arm64` (64-bit) or `arm32` (32-bit) |
| `PATCH_CACHE_DIR` | `~/.cdda_patch_cache` | Cache directory for downloads and intermediates |
| `GITHUB_TOKEN_PASS_ENTRY` | `github_token Git/github.com` | `pass` entry names to try, whitespace-separated; first hit wins |

### Prerequisites

- `./cdda.sh build` has been run and an APK exists under `~/Cataclysm-DDA/android/app/build/outputs/apk/`;
- For signing, `~/Cataclysm-DDA/android/keystore.properties` must exist and `apksigner` must be available (otherwise the output APK is unsigned).

## GitHub Token (Recommended)

If `pass` is installed and a `github_token` entry exists, `config` and `patch` load it automatically — no need to `export GITHUB_TOKEN`. By default it tries `github_token`, then `Git/github.com` — the entry that `setup-keychain-pass.sh` writes for its `git-credential-pass` helper. Set `GITHUB_TOKEN_PASS_ENTRY` to a whitespace-separated list to change the lookup order.

Both entry layouts are understood: the plain one (secret on the first line, metadata below) and `key=value` pairs, where the `password=` line is used. `key=value` lines are never mistaken for the secret itself.

```bash
pass insert -m Git/github.com     # username=dwvwvvwvwb / password=github_pat_...
./cdda.sh config --yes latest     # found automatically
```

When TAG=latest, the script queries the GitHub Releases API to resolve the latest tag. This endpoint works anonymously, but the rate limits differ significantly:

Mode Rate limit Notes
With GITHUB_TOKEN 5000 requests/hour Per token
Anonymous 60 requests/hour Per IP; shared IPs (VPS, CI runners, proxy pools) are easily rate-limited

If you hit a mysterious 403 while fetching the latest tag, it is almost always anonymous rate limiting. Setting a token avoids it:

```bash
export GITHUB_TOKEN=ghp_xxxxxxxxxxxxxxxxxxxx
./cdda.sh all --yes latest
```

· Classic token: the repo scope is enough (public repos may work without it, but including it is safer).
· Fine-grained token: select CleverRaven/Cataclysm-DDA and grant Contents: Read.
· Without a token the script still works; it just warns about the lower limit and continues anonymously.

## Signing the APK (Optional)

To produce a signed APK, place a keystore.properties file in Cataclysm-DDA/android/ before building.

Example content:

```
storeFile=/path/to/keystore.jks
storePassword=your_store_password
keyAlias=your_key_alias
keyPassword=your_key_password
```

Gradle reads it automatically and signs the build.

## Speeding Up Subsequent Builds with ccache

ccache is installed automatically and enabled by default during builds. It caches compilation artifacts and significantly reduces rebuild time.

1. To tune cache behavior (e.g. compression or size limits), set environment variables before running the script:
   ```bash
   export CCACHE_COMPRESS=1          # Enable compression to save space
   export CCACHE_MAXSIZE=5G          # Limit the cache to 5GB
   ```
2. The cache is stored in ~/.ccache by default. Use ccache -s to view stats and ccache -C to clear it.
3. Run the build command as usual (e.g. ./cdda.sh all --yes latest).

## How It Works

1. Bootstrap – install.sh installs git if missing, reuses an existing checkout of this repository at ~/cdda-termux-builder when present (no pull), or shallow-clones it otherwise, then execs into ./scripts/cdda.sh.
2. **Setup** – Installs git, make, clang, curl, jq, xz-utils, gettext, openjdk-17, coreutils, which, cmake, ninja, ccache, 7zip, zip, python, and glslang via pkg (python3 and glslangValidator are required by the shader step; on Debian the validator is packaged as glslang-tools). Downloads and verifies the SDK (lzhiyong/termux-ndk). The NDK has three sources:

   - **r28b (default)**: downloads and verifies `dwvwvvwvwb/android-ndk-aarch64` (aarch64-host r28b) and unpacks it into `$ANDROID_HOME/ndk/28.1.13356709`. This is the version CDDA targets, so issues/PRs built with it stay reproducible.
   - **r30**: downloads and verifies `android-ndk-r30-aarch64.tar.xz` from `lzhiyong/termux-ndk` and unpacks it into `$ANDROID_HOME/ndk/30.0.16248370` (clang 21). Its host tools are **dynamically linked against bionic** with the interpreter hardcoded to `/system/bin/linker64`, so they run on Android/Termux but not under proot or on a plain aarch64 Linux. Measured on one device, a full `assembleRelease` took 50 min with r30, 49 min with the old r29 and 59 min with the self-built r28b (clang 19) — the slowdown came from the clang version, not from the build being self-made.
   - **r29**: upstream deleted the asset when it published r30 on 2026-12-09 and reused the `android-ndk` tag, so the original URL is 404. Existing installs keep working; to install it, supply `android-ndk-r29-aarch64.tar.xz` yourself via `CDDA_NDK_TARBALL=/path/to.tar.xz` or `CDDA_NDK_URL=<mirror>`.

   Either way Gradle resolves it through `override_ndkVersion` instead of the deprecated `ndk.dir`. Creates cmake/ninja symlinks in the SDK directory.
3. Configure – Shallow-clones the CDDA source over SSH when git ls-remote git@github.com:CleverRaven/Cataclysm-DDA.git succeeds (key already in ssh-agent), falling back to HTTPS otherwise, and checks out the specified tag. Resolves GITHUB_TOKEN from pass when unset. Creates local.properties with the SDK/NDK paths and version overrides.
4. Build – Temporarily adds buildToolsVersion to app/build.gradle, selects the NDK host tag that actually exists (linux-x86_64 for r28b and r30, linux-aarch64 for the old r29 package), and runs ./gradlew assembleRelease (or debug). On success, locates the APK (>1MB) and sends a notification.

## Troubleshooting

**"Permission denied" for clang++ in the NDK**

The script fixes the symlinks automatically. If the problem persists, delete $ANDROID_HOME/ndk/28.1.13356709 and rerun ./cdda.sh setup.

**`--ndk r29` says "no download URL"**

Upstream deleted the r29 asset. Three options: pass the original `android-ndk-r29-aarch64.tar.xz` with `CDDA_NDK_TARBALL=/path/to.tar.xz`; point `CDDA_NDK_URL` at a mirror (keep `CDDA_NDK_SHA256`; the original checksum is `02e10e4ddfe8deaeb0bd0cf29d04c981ed5bc8a5d6b560ebb9e7661f472d684b`); or switch to `--ndk r30` (same clang 21, Android-only) or the default r28b.

**`CXX5304` and "Found corrupted package.xml" with r30**

Harmless. r30's `package.xml` uses the `repo/common/03` schema, which the AGP bundled with CDDA (8.7.3) does not know; AGP falls back to `source.properties`, still resolves 30.0.16248370 correctly, and the build proceeds normally. To silence it, rename the file — nothing else in Termux reads it:

```bash
mv $ANDROID_HOME/ndk/30.0.16248370/package.xml $ANDROID_HOME/ndk/30.0.16248370/package.xml.bak
```

Do not hand-edit the namespace: the element structure differs, and you would get a hard failure instead of a warning.

**`ld.lld: error: undefined symbol:` after a source update**

A newly added `.cpp` was never picked up by the cached CMake configure, so `build.ninja` does not compile it. After a failed build the script scans the log for this error and repairs in two stages: stage 1 deletes only `CMakeCache.txt`, `*.ninja` and the AGP manifests under `android/app/.cxx` (object files are kept, so usually only the new file is compiled); stage 2 removes `.cxx` entirely. Repaired runs are logged as `build_android_*_autorepairN.log` with `auto-repair` markers in both the file and the terminal, for success and failure alike. Set `AUTO_REPAIR=false` to disable it. Ctrl+C counts as a failure: no retry, the failure notification still fires, the log gets an `[interrupted]` marker, and the script exits 130 (a normal build failure exits 1).

**`ninja: error: ... missing and no known rule to make it` after a source update**

The opposite case: upstream removes or reverts a `.cpp` (for example `src/water_splash.cpp`, added and then reverted upstream in December 2026). The checkout no longer has the file, but the cached `build.ninja` still lists it as an input and ninja aborts before CMake gets a chance to reconfigure. The same auto-repair loop catches this when the ninja error names a file that is gone and no longer tracked by git, then runs the same stage 1 / stage 2 cleanup. A file that git still tracks but that is missing on disk is treated as a broken checkout and is not auto-repaired. To fix it by hand, delete the stale cache and rebuild:

```bash
rm -rf ~/Cataclysm-DDA/android/app/.cxx
```

**Using your own NDK archive**

```bash
CDDA_NDK_TARBALL=~/android-ndk-r29-aarch64.tar.xz ./cdda.sh setup --ndk r29
# repacked by hand, checksum will not match -> clear it explicitly:
CDDA_NDK_TARBALL=~/my-ndk.tar.xz CDDA_NDK_SHA256= ./cdda.sh setup --ndk r29
```

**Gradle tries to download build-tools 30.0.3**

The script adds buildToolsVersion "35.0.0" (or your highest local version) to build.gradle to block the download. Make sure the SDK contains at least one build-tools version (e.g. 35.0.0).

**Wrong Java version**

The script sets JAVA_HOME to OpenJDK 17 automatically. If multiple Java installations exist, ensure java -version reports OpenJDK 17.

**Out of disk space**

Clean old build artifacts and logs: rm -rf ~/Cataclysm-DDA ~/android-sdk ~/.cdda_build_logs/*. The script checks free space at startup and warns.

**HTTP 403 when fetching the latest tag**

Almost always anonymous rate limiting (60 requests/hour per IP). Set GITHUB_TOKEN as described in "GitHub Token" above. The API response body (Bad credentials, API rate limit exceeded, etc.) is printed in the logs to help distinguish authentication failures from rate limiting.

**HTTPS is used even though I have an SSH key**

`config` probes GitHub SSH with `BatchMode=yes`, so it never blocks on a passphrase prompt. Load the key into the agent first: `ssh-add ~/.ssh/id_ed25519` (or use the `ssha` helper), then rerun `./cdda.sh config`.

## Acknowledgements

· dwvwvvwvwb for the aarch64-host r28b NDK build used here (ThinLTO + PGO, maintained alongside this script).
· lzhiyong for the Termux-compatible Android SDK package, and for the aarch64 r29 NDK that made this project possible in the first place (that asset has since been removed from its releases; r30 remains).
· The Cataclysm-DDA development team.

## License

This project is licensed under the GNU General Public License v3.0 – see the LICENSE file for details.