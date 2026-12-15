#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/cdda-common.sh"

WORK_DIR="${WORK_DIR:-$HOME/Cataclysm-DDA}"
BUILD_VARIANT="${BUILD_VARIANT:-release}"
NOTIFY="${NOTIFY:-true}"
# EXT_HOOK can be set via env, or persisted by install.sh in the config file.
if [ -z "${EXT_HOOK:-}" ] && [ -f "$HOME/.config/cdda-termux-builder/ext_hook" ]; then
    EXT_HOOK="$(cat "$HOME/.config/cdda-termux-builder/ext_hook")"
fi
EXT_HOOK="${EXT_HOOK:-false}"
APK_ABS_PATH=""
MAX_RETRY=3

DO_CLEAN=false
YES_MODE=false
while [ $# -gt 0 ]; do
    case "$1" in
        --clean-only)
            DO_CLEAN_ONLY=true
            shift
            ;;
        --clean)
            DO_CLEAN=true
            shift
            ;;
        --yes|-y)
            YES_MODE=true
            shift
            ;;
        *)
            shift
            ;;
    esac
done

retry_build() {
    local retry=0
    local success=0
    if [ "$EXT_HOOK" = "true" ]; then
        bash "$REPO_ROOT/ext/ext-hook.sh" start || true
    fi
    while [ $retry -lt $MAX_RETRY ]; do
        if build_android_core; then
            success=1
            break
        else
            retry=$((retry + 1))
            if [ $retry -lt $MAX_RETRY ]; then
                log_warn "Build failed, retrying %s/%s ..." "$retry" "$MAX_RETRY"
                sleep 3
            fi
        fi
    done
    if [ $success -eq 1 ]; then
        log_info "Build succeeded!"
        if [ "$EXT_HOOK" = "true" ]; then
            bash "$REPO_ROOT/ext/ext-hook.sh" success "$APK_ABS_PATH" || true
        fi
        return 0
    else
        log_error "Build failed after %s retries" "$MAX_RETRY"
        send_notification "CDDA Build Failed" "Check logs" ""
        if [ "$EXT_HOOK" = "true" ]; then
            bash "$REPO_ROOT/ext/ext-hook.sh" failure || true
        fi
        return 1
    fi
}

