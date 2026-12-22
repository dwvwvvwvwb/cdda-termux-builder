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

# Auto-repair: a source update that adds a new .cpp is not picked up by the
# CMake configure cached in android/app/.cxx, so build.ninja never compiles it
# and the linker reports "ld.lld: error: undefined symbol". When that happens
# after a failed build we drop the stale CMake state and retry. Stage 1 only
# removes the CMake cache / ninja manifests (keeps object files, so only the
# new translation unit is compiled); stage 2 wipes .cxx entirely.
AUTO_REPAIR="${AUTO_REPAIR:-true}"
MAX_AUTO_REPAIR=2
AUTO_REPAIR_STAGE=0
AUTO_REPAIR_TRIGGERED=false
LAST_BUILD_LOG=""
INTERRUPTED=false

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

# Ctrl+C: remember it and stop retrying. A foreground pipeline (gradle | tee)
# receives SIGINT from the terminal as well; bash runs this trap after it
# unwinds. A second SIGINT exits right away. An interrupted run still counts
# as a failure (failure notification + ext-hook), but exits with 130 so it can
# be told apart from a build error (exit 1).
on_interrupt() {
    if [ "$INTERRUPTED" = true ]; then
        exit 130
    fi
    INTERRUPTED=true
}
trap on_interrupt INT

# Append a machine-greppable marker to a build log so repaired / interrupted
# runs can be told apart from ordinary ones afterwards.
mark_build_log() {
    [ -n "$LAST_BUILD_LOG" ] && [ -f "$LAST_BUILD_LOG" ] || return 0
    printf '\n=== [%s] %s ===\n' "$1" "$2" >> "$LAST_BUILD_LOG"
}

# Does this log contain the link failure that a stale CMake cache produces?
log_has_stale_cmake_error() {
    local log_file="$1"
    [ -n "$log_file" ] && [ -f "$log_file" ] || return 1
    grep -Eq 'ld\.lld: error: undefined symbol:|ld: error: undefined symbol:' "$log_file"
}

# Sanity check: only treat the link error as a stale cache when some source
# file is newer than build.ninja. A genuinely missing symbol (upstream API
# change, removed library) then does not burn a long native rebuild.
cmake_state_is_stale() {
    local cxx_dir="$WORK_DIR/android/app/.cxx"
    local ninja_file newer

    STALE_NEWER_SOURCE=""
    STALE_NINJA_FILE=""
    [ -d "$cxx_dir" ] || return 1

    while IFS= read -r ninja_file; do
        [ -n "$ninja_file" ] || continue
        [ -f "$ninja_file" ] || continue
        newer=$(find "$WORK_DIR/src" "$WORK_DIR/CMakeLists.txt" -type f \
            -newer "$ninja_file" \
            \( -name '*.cpp' -o -name '*.cc' -o -name '*.c' -o -name 'CMakeLists.txt' \) \
            -print -quit 2>/dev/null) || newer=""
        if [ -n "$newer" ]; then
            STALE_NEWER_SOURCE="$newer"
            STALE_NINJA_FILE="$ninja_file"
            return 0
        fi
    done < <(find "$cxx_dir" -name build.ninja -type f 2>/dev/null)
    return 1
}

