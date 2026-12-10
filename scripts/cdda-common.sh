#!/data/data/com.termux/files/usr/bin/bash

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

: "${SCRIPT_DIR:?SCRIPT_DIR must be set before sourcing cdda-common.sh}"
CDDA_LOCALES_DIR="${CDDA_LOCALES_DIR:-$SCRIPT_DIR/../locales}"
CDDA_LANG_CONF="${CDDA_LANG_CONF:-$HOME/.config/cdda-termux-builder/lang}"

# Normalize any language tag to an existing .po basename, or "en".
normalize_lang() {
    local want="$1"
    want="${want%%.*}"      # zh_CN.UTF-8 -> zh_CN
    want="${want//-/_}"     # zh-CN -> zh_CN

    [ -z "$want" ] && { printf 'en'; return; }

    # 1. Exact match
    if [ -f "$CDDA_LOCALES_DIR/$want.po" ]; then
        printf '%s' "$want"
        return
    fi

    # 2. English is the source language; return en directly (no en_*.po)
    local base="${want%%_*}"
    [ "$base" = "en" ] && { printf 'en'; return; }

    # 3. Primary-language match: zh_TW -> first zh_*.po
    local f first=""
    for f in "$CDDA_LOCALES_DIR/$base"_*.po "$CDDA_LOCALES_DIR/$base.po"; do
        [ -f "$f" ] || continue
        first="$(basename "$f" .po)"
        break
    done
    if [ -n "$first" ]; then
        printf '%s' "$first"
        return
    fi

    # 4. Nothing found -> en
    printf 'en'
}

# Decision Chain
CDDA_LANG="${CDDA_LANG:-}"

if [ -z "$CDDA_LANG" ] && [ -f "$CDDA_LANG_CONF" ]; then
    CDDA_LANG="$(tr -d '[:space:]' < "$CDDA_LANG_CONF")"
fi

if [ -z "$CDDA_LANG" ] && command -v getprop &>/dev/null; then
    CDDA_LANG="$(getprop persist.sys.locale 2>/dev/null)"
fi

[ -z "$CDDA_LANG" ] && CDDA_LANG="${LANG:-}"

CDDA_LANG="$(normalize_lang "$CDDA_LANG")"

