#!/data/data/com.termux/files/usr/bin/bash
SIGNAL="/sdcard/Download/cdda_build_result.txt"
case "$1" in
  success)
    dest="/sdcard/Download/$(basename "$2")"
    if cp -f "$2" "$dest"; then
      printf '%s\n' "$dest" > "${SIGNAL}.tmp" && mv "${SIGNAL}.tmp" "$SIGNAL"
    else
      printf 'FAILURE\n' > "${SIGNAL}.tmp" && mv "${SIGNAL}.tmp" "$SIGNAL"
    fi
    ;;
  failure)
    printf 'FAILURE\n' > "${SIGNAL}.tmp" && mv "${SIGNAL}.tmp" "$SIGNAL"
    ;;
esac

#run_ext_hook() {
#    local status="$1"; shift
#    local hook="$SCRIPT_DIR/hooks/cdda-ext-hook.sh"
#    [ -f "$hook" ] && bash "$hook" "$status" "$@" || true
#}

#rm /sdcard/Download/cdda_build_result.txt

#run_ext_hook failure "$build_log"

#run_ext_hook success "$apk_abs_path"
