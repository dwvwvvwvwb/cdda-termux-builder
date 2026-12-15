#!/usr/bin/env bash
# ==============================================================================
# setup-keychain-pass.sh
#
# Goal: enter your passphrase once per login, then SSH and pass(GPG) stay unlocked.
# Pure local tooling, no phone app or OpenPGP conversion required:
#   - keychain keeps ssh-agent / gpg-agent alive across terminal sessions
#   - pass encrypts the GitHub PAT with a GPG key; plaintext only appears on use
#
# Works on: Termux / Debian·Ubuntu / Arch / Fedora / Alpine / macOS
# Usage:    bash setup-keychain-pass.sh
# Idempotent: re-running does not duplicate .bashrc blocks or overwrite keys.
#
# Standalone-friendly: this file embeds zh_CN fallback translations and works
# when copied out of the repo. Inside the repo it prefers locales/<lang>.po.
# ==============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CDDA_LOCALES_DIR="${CDDA_LOCALES_DIR:-$SCRIPT_DIR/../locales}"
CDDA_LANG_CONF="${CDDA_LANG_CONF:-$HOME/.config/cdda-termux-builder/lang}"

# ------------------------------------------------------------------ i18n
builtin_po_zh() {
  cat <<'PO'
msgid "Store GitHub PAT now? Enter GitHub username, or press Enter to skip: "
msgstr "现在存入 GitHub PAT 吗？输入 GitHub 用户名后回车，直接回车跳过: "

msgid "Paste Personal Access Token (input hidden): "
msgstr "粘贴 Personal Access Token（输入不可见）: "

msgid "Now unlock once (only this time):\\n  source ~/.bashrc\\n  # prompts for SSH key passphrase, then GPG key passphrase\\n\\nVerify:\\n  ssh-add -L                 # public key listed => SSH agent works\\n  pass show Git/github.com   # token shown => pass + GPG works (first time asks GPG passphrase)\\n\\nNew terminals reuse it automatically; after reboot unlock once again.\\nUseful commands:\\n  keychain --clear           # drop keys from the agent (asks again next time)\\n  keychain -k mine           # stop the agent started by keychain\\n  gpgconf --kill gpg-agent   # lock the GPG key now"
msgstr ""
"现在做一次解锁（只需这一次）：\n"
"  source ~/.bashrc\n"
"  # 会依次提示 SSH 密钥 passphrase 和 GPG 密钥 passphrase\n"
"\n"
"验证：\n"
"  ssh-add -L                 # 看到公钥即 SSH 代理生效\n"
"  pass show Git/github.com   # 看到令牌即 pass + GPG 生效（首次需输 GPG 口令）\n"
"\n"
"之后每开新终端都自动复用，不再询问口令；重启后重新输一次即可。\n"
"常用命令：\n"
"  keychain --clear           # 清空代理中的密钥（下次重新输口令）\n"
"  keychain -k mine           # 停止 keychain 启动的 agent\n"
"  gpgconf --kill gpg-agent   # 立即锁定 GPG 密钥"

msgid "Environment: %s | HOME=%s | SHELL=%s"
msgstr "环境: %s | HOME=%s | SHELL=%s"

msgid "Step 1/6: Install dependencies"
msgstr "步骤 1/6：安装依赖"

msgid "Unknown package manager; install manually: keychain pass gnupg openssh git make"
msgstr "未知包管理器，请手动安装: keychain pass gnupg openssh git make"

msgid "Missing command: %s; install it and retry"
msgstr "缺少命令: %s，请手动安装后重试"

msgid "Step 2/6: Prepare SSH keys"
msgstr "步骤 2/6：准备 SSH 密钥"

msgid "No SSH key found; generating ed25519 (set a passphrase!)"
msgstr "未发现 SSH 密钥，现在生成 ed25519（务必设置 passphrase）"

msgid "SSH key already exists; skipping generation"
msgstr "已存在 SSH 密钥，跳过生成"

msgid "No usable private key under ~/.ssh"
msgstr "~/.ssh 下没有可用私钥"

msgid "SSH keys managed by keychain: %s"
msgstr "纳入 keychain 的 SSH 密钥: %s"

msgid "Step 3/6: Prepare GPG key and gpg-agent cache"
msgstr "步骤 3/6：准备 GPG 密钥与 gpg-agent 缓存"

msgid "No GPG key found; starting interactive creation (used by pass; remember the passphrase)"
msgstr "未发现 GPG 密钥，启动交互式创建（用于 pass 加密，请记住 passphrase）"

msgid "Still no GPG key id"
msgstr "仍未获取到 GPG key id"

msgid "Using GPG key id: %s"
msgstr "使用 GPG key id: %s"

msgid "Step 4/6: Configure pass and Git credential helper"
msgstr "步骤 4/6：配置 pass 与 Git 凭证助手"

msgid "pass already initialized; keeping existing password store"
msgstr "pass 已初始化，保留现有密码库"

msgid "Enabled pass git repository"
msgstr "已启用 pass git 版本库"

msgid "pass git init failed (ignorable)"
msgstr "pass git init 失败（可忽略）"

msgid "Git credential helper points to ~/.local/bin/git-credential-pass"
msgstr "Git 凭证助手已指向 ~/.local/bin/git-credential-pass"

msgid "GitHub credentials encrypted into pass: Git/github.com"
msgstr "GitHub 凭证已加密存入 pass: Git/github.com"

msgid "Skipped PAT entry. Later use: printf 'username=<user>\\\\npassword=<token>\\\\n' | pass insert --multiline Git/github.com"
msgstr "跳过 PAT 录入。之后可用：printf 'username=<用户>\\\\npassword=<令牌>\\\\n' | pass insert --multiline Git/github.com"

msgid "Step 5/6: Write ~/.bashrc (idempotent)"
msgstr "步骤 5/6：写入 ~/.bashrc（幂等）"

msgid "Current keychain lacks --agents; using default behavior (manages ssh/gpg)"
msgstr "当前 keychain 不支持 --agents，使用默认行为（同时管理 ssh/gpg）"

msgid "Wrote %s"
msgstr "已写入 %s"

msgid "Added ~/.bashrc loading to ~/.profile"
msgstr "已在 ~/.profile 中加载 ~/.bashrc"

msgid "Step 6/6: Verify"
msgstr "步骤 6/6：验证"

msgid "Keys in ssh-agent:"
msgstr "ssh-agent 中的密钥："

msgid "ssh-agent has no keys (unlock on first run below)"
msgstr "ssh-agent 暂无密钥（首次运行需在下方解锁）"

msgid "pass password store:"
msgstr "pass 密码库："

msgid "pass store is empty"
msgstr "pass 密码库为空"

msgid "Git credential helper: %s"
msgstr "Git 凭证助手：%s"

msgid "Done"
msgstr "完成"

PO
}

