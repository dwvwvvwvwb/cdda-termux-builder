#!/data/data/com.termux/files/usr/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/cdda-common.sh"

HELP_EN='Usage: ./cdda.sh [command] [options]

Commands:
  setup [--yes]              Install system dependencies, NDK, and SDK.
  config [--yes] [tag]       Configure project (tag can be "latest" or a specific tag).
  build [--clean] [--yes]    Build APK (--clean cleans before build).
  patch [--yes] [tag]        Patch built APK with official libmain.so + libc++_shared.so.
  all [--yes] [tag] [--patch] Run setup, config, build (--patch: also patch).
  clean                      Only clean build artifacts.
  lang [zh_CN|en]            Set or show the UI language.
  help                       Show this help.

Options:
  --ndk r28b|r29|r30         NDK choice. r28b (default) is the version CDDA
                             targets; r30 is the current lzhiyong build (clang
                             21, Android-only); r29 was deleted upstream, so it
                             needs CDDA_NDK_TARBALL or CDDA_NDK_URL.

Environment:
  WORK_DIR        Source directory (default: ~/Cataclysm-DDA)
  BUILD_VARIANT   release or debug (default: release)
  NOTIFY          true/false (default: true)
  CDDA_NDK        NDK choice, same as --ndk (default: r28b)
  CDDA_NDK_TARBALL  Local NDK archive to use instead of downloading
  CDDA_NDK_URL    Mirror URL for the NDK archive
  CDDA_NDK_SHA256 Checksum for that archive (empty = skip verification)
  CDDA_LANG       UI language: en/zh_CN (default: auto-detect)
  GITHUB_TOKEN    Optional GitHub Personal Access Token
  LIBS_REPO       Repo holding extracted official libs (default: dwvwvvwvwb/cdda-termux-builder)

Examples:
  ./cdda.sh all --yes latest
  ./cdda.sh all --yes latest --ndk r30
  ./cdda.sh all --yes latest --patch
  ./cdda.sh patch --yes
  ./cdda.sh config --yes cdda-experimental-2026-03-24-2310
  ./cdda.sh build --clean
  ./cdda.sh clean
  ./cdda.sh lang zh_CN'

show_help() {
    printf '%s\n' "$(get_txt "$HELP_EN")"
}

YES_FLAG=""
PATCH_FLAG=false
ARGS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y)
            YES_FLAG="--yes"
            shift
            ;;
        --patch)
            # all is build-only by default; the lib swap is opt-in (see below)
            PATCH_FLAG=true
            shift
            ;;
        --ndk)
            if [ $# -ge 2 ]; then
                export CDDA_NDK="$2"
                shift 2
            else
                log_error "Missing value for --ndk (expected: r28b, r29, r30)"
                exit 1
            fi
            ;;
        *)
            ARGS+=("$1")
            shift
            ;;
    esac
done
set -- "${ARGS[@]}"

case "$1" in
    setup)
        shift
        "$SCRIPT_DIR/cdda-setup.sh" $YES_FLAG "$@"
        ;;
    config)
        shift
        "$SCRIPT_DIR/cdda-config.sh" $YES_FLAG "$@"
        ;;
    build)
        shift
        "$SCRIPT_DIR/cdda-build.sh" "$@" $YES_FLAG
        ;;
    patch)
        shift
        "$SCRIPT_DIR/cdda-patch.sh" $YES_FLAG "$@"
        ;;
    all)
        shift
        "$SCRIPT_DIR/cdda-setup.sh" $YES_FLAG
        "$SCRIPT_DIR/cdda-config.sh" $YES_FLAG "$@"
        "$SCRIPT_DIR/cdda-build.sh" $YES_FLAG
        # cdda-patch.sh is no longer part of the normal pipeline: what it worked
        # around is fixed in the build. It is kept for the next case where
        # swapping libmain.so / libc++_shared.so is a useful stopgap, so it runs
        # only when asked for.
        if [ "$PATCH_FLAG" = true ]; then
            "$SCRIPT_DIR/cdda-patch.sh" $YES_FLAG "$@"
        fi
        ;;
    clean)
        shift
        "$SCRIPT_DIR/cdda-build.sh" --clean-only
        ;;
    lang)
        shift
        case "${1:-}" in
            "")
                log_info "Current: %s" "$CDDA_LANG"
                log_info "Available:"
                for f in "$CDDA_LOCALES_DIR"/*.po; do
                    [ -f "$f" ] || continue
                    echo "  $(basename "$f" .po)"
                done
                log_info "  en  (built-in, no .po needed)"
                ;;
            *)
                if [ "$1" = "en" ] || [ -f "$CDDA_LOCALES_DIR/$1.po" ]; then
                    mkdir -p "$(dirname "$CDDA_LANG_CONF")"
                    echo "$1" > "$CDDA_LANG_CONF"
                    log_info "Language set to %s" "$1"
                else
                    log_error "Language '%s' not available." "$1"
                    log_info "Run '%s lang' to list available languages." "$0"
                    exit 1
                fi
                ;;
        esac
        ;;
    help|--help|-h)
        show_help
        ;;
    *)
        show_help
        exit 1
        ;;
esac