auto_repair_cmake() {
    local stage="$1"
    local android_dir="$WORK_DIR/android"
    local cxx_dir
    local cxx_dirs=()

    while IFS= read -r cxx_dir; do
        [ -n "$cxx_dir" ] && cxx_dirs+=("$cxx_dir")
    done < <(find "$android_dir" -maxdepth 4 -type d -name .cxx 2>/dev/null)

    if [ ${#cxx_dirs[@]} -eq 0 ]; then
        log_warn "Auto-repair: no .cxx directory under %s, nothing to clean" "$android_dir"
        return 0
    fi

    local d
    if [ "$stage" -ge 2 ]; then
        log_warn "Auto-repair (stage %s/%s): removing %s for a full CMake reconfigure" \
            "$stage" "$MAX_AUTO_REPAIR" "$WORK_DIR/android/app/.cxx"
        for d in "${cxx_dirs[@]}"; do
            rm -rf "$d"
        done
    else
        log_warn "Auto-repair (stage %s/%s): removing CMake cache and ninja manifests in %s (object files kept)" \
            "$stage" "$MAX_AUTO_REPAIR" "$WORK_DIR/android/app/.cxx"
        for d in "${cxx_dirs[@]}"; do
            find "$d" -type f \( -name CMakeCache.txt -o -name '*.ninja' -o -name 'android_gradle_build*.json' \) -delete 2>/dev/null || true
        done
    fi
    return 0
}

# Called after a failed build. Returns 0 when a repair was performed and the
# build should be retried immediately, 1 when the failure is something else.
maybe_auto_repair() {
    [ "$AUTO_REPAIR" = "true" ] || return 1
    [ "$AUTO_REPAIR_STAGE" -lt "$MAX_AUTO_REPAIR" ] || return 1
    [ -n "$LAST_BUILD_LOG" ] && [ -f "$LAST_BUILD_LOG" ] || return 1
    log_has_stale_cmake_error "$LAST_BUILD_LOG" || return 1
    STALE_NEWER_SOURCE=""
    STALE_NINJA_FILE=""

    # The staleness check only makes sense before the first repair; once we
    # have reconfigured, a repeat of the same error is why stage 2 exists.
    if [ "$AUTO_REPAIR_STAGE" -eq 0 ] && ! cmake_state_is_stale; then
        log_warn "Auto-repair skipped: link error looks like a real missing symbol (CMake state is newer than sources)"
        return 1
    fi

    AUTO_REPAIR_STAGE=$((AUTO_REPAIR_STAGE + 1))
    AUTO_REPAIR_TRIGGERED=true

    log_warn "Auto-repair triggered (stage %s/%s): undefined symbol caused by stale CMake cache; rebuilding" \
        "$AUTO_REPAIR_STAGE" "$MAX_AUTO_REPAIR"
    if [ -n "$STALE_NEWER_SOURCE" ]; then
        log_warn "Newer source than build.ninja: %s" "$STALE_NEWER_SOURCE"
    fi
    printf '  %s\n' "$(grep -m 3 -E 'undefined symbol:' "$LAST_BUILD_LOG" || true)"
    mark_build_log "auto-repair" "TRIGGERED stage=${AUTO_REPAIR_STAGE}/${MAX_AUTO_REPAIR} log_ref=${LAST_BUILD_LOG}"

    auto_repair_cmake "$AUTO_REPAIR_STAGE"
    sleep 1 || true
    return 0
}

retry_build() {
    local retry=0
    local success=0
    local rc=0
    if [ "$EXT_HOOK" = "true" ]; then
        bash "$REPO_ROOT/ext/ext-hook.sh" start || true
    fi
    while [ $retry -lt $MAX_RETRY ]; do
        if [ "$INTERRUPTED" = true ]; then
            break
        fi
        rc=0
        build_android_core || rc=$?
        if [ $rc -eq 0 ]; then
            success=1
            break
        fi
        if [ "$INTERRUPTED" = true ] || [ $rc -eq 130 ]; then
            INTERRUPTED=true
            break
        fi
        if maybe_auto_repair; then
            # A repair attempt is bounded by MAX_AUTO_REPAIR and does not
            # consume one of the ordinary retries.
            continue
        fi
        retry=$((retry + 1))
        if [ $retry -lt $MAX_RETRY ]; then
            log_warn "Build failed, retrying %s/%s ..." "$retry" "$MAX_RETRY"
            sleep 3 || true
            if [ "$INTERRUPTED" = true ]; then
                break
            fi
        fi
    done
    if [ $success -eq 1 ]; then
        if [ "$AUTO_REPAIR_TRIGGERED" = true ]; then
            mark_build_log "auto-repair" "RESULT=success stage=${AUTO_REPAIR_STAGE}/${MAX_AUTO_REPAIR}"
            log_info "Build succeeded after auto-repair (stage %s/%s): stale CMake cache was regenerated" \
                "$AUTO_REPAIR_STAGE" "$MAX_AUTO_REPAIR"
        else
            log_info "Build succeeded!"
        fi
        if [ "$EXT_HOOK" = "true" ]; then
            bash "$REPO_ROOT/ext/ext-hook.sh" success "$APK_ABS_PATH" || true
        fi
        return 0
    else
        if [ "$INTERRUPTED" = true ]; then
            mark_build_log "interrupted" "RESULT=interrupted auto_repair_stage=${AUTO_REPAIR_STAGE}/${MAX_AUTO_REPAIR}"
            log_warn "Build interrupted by user (Ctrl+C); not retrying"
            log_error "Build failed: interrupted by user"
            send_notification "CDDA Build Failed (interrupted)" "Build cancelled by user" ""
            if [ "$EXT_HOOK" = "true" ]; then
                bash "$REPO_ROOT/ext/ext-hook.sh" failure || true
            fi
            return 130
        fi
        if [ "$AUTO_REPAIR_TRIGGERED" = true ]; then
            mark_build_log "auto-repair" "RESULT=failure stage=${AUTO_REPAIR_STAGE}/${MAX_AUTO_REPAIR}"
            log_error "Build failed even after auto-repair (stage %s/%s)" \
                "$AUTO_REPAIR_STAGE" "$MAX_AUTO_REPAIR"
            send_notification "CDDA Build Failed (auto-repair attempted)" "Check logs" ""
        else
            log_error "Build failed after %s retries" "$MAX_RETRY"
            send_notification "CDDA Build Failed" "Check logs" ""
        fi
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
    LAST_BUILD_LOG=""
    [ "$INTERRUPTED" = true ] && return 130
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
    [ "$INTERRUPTED" = true ] && return 130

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
            java_path=$(readlink -f "$(command -v java)")
            JAVA_HOME=$(dirname "$(dirname "$java_path")")
            export JAVA_HOME
            log_info "Auto-set JAVA_HOME=%s" "$JAVA_HOME"
        else
            log_error "java not found, ensure openjdk is installed"
            return 1
        fi
    fi

    cd "$WORK_DIR/android" || return 1

    # Disable the aapt2 daemon to avoid crashes caused by leftover sockets.
    # This modification to gradle.properties is intentionally NOT restored on
    # exit — CDDA builds in Termux always need it, and the file is under the
    # ignored Cataclysm-DDA/ checkout, so it does not dirty the builder repo.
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
    local log_tag=""
    if [ "$AUTO_REPAIR_STAGE" -gt 0 ]; then
        log_tag="_autorepair${AUTO_REPAIR_STAGE}"
    fi
    local build_log="${BUILD_LOGS_DIR}/build_android_$(date +%Y%m%d_%H%M%S)${log_tag}.log"
    LAST_BUILD_LOG="$build_log"
    log_info "Building %s variant, log: %s" "$BUILD_VARIANT" "$build_log"

    ./gradlew "assemble${BUILD_VARIANT^}" \
        -Pandroid.aapt2FromMavenOverride="$aapt2_path" \
        -Pabi_arm_32=false \
        -Pabi_arm_64=true \
        -Pversion_header_path="$WORK_DIR/src/version.h" \
        2>&1 | tee "$build_log"

    local gradle_exit=${PIPESTATUS[0]}
    if [ "$INTERRUPTED" = true ]; then
        return 130
    fi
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
    if [ "$AUTO_REPAIR_TRIGGERED" = true ]; then
        send_notification "CDDA Build Complete (auto-repaired)" "APK generated after CMake auto-repair" "$APK_ABS_PATH"
    else
        send_notification "CDDA Build Complete" "APK generated" "$APK_ABS_PATH"
    fi
    return 0
}

retry_build