# CI regenerates src/lang_stats.inc from lang/po/*.po; a plain checkout has it
# empty, and options.cpp hides every language whose percentage is 0, so local
# APKs otherwise list English only. Rebuild it before Gradle runs.
generate_lang_stats() {
    local tree="$1"
    local stats="$tree/lang/stats"
    local inc="$tree/src/lang_stats.inc"
    local po lang t u found=""

    [ -d "$tree/lang/po" ] || return 0
    if ! command -v msgattrib >/dev/null 2>&1; then
        log_warn "msgattrib not found, leaving %s as is" "$inc"
        return 0
    fi

    mkdir -p "$stats"
    rm -f "$stats"/*

    for po in "$tree"/lang/po/*.po; do
        [ -f "$po" ] || continue
        lang="$(basename "$po" .po)"
        case "$lang" in placeholder|*DO_NOT_EDIT*) continue ;; esac
        # msgattrib counts the header entry too; upstream subtracts it as well
        t=$(msgattrib --translated "$po" | grep -c '^msgid') || true
        u=$(msgattrib --untranslated "$po" | grep -c '^msgid') || true
        printf '{"%s"sv, %d, %d},\n' "$lang" "$((t - 1))" "$((u - 1))" > "$stats/$lang"
        found="$found $lang"
    done

    if [ -z "$found" ]; then
        log_warn "no lang/po/*.po found, leaving %s as is" "$inc"
        return 0
    fi

    cat "$stats"/* > "$inc"
    log_info "Regenerated src/lang_stats.inc:%s" "$found"
}

build_android_core() {
    [ -x "$WORK_DIR/android/gradlew" ] || chmod +x "$WORK_DIR/android/gradlew"

    if [ "$DO_CLEAN_ONLY" = true ]; then
        log_info "Performing clean only..."
        cd "$WORK_DIR/android" && ./gradlew clean -Pversion_header_path="$WORK_DIR/src/version.h"
        exit 0
    fi
    if [ "$DO_CLEAN" = true ]; then
        log_info "Cleaning..."
        (cd "$WORK_DIR/android" && ./gradlew clean -Pversion_header_path="$WORK_DIR/src/version.h")
    fi

    generate_lang_stats "$WORK_DIR"

    # The self-built r28b keeps its toolchain under prebuilt/linux-x86_64 (with
    # linux-aarch64 symlinked to it), while lzhiyong's r29 only ships
    # prebuilt/linux-aarch64. Pick whichever actually exists.
    if [ -d "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64" ]; then
        export NDK_HOST_TAG=linux-x86_64
    else
        export NDK_HOST_TAG=linux-aarch64
    fi

    if [ -z "$JAVA_HOME" ]; then
        if command -v java >/dev/null 2>&1; then
            java_path=$(readlink -f $(which java))
            JAVA_HOME=$(dirname $(dirname "$java_path"))
            export JAVA_HOME
            log_info "Auto-set JAVA_HOME=%s" "$JAVA_HOME"
        else
            log_error "java not found, ensure openjdk is installed"
            return 1
        fi
    fi

    cd "$WORK_DIR/android" || return 1

    # Disable the aapt2 daemon to avoid crashes caused by leftover sockets
    local gradle_props="gradle.properties"
touch "$gradle_props"
sed -i '/^android.enableAapt2Daemon=/d' "$gradle_props"
echo "android.enableAapt2Daemon=false" >> "$gradle_props"

    local gradle_file="app/build.gradle"
    local gradle_bak="app/build.gradle.bak"
    cp "$gradle_file" "$gradle_bak"
    trap 'if [ -f "$gradle_bak" ]; then mv "$gradle_bak" "$gradle_file"; fi' EXIT

    local build_tools_version=$(find_build_tools_version) || return 1
    sed -i '/buildToolsVersion/d' "$gradle_file"
    sed -i "/android {/a\    buildToolsVersion \"$build_tools_version\"" "$gradle_file"

    local aapt2_path="$ANDROID_HOME/build-tools/$build_tools_version/aapt2"
    if [ ! -x "$aapt2_path" ]; then
        log_error "aapt2 not executable: %s" "$aapt2_path"
        return 1
    fi

    clean_old_logs
    local build_log="${BUILD_LOGS_DIR}/build_android_$(date +%Y%m%d_%H%M%S).log"
    log_info "Building %s variant, log: %s" "$BUILD_VARIANT" "$build_log"

    ./gradlew "assemble${BUILD_VARIANT^}" \
        -Pandroid.aapt2FromMavenOverride="$aapt2_path" \
        -Pabi_arm_32=false \
        -Pabi_arm_64=true \
        -Pversion_header_path="$WORK_DIR/src/version.h" \
        2>&1 | tee "$build_log"

    local gradle_exit=${PIPESTATUS[0]}
    if [ $gradle_exit -ne 0 ]; then
        log_error "Build failed, see log: %s" "$build_log"
        return 1
    fi

    local apk_file=""
    local variant_lower="${BUILD_VARIANT,,}"

    if [ -d "app/build/outputs/apk/experimental/$variant_lower" ]; then
        apk_file=$(find "app/build/outputs/apk/experimental/$variant_lower" -name "*.apk" -type f -size +1M 2>/dev/null | head -1)
    fi
    if [ -z "$apk_file" ] && [ -d "app/build/outputs/apk/stable/$variant_lower" ]; then
        apk_file=$(find "app/build/outputs/apk/stable/$variant_lower" -name "*.apk" -type f -size +1M 2>/dev/null | head -1)
    fi
    if [ -z "$apk_file" ]; then
        apk_file=$(find "app/build/outputs/apk" -name "*.apk" -type f -size +1M 2>/dev/null | head -1)
    fi

    if [ -z "$apk_file" ]; then
        log_error "No valid APK found (size >1MB)"
        return 1
    fi

    APK_ABS_PATH=$(realpath "$apk_file")
    log_info "Build successful! APK location: %s" "$APK_ABS_PATH"
    send_notification "CDDA Build Complete" "APK generated" "$APK_ABS_PATH"
    return 0
}

retry_build