# Termux/Bionic has no zh_CN locale and gettext is a no-op there;
# the hand-written .po parser is a necessary workaround. Do not "optimize" to gettext.
get_txt() {
    local msgid="$1"
    shift
    local po_file="$CDDA_LOCALES_DIR/${CDDA_LANG}.po"
    local result=""

    if [ "$CDDA_LANG" = "en" ] || [ ! -f "$po_file" ]; then
        result="$msgid"
    else
        result=$(CDDA_MSGID="$msgid" awk '
            BEGIN { RS = ""; FS = "\n"; target = ENVIRON["CDDA_MSGID"] }
            function unescape(s,   out,i,n,c,c2) {
                out = ""; n = length(s)
                for (i = 1; i <= n; i++) {
                    c = substr(s, i, 1)
                    if (c == "\\" && i < n) {
                        i++; c2 = substr(s, i, 1)
                        if      (c2 == "n")  out = out "\n"
                        else if (c2 == "t")  out = out "\t"
                        else if (c2 == "\"") out = out "\""
                        else if (c2 == "\\") out = out "\\"
                        else                 out = out c2
                    } else out = out c
                }
                return out
            }
            function unquote(s) { sub(/^"/, "", s); sub(/"$/, "", s); return s }
            {
                id = ""; str = ""; mode = 0
                for (i = 1; i <= NF; i++) {
                    line = $i
                    if (line ~ /^msgid /)       { mode = 1; id  = unquote(substr(line, 7)) }
                    else if (line ~ /^msgstr /) { mode = 2; str = unquote(substr(line, 8)) }
                    else if (line ~ /^"/) {
                        if      (mode == 1) id  = id  unquote(line)
                        else if (mode == 2) str = str unquote(line)
                    }
                }
                if (unescape(id) == target) { print unescape(str); exit }
            }
        ' "$po_file")
        [ -z "$result" ] && result="$msgid"
    fi

    if [ $# -gt 0 ]; then
        # shellcheck disable=SC2059
        printf "$result" "$@"
    else
        printf '%s' "$result"
    fi
}

TXT_INFO="$(get_txt "Info")"
TXT_WARN="$(get_txt "Warning")"
TXT_ERROR="$(get_txt "Error")"
TXT_STEP="$(get_txt "Step")"

log_info()  { _log "${GREEN}[${TXT_INFO}]${NC}"   "$@"; }
log_warn()  { _log "${YELLOW}[${TXT_WARN}]${NC}"  "$@"; }
log_error() { _log "${RED}[${TXT_ERROR}]${NC}"    "$@"; }
log_step()  { _log "${BLUE}[${TXT_STEP}]${NC}"    "$@"; }

_log() {
    local _prefix="$1"; shift
    local _msgid="$1";  shift
    local _txt
    _txt="$(get_txt "$_msgid")"
    if [ $# -gt 0 ]; then
        # shellcheck disable=SC2059
        _txt="$(printf "$_txt" "$@")"
    fi
    echo -e "${_prefix} ${_txt}"
}

# Pull a token out of `pass show` output. Two layouts are understood:
#   1. the plain pass one: the secret on the first line, metadata below
#   2. "key=value" pairs, e.g. username=... / password=..., in any order
# Anything that looks like "key=value" is never taken as the secret itself.
pass_show_token() {
    local entry="$1" out tok

    out="$(pass show "$entry" 2>/dev/null)" || return 1
    [ -n "$out" ] || return 1

    tok="$(printf '%s\n' "$out" \
        | sed -n 's/^[[:space:]]*password[[:space:]]*=[[:space:]]*//p' \
        | head -n1 | tr -d '[:space:]')"

    if [ -z "$tok" ]; then
        tok="$(printf '%s\n' "$out" \
            | awk 'NF && $0 !~ /^[[:space:]]*[A-Za-z0-9_.-]+[[:space:]]*=/ {print; exit}' \
            | tr -d '[:space:]')"
    fi

    [ -n "$tok" ] || return 1
    printf '%s' "$tok"
}

# Pass entries tried in order when GITHUB_TOKEN_PASS_ENTRY is unset:
#   github_token    - this project's own convention
#   Git/github.com  - where setup-keychain-pass.sh (and the git-credential-pass
#                     helper it installs) stores GitHub credentials
PASS_TOKEN_ENTRY_DEFAULTS="github_token Git/github.com"

# Resolve GITHUB_TOKEN: explicit env var wins; otherwise try `pass`.
# GITHUB_TOKEN_PASS_ENTRY may list several entry names, whitespace-separated;
# the first one that yields a token wins.
# Silent no-op when pass is missing, no entry exists, or decryption is cancelled.
resolve_github_token() {
    [ -n "${GITHUB_TOKEN:-}" ] && return 0
    command -v pass &>/dev/null || return 0
    local entries entry tok=""
    entries="${GITHUB_TOKEN_PASS_ENTRY:-$PASS_TOKEN_ENTRY_DEFAULTS}"
    for entry in $entries; do
        tok="$(pass_show_token "$entry" || true)"
        if [ -n "$tok" ]; then
            GITHUB_TOKEN="$tok"
            log_info "Loaded GITHUB_TOKEN from pass entry '%s'" "$entry"
            return 0
        fi
    done
    return 0
}

# Probe GitHub SSH for a repo slug. BatchMode=yes so it never blocks on a
# passphrase prompt; callers wanting SSH should ssh-add their key first.
github_ssh_usable() {
    local slug="${1:-CleverRaven/Cataclysm-DDA}"
    command -v ssh &>/dev/null || return 1
    command -v git &>/dev/null || return 1
    GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new" \
        git ls-remote "git@github.com:${slug}.git" HEAD >/dev/null 2>&1
}

ANDROID_HOME="${ANDROID_HOME:-$HOME/android-sdk}"

# ---------------------------------------------------------------------------
# NDK selection
#
#   r28b (default) - self-built aarch64 NDK (clang 19). This is the version
#                    CDDA is developed and tested against, so upstream bug
#                    reports stay credible.
#   r30            - lzhiyong's current aarch64 NDK (clang 21), the only build
#                    still published upstream. Builds noticeably faster on some
#                    heavy TUs. Its host tools link dynamically against bionic
#                    (/system/bin/linker64), so they run on Android/Termux only.
#   r29            - lzhiyong's previous aarch64 NDK (clang 21). Upstream
#                    deleted the asset when r30 shipped, so there is no default
#                    URL: supply it with CDDA_NDK_TARBALL=/path/to.tar.xz or
#                    CDDA_NDK_URL=<mirror>.
#
# Any choice can be overridden with CDDA_NDK_TARBALL (local archive),
# CDDA_NDK_URL (mirror) and CDDA_NDK_SHA256 (empty string disables the check).
#
# Pick one with `--ndk <choice>` on the command line or CDDA_NDK=<choice> in
# the environment. The per-command option parsers do not need to handle it:
# the scan below runs before they do.
# ---------------------------------------------------------------------------
CDDA_NDK="${CDDA_NDK:-r28b}"

_ndk_prev=""
for _ndk_arg in "$@"; do
    [ "$_ndk_prev" = "--ndk" ] && CDDA_NDK="$_ndk_arg"
    _ndk_prev="$_ndk_arg"
done
unset _ndk_prev _ndk_arg

# Keep an explicit ANDROID_NDK_HOME even when set_ndk runs more than once.
_NDK_HOME_OVERRIDE="${ANDROID_NDK_HOME:-}"

# set_ndk <choice> fills NDK_VERSION, NDK_PKG_DIRNAME, NDK_URL, NDK_SHA256 and
# ANDROID_NDK_HOME. NDK install location under the SDK: $ANDROID_HOME/ndk/<ver>;
# local.properties omits ndk.dir and Gradle resolves it via override_ndkVersion.
set_ndk() {
    case "$1" in
        r28b|28|mine)
            CDDA_NDK="r28b"
            NDK_VERSION="28.1.13356709"
            NDK_PKG_DIRNAME="android-ndk-r28b-aarch64"
            NDK_URL="https://github.com/dwvwvvwvwb/android-ndk-aarch64/releases/download/r28b-aarch64.2/android-ndk-r28b-aarch64.tar.xz"
            NDK_SHA256="f712e37b2c4b3ef26eda2eb8e5060ed30b5a23b3180301da4af4ef4f66169ff2"
            ;;
        r30|30)
            CDDA_NDK="r30"
            NDK_VERSION="30.0.16248370"
            NDK_PKG_DIRNAME="android-ndk-r30"
            NDK_URL="https://github.com/lzhiyong/termux-ndk/releases/download/android-ndk/android-ndk-r30-aarch64.tar.xz"
            NDK_SHA256="b72c72f94583c5b4e717c82b383fe9daae60fd9fa76f50cc4e51ccc1c2d4c336"
            ;;
        r29|29|lzy|lzhiyong)
            CDDA_NDK="r29"
            NDK_VERSION="29.0.14206865"
            NDK_PKG_DIRNAME="android-ndk-r29"
            # Upstream deleted this asset when it published r30; the old URL
            # only 404s. Set CDDA_NDK_TARBALL or CDDA_NDK_URL to provide it.
            NDK_URL=""
            NDK_SHA256="02e10e4ddfe8deaeb0bd0cf29d04c981ed5bc8a5d6b560ebb9e7661f472d684b"
            ;;
        *)
            log_error "Unknown NDK choice: %s (valid: r28b, r29, r30)" "$1"
            return 1
            ;;
    esac

    # Explicit caller overrides win over the built-in defaults. Use ${VAR+x}
    # so that CDDA_NDK_SHA256= (empty) really means "skip the checksum".
    if [ "${CDDA_NDK_URL+x}" = x ]; then NDK_URL="$CDDA_NDK_URL"; fi
    if [ "${CDDA_NDK_SHA256+x}" = x ]; then NDK_SHA256="$CDDA_NDK_SHA256"; fi
    NDK_LOCAL_TARBALL="${CDDA_NDK_TARBALL:-}"
    # Make a relative path absolute now, before any subcommand changes cwd.
    if [ -n "$NDK_LOCAL_TARBALL" ]; then
        case "$NDK_LOCAL_TARBALL" in
            /*) ;;
            *) NDK_LOCAL_TARBALL="$PWD/$NDK_LOCAL_TARBALL" ;;
        esac
    fi

    if [ -n "$_NDK_HOME_OVERRIDE" ]; then
        ANDROID_NDK_HOME="$_NDK_HOME_OVERRIDE"
    else
        ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$NDK_VERSION"
    fi
    return 0
}

set_ndk "$CDDA_NDK" || exit 1

BUILD_LOGS_DIR="${BUILD_LOGS_DIR:-$HOME/.cdda_build_logs}"
mkdir -p "$BUILD_LOGS_DIR"

clean_old_logs() {
    find "$BUILD_LOGS_DIR" -name "build_android_*.log" -type f -mtime +30 -delete 2>/dev/null || true
}

retry_command() {
    local max_retries=3
    local retry=0
    local cmd="$1"
    shift
    while [ $retry -lt $max_retries ]; do
        if eval "$cmd" "$@"; then
            return 0
        else
            retry=$((retry + 1))
            if [ $retry -lt $max_retries ]; then
                log_warn "Command failed, retrying %s/%s ..." "$retry" "$max_retries"
                sleep 3
            fi
        fi
    done
    return 1
}

download_with_retry() {
    local url="$1"
    local output="$2"
    local max_retries=3
    local retry=0
    while [ $retry -lt $max_retries ]; do
        if curl -L -C - --retry 3 -o "$output" "$url"; then
            return 0
        else
            retry=$((retry + 1))
            log_warn "Download failed, retrying %s/%s ..." "$retry" "$max_retries"
            sleep 3
        fi
    done
    return 1
}

verify_checksum_and_retry() {
    local file="$1"
    local expected_sha256="$2"
    local url="$3"
    local max_retries=3
    local retry=0

    while [ $retry -lt $max_retries ]; do
        if [ ! -f "$file" ]; then
            log_info "File does not exist, downloading..."
            if ! download_with_retry "$url" "$file"; then
                log_warn "Download failed, retry %s/%s" "$((retry+1))" "$max_retries"
                retry=$((retry + 1))
                continue
            fi
        fi

        log_info "Verifying SHA256..."
        echo "$expected_sha256  $file" | sha256sum -c -
        if [ $? -eq 0 ]; then
            return 0
        else
            log_warn "SHA256 mismatch, deleting corrupted file..."
            rm -f "$file"
            retry=$((retry + 1))
            if [ $retry -lt $max_retries ]; then
                log_info "Re-downloading (%s/%s)..." "$retry" "$max_retries"
            fi
        fi
    done
    return 1
}

# Read the NDK's own Pkg.Revision (e.g. 28.1.13356709)
ndk_revision() {
    local ndk_dir="$1"
    [ -f "$ndk_dir/source.properties" ] || return 1
    sed -n 's/^Pkg\.Revision[[:space:]]*=[[:space:]]*//p' "$ndk_dir/source.properties" \
        | head -n1 | tr -d '[:space:]'
}