resolve_lang() {
  local want="${CDDA_LANG:-}"
  if [ -z "$want" ] && [ -f "$CDDA_LANG_CONF" ]; then
    want="$(tr -d '[:space:]' < "$CDDA_LANG_CONF")"
  fi
  if [ -z "$want" ] && command -v getprop >/dev/null 2>&1; then
    want="$(getprop persist.sys.locale 2>/dev/null)"
  fi
  [ -z "$want" ] && want="${LANG:-}"
  want="${want%%.*}"
  want="${want//-/_}"

  [ -z "$want" ] && { printf 'en'; return; }
  [ -f "$CDDA_LOCALES_DIR/$want.po" ] && { printf '%s' "$want"; return; }

  local base="${want%%_*}"
  [ "$base" = "en" ] && { printf 'en'; return; }
  if [ -d "$CDDA_LOCALES_DIR" ]; then
    local f
    for f in "$CDDA_LOCALES_DIR/$base"_*.po "$CDDA_LOCALES_DIR/$base.po"; do
      [ -f "$f" ] || continue
      basename "$f" .po
      return
    done
  fi
  [ "$base" = "zh" ] && { printf 'zh_CN'; return; }
  printf 'en'
}

CDDA_LANG="$(resolve_lang)"

get_txt() {
  local msgid="$1"
  shift
  local fmt=""
  local po_file="$CDDA_LOCALES_DIR/$CDDA_LANG.po"

  if [ "$CDDA_LANG" = "en" ]; then
    # shellcheck disable=SC2059
    fmt="$(printf '%b' "$msgid")"
  else
    local parser='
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
      }'
    if [ -f "$po_file" ]; then
      fmt="$(CDDA_MSGID="$msgid" awk "$parser" "$po_file")"
    elif [ "$CDDA_LANG" = "zh_CN" ]; then
      fmt="$(builtin_po_zh | CDDA_MSGID="$msgid" awk "$parser")"
    fi
    [ -z "$fmt" ] && fmt="$msgid"
  fi

  if [ $# -gt 0 ]; then
    # shellcheck disable=SC2059
    printf "$fmt" "$@"
  else
    printf '%s' "$fmt"
  fi
}

