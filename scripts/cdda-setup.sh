#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/cdda-common.sh"

# NDK_SHA256 / NDK_URL / NDK_VERSION / ANDROID_NDK_HOME come from
# set_ndk() in cdda-common.sh (choice: --ndk r28b|r29, default r28b).
SDK_SHA256="8a23d2a10897ad74e34e10d7d2647ed450fad194d622b8b46e1ebd44557171ad"

YES_MODE=false
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y)
            YES_MODE=true
            shift
            ;;
        --ndk)
            shift
            if [ $# -gt 0 ]; then shift; fi
            ;;
        *)
            shift
            ;;
    esac
done

check_disk_space 15360 "$YES_MODE"

log_step "Updating package list..."
retry_command "pkg update -y" || {
    log_error "Failed to update package list, check network"
    exit 1
}

log_step "Installing required packages..."
# python3 + glslangValidator are needed by the shader step upstream added
# (preBuild -> compileShaders -> tools/build_shaders.py). On Debian the
# validator comes from glslang-tools; in Termux the package is glslang, and
# python ships python3.
retry_command "pkg install -y" git make clang curl jq xz-utils gettext openjdk-17 coreutils which cmake ninja ccache 7zip zip python glslang || {
    log_error "Failed to install required packages"
    exit 1
}

log_step "Checking NDK and SDK..."

SDK_FILE="sdk.tar.xz"
SDK_URL="https://github.com/lzhiyong/termux-ndk/releases/download/android-sdk/android-sdk-aarch64.tar.xz"
if [ -n "$ANDROID_HOME" ] && [ -d "$ANDROID_HOME" ] && [ -d "$ANDROID_HOME/build-tools" ]; then
    log_info "SDK already exists %s" "$ANDROID_HOME"
else
    log_info "Downloading SDK..."
    if ! verify_checksum_and_retry "$SDK_FILE" "$SDK_SHA256" "$SDK_URL"; then
        log_error "SDK download or checksum failed"
        exit 1
    fi

    log_info "Extracting SDK..."
    target_dir=$(dirname "$ANDROID_HOME")
    tar -xf "$SDK_FILE" -C "$target_dir"
    if [ ! -d "$ANDROID_HOME/build-tools" ]; then
        log_error "SDK extraction failed: build-tools directory not found"
        exit 1
    fi
    rm "$SDK_FILE"
fi

# The NDK is installed straight into the SDK standard location:
# $ANDROID_HOME/ndk/<version>. local.properties omits ndk.dir; Gradle finds
# the NDK through override_ndkVersion.
#
# lzhiyong's SDK package does NOT bundle an NDK — the r29 build has to be
# downloaded separately, same as our self-built r28b. The only differences are
# the archive name and the toolchain host directory (r28b keeps its binaries in
# prebuilt/linux-x86_64 with linux-aarch64 symlinked, r29 only ships
# prebuilt/linux-aarch64).
NDK_FILE="ndk.tar.xz"

# An extracted NDK always carries source.properties; ndk-build is present in the
# official layout but not guaranteed in every repack, so accept either.
ndk_installed() {
    [ -f "$1/ndk-build" ] || [ -f "$1/source.properties" ]
}

if ndk_installed "$ANDROID_NDK_HOME"; then
    log_info "NDK already exists %s" "$ANDROID_NDK_HOME"
else
    log_info "Downloading NDK %s..." "$CDDA_NDK"
    if ! verify_checksum_and_retry "$NDK_FILE" "$NDK_SHA256" "$NDK_URL"; then
        log_error "NDK download or checksum failed"
        exit 1
    fi

    log_info "Extracting NDK..."
    ndk_parent="$(dirname "$ANDROID_NDK_HOME")"
    mkdir -p "$ndk_parent"
    rm -rf "$ANDROID_NDK_HOME"

    # The archive unpacks to $NDK_PKG_DIRNAME; rename it to the version dir inside ndk/
    # (same-filesystem rename, no extra copy). If a repack uses a different top
    # directory name, fall back to the only directory that looks like an NDK.
    tar -xf "$NDK_FILE" -C "$ndk_parent"
    ndk_src="$ndk_parent/$NDK_PKG_DIRNAME"
    if ! ndk_installed "$ndk_src"; then
        for cand in "$ndk_parent"/*; do
            [ -d "$cand" ] || continue
            if ndk_installed "$cand"; then
                ndk_src="$cand"
                log_warn "Archive top dir is %s, not %s" "$(basename "$cand")" "$NDK_PKG_DIRNAME"
                break
            fi
        done
    fi
    if ! ndk_installed "$ndk_src"; then
        log_error "NDK extraction failed: no NDK found under %s" "$ndk_parent"
        exit 1
    fi
    if [ "$ndk_src" != "$ANDROID_NDK_HOME" ]; then
        mv "$ndk_src" "$ANDROID_NDK_HOME"
    fi
    rm -f "$NDK_FILE"

    ndk_prebuilt="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt"
    if [ -d "$ndk_prebuilt/linux-x86_64" ]; then
        fix_ndk_clangpp "$ndk_prebuilt/linux-x86_64/bin"
    elif [ -d "$ndk_prebuilt/linux-aarch64" ]; then
        fix_ndk_clangpp "$ndk_prebuilt/linux-aarch64/bin"
    else
        log_warn "No toolchain host dir under %s" "$ndk_prebuilt"
    fi

    ndk_rev="$(ndk_revision "$ANDROID_NDK_HOME" || true)"
    if [ -n "$ndk_rev" ] && [ "$ndk_rev" != "$NDK_VERSION" ]; then
        log_warn "NDK Pkg.Revision is %s but expected %s" "$ndk_rev" "$NDK_VERSION"
        log_warn "Gradle's override_ndkVersion will not find it; update NDK_VERSION"
    fi
fi

setup_cmake_ninja_symlinks
log_info "Environment setup complete!"