fix_ndk_clangpp() {
    local ndk_bin="$1"
    local clangpp="$ndk_bin/clang++"
    if [ -d "$ndk_bin" ]; then
        if [ ! -x "$clangpp" ] || [ ! -s "$clangpp" ]; then
            rm -f "$clangpp"
            ln -s clang "$clangpp"
            log_info "Fixed %s" "$clangpp"
        fi
        chmod +x "$ndk_bin"/*
    fi
}

check_disk_space() {
    local required_mb="${1:-15360}"
    local yes_mode="${2:-false}"
    local available_kb=$(df -k "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')
    if [ -z "$available_kb" ]; then
        log_warn "Cannot determine disk space, skipping check"
        return 0
    fi
    local available_mb=$((available_kb / 1024))
    if [ "$available_mb" -lt "$required_mb" ]; then
        log_warn "Available space %sMB is less than recommended %sMB" "$available_mb" "$required_mb"
        if [ "$yes_mode" = false ]; then
            set +e
            read -p "$(get_txt "Continue anyway?") (y/N) " answer
            local read_ret=$?
            set -e
            if [ $read_ret -ne 0 ]; then
                log_error "Input read failed, exiting"
                exit 1
            fi
            if [[ ! "$answer" =~ ^[Yy]$ ]]; then
                exit 1
            fi
        fi
    fi
}

find_build_tools_version() {
    local build_tools_dir="$ANDROID_HOME/build-tools"
    if [ ! -d "$build_tools_dir" ]; then
        log_error "SDK build-tools directory does not exist: %s" "$build_tools_dir"
        return 1
    fi
    local versions=()
    for d in "$build_tools_dir"/*/; do
        if [ -f "${d}aapt2" ]; then
            versions+=("$(basename "$d")")
        fi
    done
    if [ ${#versions[@]} -eq 0 ]; then
        log_error "No build-tools directory containing aapt2 found"
        return 1
    fi
    printf "%s\n" "${versions[@]}" | sort -V | tail -1
}

find_platform_version() {
    local platforms_dir="$ANDROID_HOME/platforms"
    if [ ! -d "$platforms_dir" ]; then
        log_error "SDK platforms directory does not exist: %s" "$platforms_dir"
        return 1
    fi
    local versions=()
    for d in "$platforms_dir"/android-*/; do
        if [ -f "${d}android.jar" ]; then
            versions+=("$(basename "$d" | sed 's/android-//')")
        fi
    done
    if [ ${#versions[@]} -eq 0 ]; then
        log_error "No valid platform directory found"
        return 1
    fi
    printf "%s\n" "${versions[@]}" | sort -n | tail -1
}

# Setup symlinks for cmake and ninja required by SDK
setup_cmake_ninja_symlinks() {
    local sdk_cmake_dir="$ANDROID_HOME/cmake"
    local target_version="3.22.1"          # version expected by CDDA build scripts
    local target_bin_dir="$sdk_cmake_dir/$target_version/bin"

    # Check if cmake and ninja are available in Termux
    if ! command -v cmake &>/dev/null; then
        log_error "cmake is not installed, please run: pkg install cmake"
        return 1
    fi
    if ! command -v ninja &>/dev/null; then
        log_error "ninja is not installed, please run: pkg install ninja"
        return 1
    fi

    mkdir -p "$target_bin_dir"

    # Create symbolic links (overwrite if exist)
    ln -sf "$(command -v cmake)" "$target_bin_dir/cmake"
    ln -sf "$(command -v ninja)" "$target_bin_dir/ninja"

    log_info "Created cmake/ninja symlinks for SDK at: %s" "$target_bin_dir"
}

# Send a Termux:API notification. No-op if termux-notification is missing.
# Usage: send_notification <title> <content> [file_to_share]
send_notification() {
    local title content
    title="$(get_txt "$1")"
    content="$(get_txt "$2")"
    local file_path="${3:-}"
    if [ "${NOTIFY:-true}" = "true" ] && command -v termux-notification &>/dev/null; then
        if [ -n "$file_path" ] && [ -f "$file_path" ] && command -v termux-share &>/dev/null; then
            local safe_path
            safe_path=$(echo "$file_path" | sed 's/"/\\"/g')
            termux-notification --title "$title" --content "$content" --priority high \
                --action "termux-share \"$safe_path\""
        else
            termux-notification --title "$title" --content "$content" --priority high
        fi
    fi
}