# ------------------------------------------------------------------ 日志函数
log()  { printf '\033[1;32m[+]\033[0m %s\n' "$(get_txt "$@")"; }
info() { printf '\033[1;36m[*]\033[0m %s\n' "$(get_txt "$@")"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$(get_txt "$@")"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$(get_txt "$@")" >&2; exit 1; }

MARK_BEGIN="# >>> keychain-pass-setup >>>"
MARK_END="# <<< keychain-pass-setup <<<"

# ------------------------------------------------------------------ 环境探测
IS_TERMUX=0
case "${PREFIX:-}" in */com.termux) IS_TERMUX=1 ;; esac
[ -d /data/data/com.termux ] && IS_TERMUX=1

if   [ "$IS_TERMUX" -eq 1 ]; then PM=termux
elif command -v apt-get   >/dev/null 2>&1; then PM=apt
elif command -v dnf       >/dev/null 2>&1; then PM=dnf
elif command -v pacman    >/dev/null 2>&1; then PM=pacman
elif command -v apk       >/dev/null 2>&1; then PM=apk
elif command -v brew      >/dev/null 2>&1; then PM=brew
else PM=unknown
fi

log "Environment: %s | HOME=%s | SHELL=%s" "$PM" "$HOME" "${SHELL:-unknown}"

# ------------------------------------------------------------------ 1. 依赖
install_deps() {
  log "Step 1/6: Install dependencies"
  case "$PM" in
    termux)
      pkg update -y
      pkg install -y keychain pass gnupg openssh git termux-api make
      ;;
    apt)
      sudo apt-get update -y
      sudo apt-get install -y keychain pass gnupg openssh-client git xclip xsel make
      ;;
    dnf)
      sudo dnf install -y keychain pass gnupg2 openssh-clients git xclip make
      ;;
    pacman)
      sudo pacman -S --noconfirm keychain pass gnupg openssh git xclip make
      ;;
    apk)
      sudo apk add keychain pass gnupg openssh-client git xclip make
      ;;
    brew)
      brew install keychain pass gnupg git
      ;;
    *)
      warn "Unknown package manager; install manually: keychain pass gnupg openssh git make"
      ;;
  esac
  for c in git gpg pass keychain ssh-keygen; do
    command -v "$c" >/dev/null 2>&1 || die "Missing command: %s; install it and retry" "$c"
  done
}

