#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/cdda-common.sh"

NDK_SHA256="9f424d8143698b709e8e0af188572cb1e47c25399ca41da1b267db3307d47f78"
SDK_SHA256="8a23d2a10897ad74e34e10d7d2647ed450fad194d622b8b46e1ebd44557171ad"

YES_MODE=false
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y)
            YES_MODE=true
            shift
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
NDK_FILE="ndk.tar.xz"
NDK_URL="https://github.com/dwvwvvwvwb/android-ndk-aarch64/releases/download/r28b-aarch64.1/android-ndk-r28b-aarch64.tar.xz"
if [ -f "$ANDROID_NDK_HOME/ndk-build" ]; then
    log_info "NDK already exists %s" "$ANDROID_NDK_HOME"
else
    log_info "Downloading NDK..."
    if ! verify_checksum_and_retry "$NDK_FILE" "$NDK_SHA256" "$NDK_URL"; then
        log_error "NDK download or checksum failed"
        exit 1
    fi

    log_info "Extracting NDK..."
    ndk_parent="$(dirname "$ANDROID_NDK_HOME")"
    mkdir -p "$ndk_parent"
    rm -rf "$ANDROID_NDK_HOME"

    # The archive unpacks to $NDK_PKG_DIRNAME; rename it to the version dir inside ndk/
    # (same-filesystem rename, no extra copy).
    tar -xf "$NDK_FILE" -C "$ndk_parent"
    if [ ! -f "$ndk_parent/$NDK_PKG_DIRNAME/ndk-build" ]; then
        log_error "NDK extraction failed: %s/ndk-build not found" "$NDK_PKG_DIRNAME"
        exit 1
    fi
    mv "$ndk_parent/$NDK_PKG_DIRNAME" "$ANDROID_NDK_HOME"
    rm -f "$NDK_FILE"

    fix_ndk_clangpp "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"

    ndk_rev="$(ndk_revision "$ANDROID_NDK_HOME" || true)"
    if [ -n "$ndk_rev" ] && [ "$ndk_rev" != "$NDK_VERSION" ]; then
        log_warn "NDK Pkg.Revision is %s but expected %s" "$ndk_rev" "$NDK_VERSION"
        log_warn "Gradle's override_ndkVersion will not find it; update NDK_VERSION"
    fi
fi

setup_cmake_ninja_symlinks
log_info "Environment setup complete!"
