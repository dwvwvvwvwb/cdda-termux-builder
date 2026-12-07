#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PY=""
for c in python3 python; do
    if command -v "$c" >/dev/null 2>&1; then PY="$c"; break; fi
done

if [ -z "$PY" ]; then
    echo "Python is missing. It is a build dependency too (the shader step needs it," >&2
    echo "and ./cdda.sh setup installs it). Install it with:" >&2
    echo "  pkg install python" >&2
    exit 1
fi

exec "$PY" "$SCRIPT_DIR/i18n.py" "$@"