# ------------------------------------------------------------------ 2. SSH 密钥
setup_ssh() {
  log "Step 2/6: Prepare SSH keys"
  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"

  if [ ! -f "$HOME/.ssh/id_ed25519" ] && [ ! -f "$HOME/.ssh/id_rsa" ]; then
    info "No SSH key found; generating ed25519 (set a passphrase!)"
    ssh-keygen -t ed25519 -a 100 -f "$HOME/.ssh/id_ed25519" \
      -C "${USER:-user}@$(hostname 2>/dev/null || echo localhost)"
  else
    info "SSH key already exists; skipping generation"
  fi

  SSH_KEYS=()
  for f in id_ed25519 id_rsa; do
    [ -f "$HOME/.ssh/$f" ] && SSH_KEYS+=("$f")
  done
  [ "${#SSH_KEYS[@]}" -gt 0 ] || die "No usable private key under ~/.ssh"
  info "SSH keys managed by keychain: %s" "${SSH_KEYS[*]}"
}

# ------------------------------------------------------------------ 3. GPG 密钥 + agent
setup_gpg() {
  log "Step 3/6: Prepare GPG key and gpg-agent cache"
  mkdir -p "$HOME/.gnupg" && chmod 700 "$HOME/.gnupg"

  # keychain needs long key ids to recognize GPG keys
  grep -q '^keyid-format LONG' "$HOME/.gnupg/gpg.conf" 2>/dev/null \
    || echo 'keyid-format LONG' >> "$HOME/.gnupg/gpg.conf"

  # 24h cache / 7d max: unlock once, then no more prompts
  cat > "$HOME/.gnupg/gpg-agent.conf" <<'EOF'
default-cache-ttl 86400
max-cache-ttl 604800
EOF
  gpgconf --kill gpg-agent >/dev/null 2>&1 || true

  GPG_ID=$(gpg --list-secret-keys --with-colons 2>/dev/null \
    | awk -F: '$1=="sec" && !seen {print $5; seen=1}')

  if [ -z "$GPG_ID" ]; then
    info "No GPG key found; starting interactive creation (used by pass; remember the passphrase)"
    gpg --full-generate-key
    GPG_ID=$(gpg --list-secret-keys --with-colons 2>/dev/null \
      | awk -F: '$1=="sec" && !seen {print $5; seen=1}')
  fi
  [ -n "$GPG_ID" ] || die "Still no GPG key id"

  info "Using GPG key id: %s" "$GPG_ID"
}

# ------------------------------------------------------------------ 4. pass + Git 凭证
setup_pass() {
  log "Step 4/6: Configure pass and Git credential helper"

  # Initialize pass if needed; keep existing entries otherwise
  if [ -f "$HOME/.password-store/.gpg-id" ]; then
    info "pass already initialized; keeping existing password store"
  else
    pass init "$GPG_ID"
  fi

  # Optional pass git repo (handy for multi-device sync)
  if [ ! -d "$HOME/.password-store/.git" ]; then
    pass git init >/dev/null 2>&1 && info "Enabled pass git repository" || warn "pass git init failed (ignorable)"
  fi

  # Self-contained Git credential helper: reads username/password from pass Git/<host>
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/git-credential-pass" <<'HELPER'
#!/usr/bin/env bash
# Read credentials from pass entry Git/<host>; format:
#   username=<user>
#   password=<Personal Access Token>
[ "${1:-}" = "get" ] || exit 0
host=""
while IFS='=' read -r k v; do
  [ "$k" = "host" ] && host="$v"
done
[ -n "$host" ] || exit 0
content=$(pass show "Git/$host" 2>/dev/null) || exit 0
printf '%s\n' "$content" | awk -F= '
  /^username=/ {u=substr($0,index($0,"=")+1)}
  /^password=/ {p=substr($0,index($0,"=")+1)}
  END {
    if (p == "") exit 1
    if (u != "") print "username=" u
    print "password=" p
  }'
HELPER
  chmod +x "$HOME/.local/bin/git-credential-pass"
  git config --global credential.helper "$HOME/.local/bin/git-credential-pass"
  info "Git credential helper points to ~/.local/bin/git-credential-pass"

  # Optional: interactively store GitHub PAT
  printf '\n'
  read -r -p "$(get_txt "Store GitHub PAT now? Enter GitHub username, or press Enter to skip: ")" ghuser
  if [ -n "$ghuser" ]; then
    read -r -s -p "$(get_txt "Paste Personal Access Token (input hidden): ")" token; printf '\n'
    if [ -n "$token" ]; then
      printf 'username=%s\npassword=%s\n' "$ghuser" "$token" \
        | pass insert --multiline --force "Git/github.com" >/dev/null
      git config --global credential.https://github.com.username "$ghuser"
      info "GitHub credentials encrypted into pass: Git/github.com"
    fi
  else
    info "Skipped PAT entry. Later use: printf 'username=<user>\\npassword=<token>\\n' | pass insert --multiline Git/github.com"
  fi
}

