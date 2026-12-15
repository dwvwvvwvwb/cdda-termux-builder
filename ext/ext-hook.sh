#!/data/data/com.termux/files/usr/bin/bash
# Post-build hook for MacroDroid integration.
# Invoked by scripts/cdda-build.sh only when EXT_HOOK=true.
#   start               clear the previous result (delete event = build started)
#   success <apk_path>  copy APK to ~/storage/downloads and report its path
#   failure             report FAILURE
set -u

HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_DIR="$HOOK_DIR/../scripts"
source "$SCRIPT_DIR/cdda-common.sh"

SIGNAL_DIR="$HOME/storage/downloads"
SIGNAL="$SIGNAL_DIR/cdda_build_result.txt"

write_signal() {
    printf '%s\n' "$1" > "${SIGNAL}.tmp" && mv -f "${SIGNAL}.tmp" "$SIGNAL"
}

if [ ! -d "$SIGNAL_DIR" ]; then
    echo "$(get_txt "ext-hook: %s is unavailable; run 'termux-setup-storage' first" "$SIGNAL_DIR")" >&2
    exit 1
fi

case "${1:-}" in
    start)
        # Create first: some watchers/macros delete the file to confirm the
        # build started, and cannot delete a file that does not exist.
        : > "$SIGNAL"
        rm -f "$SIGNAL"
        ;;
    success)
        apk="${2:-}"
        if [ -z "$apk" ] || [ ! -f "$apk" ]; then
            echo "$(get_txt "ext-hook: success requires an existing APK path, got: '%s'" "$apk")" >&2
            write_signal "FAILURE"
            exit 1
        fi
        dest="$SIGNAL_DIR/$(basename "$apk")"
        if cp -f "$apk" "$dest"; then
            write_signal "$dest"
        else
            echo "$(get_txt "ext-hook: failed to copy %s to %s" "$apk" "$dest")" >&2
            write_signal "FAILURE"
            exit 1
        fi
        ;;
    failure)
        write_signal "FAILURE"
        ;;
    *)
        echo "$(get_txt "usage: %s {start|success <apk_path>|failure}" "$0")" >&2
        exit 2
        ;;
esac
