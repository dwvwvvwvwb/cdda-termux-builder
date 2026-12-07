#!/usr/bin/env bash
# ==============================================================================
# setup-keychain-pass.sh
#
# 目标：开机/登录后只输一次口令，之后 SSH 与 pass(GPG) 全部免输。
# 纯本地原生方案，不依赖任何手机 App 或 OpenPGP 格式转换：
#   - keychain 负责守护 ssh-agent / gpg-agent，跨终端会话复用已解锁的密钥
#   - pass 用 GPG 密钥加密 GitHub PAT，明文只在取用瞬间出现
#
# 适用：Termux / Debian·Ubuntu / Arch / Fedora / Alpine / macOS
# 用法：bash setup-keychain-pass.sh
# 幂等：重复运行不会重复写入 .bashrc，也不会覆盖已有密钥
# ==============================================================================
set -uo pipefail

# ------------------------------------------------------------------ 日志函数
log()  { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
info() { printf '\033[1;36m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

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

log "环境: $PM | HOME=$HOME | SHELL=${SHELL:-unknown}"

# ------------------------------------------------------------------ 1. 依赖
install_deps() {
  log "步骤 1/6：安装依赖"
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
      warn "未知包管理器，请手动安装: keychain pass gnupg openssh git make"
      ;;
  esac
  for c in git gpg pass keychain ssh-keygen; do
    command -v "$c" >/dev/null 2>&1 || die "缺少命令: $c，请手动安装后重试"
  done
}

# ------------------------------------------------------------------ 2. SSH 密钥
setup_ssh() {
  log "步骤 2/6：准备 SSH 密钥"
  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"

  if [ ! -f "$HOME/.ssh/id_ed25519" ] && [ ! -f "$HOME/.ssh/id_rsa" ]; then
    info "未发现 SSH 密钥，现在生成 ed25519（务必设置 passphrase）"
    ssh-keygen -t ed25519 -a 100 -f "$HOME/.ssh/id_ed25519" \
      -C "${USER:-user}@$(hostname 2>/dev/null || echo localhost)"
  else
    info "已存在 SSH 密钥，跳过生成"
  fi

  SSH_KEYS=()
  for f in id_ed25519 id_rsa; do
    [ -f "$HOME/.ssh/$f" ] && SSH_KEYS+=("$f")
  done
  [ "${#SSH_KEYS[@]}" -gt 0 ] || die "~/.ssh 下没有可用私钥"
  info "纳入 keychain 的 SSH 密钥: ${SSH_KEYS[*]}"
}

# ------------------------------------------------------------------ 3. GPG 密钥 + agent
setup_gpg() {
  log "步骤 3/6：准备 GPG 密钥与 gpg-agent 缓存"
  mkdir -p "$HOME/.gnupg" && chmod 700 "$HOME/.gnupg"

  # keychain 需要长格式 key id 才能识别 GPG 密钥
  grep -q '^keyid-format LONG' "$HOME/.gnupg/gpg.conf" 2>/dev/null \
    || echo 'keyid-format LONG' >> "$HOME/.gnupg/gpg.conf"

  # 缓存 24 小时 / 最长 7 天：一次解锁，之后不再问
  cat > "$HOME/.gnupg/gpg-agent.conf" <<'EOF'
default-cache-ttl 86400
max-cache-ttl 604800
EOF
  gpgconf --kill gpg-agent >/dev/null 2>&1 || true

  GPG_ID=$(gpg --list-secret-keys --with-colons 2>/dev/null \
    | awk -F: '$1=="sec" && !seen {print $5; seen=1}')

  if [ -z "$GPG_ID" ]; then
    info "未发现 GPG 密钥，启动交互式创建（用于 pass 加密，请记住 passphrase）"
    gpg --full-generate-key
    GPG_ID=$(gpg --list-secret-keys --with-colons 2>/dev/null \
      | awk -F: '$1=="sec" && !seen {print $5; seen=1}')
  fi
  [ -n "$GPG_ID" ] || die "仍未获取到 GPG key id"

  info "使用 GPG key id: $GPG_ID"
}

# ------------------------------------------------------------------ 4. pass + Git 凭证
setup_pass() {
  log "步骤 4/6：配置 pass 与 Git 凭证助手"

  # 若 pass 尚未初始化则初始化；已初始化则保留原有条目
  if [ -f "$HOME/.password-store/.gpg-id" ]; then
    info "pass 已初始化，保留现有密码库"
  else
    pass init "$GPG_ID"
  fi

  # pass 的版本库（可选，方便多设备同步）
  if [ ! -d "$HOME/.password-store/.git" ]; then
    pass git init >/dev/null 2>&1 && info "已启用 pass git 版本库" || warn "pass git init 失败（可忽略）"
  fi

  # 自包含 Git 凭证助手：从 pass 的 Git/<host> 条目读取 username/password
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/git-credential-pass" <<'HELPER'
#!/usr/bin/env bash
# 从 pass 条目 Git/<host> 读取凭证；条目格式：
#   username=<用户名>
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
  info "Git 凭证助手已指向 ~/.local/bin/git-credential-pass"

  # 可选：交互式写入 GitHub PAT
  printf '\n'
  read -r -p "是否现在存入 GitHub PAT？输入 GitHub 用户名后回车，直接回车跳过: " ghuser
  if [ -n "$ghuser" ]; then
    read -r -s -p "粘贴 Personal Access Token（输入不可见）: " token; printf '\n'
    if [ -n "$token" ]; then
      printf 'username=%s\npassword=%s\n' "$ghuser" "$token" \
        | pass insert --multiline --force "Git/github.com" >/dev/null
      git config --global credential.https://github.com.username "$ghuser"
      info "GitHub 凭证已加密存入 pass: Git/github.com"
    fi
  else
    info "跳过 PAT 录入。之后可用：printf 'username=<用户>\\npassword=<令牌>\\n' | pass insert --multiline Git/github.com"
  fi
}

# ------------------------------------------------------------------ 5. .bashrc
write_bashrc() {
  log "步骤 5/6：写入 ~/.bashrc（幂等）"

  # 检测 keychain 版本是否支持 --agents（新版 danielrobbins/keychain 已移除）
  AGENTS_OPT=""
  if keychain --help 2>&1 | grep -q -- '--agents'; then
    AGENTS_OPT="--agents ssh,gpg"
  else
    info "当前 keychain 不支持 --agents，使用默认行为（同时管理 ssh/gpg）"
  fi

  # macOS 可继承系统钥匙串中已有的口令
  INHERIT_OPT=""
  if [ "$PM" = "brew" ]; then INHERIT_OPT="--inherit any"; fi

  RC="$HOME/.bashrc"
  [ -f "$RC" ] || touch "$RC"

  # 先删掉旧配置块
  awk -v b="$MARK_BEGIN" -v e="$MARK_END" '
    $0 == b {skip=1}
    !skip {print}
    $0 == e {skip=0}
  ' "$RC" > "$RC.tmp" && mv "$RC.tmp" "$RC"

  KEYLIST="${SSH_KEYS[*]} $GPG_ID"

  cat >> "$RC" <<EOF

$MARK_BEGIN
# keychain: 开机后只输一次口令，之后所有终端复用 ssh-agent / gpg-agent
if [ -z "\${SSH_AUTH_SOCK:-}" ] || [ ! -S "\${SSH_AUTH_SOCK:-}" ]; then
  eval "\$(keychain --quiet --eval $AGENTS_OPT $INHERIT_OPT $KEYLIST)"
fi
$MARK_END
EOF

  info "已写入 $RC"
  # 让 ~/.profile / 登录 shell 也能用（若存在）
  if [ -f "$HOME/.profile" ] && ! grep -qF "$MARK_BEGIN" "$HOME/.profile"; then
    printf '\n# 让登录 shell 也加载 keychain\n[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"\n' >> "$HOME/.profile"
    info "已在 ~/.profile 中加载 ~/.bashrc"
  fi
}

# ------------------------------------------------------------------ 6. 验证
verify() {
  log "步骤 6/6：验证"
  info "ssh-agent 中的密钥："
  ssh-add -l 2>/dev/null || warn "ssh-agent 暂无密钥（首次运行需在下方解锁）"
  info "pass 密码库："
  pass ls 2>/dev/null | head -n 5 || warn "pass 密码库为空"
  info "Git 凭证助手：$(git config --global --get credential.helper)"
}

# ------------------------------------------------------------------ 主流程
install_deps
setup_ssh
setup_gpg
setup_pass
write_bashrc
verify

cat <<EOF

$(log "完成")

现在做一次解锁（只需这一次）：
  source ~/.bashrc
  # 会依次提示 SSH 密钥 passphrase 和 GPG 密钥 passphrase

验证：
  ssh-add -L                 # 看到公钥即 SSH 代理生效
  pass show Git/github.com   # 看到令牌即 pass + GPG 生效（首次需输 GPG 口令）

之后每开新终端都自动复用，不再询问口令；重启后重新输一次即可。
常用命令：
  keychain --clear           # 清空代理中的密钥（下次重新输口令）
  keychain -k mine           # 停止 keychain 启动的 agent
  gpgconf --kill gpg-agent   # 立即锁定 GPG 密钥
EOF