# ------------------------------------------------------------------ 5. .bashrc
write_bashrc() {
  log "Step 5/6: Write ~/.bashrc (idempotent)"

  # Detect whether keychain supports --agents (removed in newer builds)
  AGENTS_OPT=""
  if keychain --help 2>&1 | grep -q -- '--agents'; then
    AGENTS_OPT="--agents ssh,gpg"
  else
    info "Current keychain lacks --agents; using default behavior (manages ssh/gpg)"
  fi

  # macOS can inherit existing passphrases from the system keychain
  INHERIT_OPT=""
  if [ "$PM" = "brew" ]; then INHERIT_OPT="--inherit any"; fi

  RC="$HOME/.bashrc"
  [ -f "$RC" ] || touch "$RC"

  # Remove old managed block first
  awk -v b="$MARK_BEGIN" -v e="$MARK_END" '
    $0 == b {skip=1}
    !skip {print}
    $0 == e {skip=0}
  ' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"

  KEYLIST="${SSH_KEYS[*]} $GPG_ID"

  cat >> "$RC" <<EOF

$MARK_BEGIN
# keychain: type passphrase once per boot, then all terminals reuse the agents
if [ -z "\${SSH_AUTH_SOCK:-}" ] || [ ! -S "\${SSH_AUTH_SOCK:-}" ]; then
  eval "\$(keychain --quiet --eval $AGENTS_OPT $INHERIT_OPT $KEYLIST)"
fi
$MARK_END
EOF

  info "Wrote %s" "$RC"
  # Make login shells load it too (if ~/.profile exists)
  if [ -f "$HOME/.profile" ] && ! grep -qF "$MARK_BEGIN" "$HOME/.profile"; then
    printf '\n# Load ~/.bashrc for login shells too\n[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"\n' >> "$HOME/.profile"
    info "Added ~/.bashrc loading to ~/.profile"
  fi
}

# ------------------------------------------------------------------ 6. 验证
verify() {
  log "Step 6/6: Verify"
  info "Keys in ssh-agent:"
  ssh-add -l 2>/dev/null || warn "ssh-agent has no keys (unlock on first run below)"
  info "pass password store:"
  pass ls 2>/dev/null | head -n 5 || warn "pass store is empty"
  info "Git credential helper: %s" "$(git config --global --get credential.helper)"
}

# ------------------------------------------------------------------ 主流程
install_deps
setup_ssh
setup_gpg
setup_pass
write_bashrc
verify

log "Done"

get_txt "Now unlock once (only this time):\n  source ~/.bashrc\n  # prompts for SSH key passphrase, then GPG key passphrase\n\nVerify:\n  ssh-add -L                 # public key listed => SSH agent works\n  pass show Git/github.com   # token shown => pass + GPG works (first time asks GPG passphrase)\n\nNew terminals reuse it automatically; after reboot unlock once again.\nUseful commands:\n  keychain --clear           # drop keys from the agent (asks again next time)\n  keychain -k mine           # stop the agent started by keychain\n  gpgconf --kill gpg-agent   # lock the GPG key now"
printf '\n'
