#!/usr/bin/env bash
# ┌─────────────────────────────────────────────────────────────────────────┐
# │  RemoteCC — 一键交互式部署脚本                                           │
# │  用法: bash install.sh                                                   │
# └─────────────────────────────────────────────────────────────────────────┘
set -euo pipefail

R='\033[0m' B='\033[1m' D='\033[2m'
CYAN='\033[36m' GREEN='\033[32m' YELLOW='\033[33m' RED='\033[31m' GRAY='\033[90m'

# ── 参数解析（banner 之前，set -u 之后需先初始化） ──────────────────────────
# 用法: bash install.sh [-u user] [-p pass] [-P port] [-L zh|en] [-s] [-y] [-h]
_USER="" _PASS="" _PORT="" _LANG="" _SANDBOX=0 _YES=0 _HELP=0 NON_INTERACTIVE=0

ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --lang)   ARGS+=(-L "${2:-}"); shift 2 || shift ;;
    --lang=*) ARGS+=(-L "${1#--lang=}"); shift ;;
    *)        ARGS+=("$1"); shift ;;
  esac
done
set -- ${ARGS[@]+"${ARGS[@]}"}

while getopts "u:p:P:L:syh" opt 2>/dev/null; do
  case $opt in
    u) _USER="$OPTARG" ;;
    p) _PASS="$OPTARG" ;;
    P) _PORT="$OPTARG" ;;
    L) _LANG="$OPTARG" ;;
    s) _SANDBOX=1 ;;
    y) _YES=1 ;;
    h) _HELP=1 ;;
    *) ;;
  esac
done

# ── 界面语言：-L/--lang > RCC_LANG > ~/.rcc/lang > 中文 ──────────────────────
rcc_norm_lang() { case "$1" in [Ee][Nn]*) echo en ;; [Zz][Hh]*) echo zh ;; esac; }
LANG_FILE="$HOME/.rcc/lang"
UI_LANG="$(rcc_norm_lang "$_LANG")"
[[ -n "$UI_LANG" ]] || UI_LANG="$(rcc_norm_lang "${RCC_LANG:-}")"
LANG_EXPLICIT=0; [[ -n "$UI_LANG" ]] && LANG_EXPLICIT=1
[[ -n "$UI_LANG" || ! -f "$LANG_FILE" ]] || UI_LANG="$(rcc_norm_lang "$(head -n 1 "$LANG_FILE")")"
UI_LANG="${UI_LANG:-zh}"
L() { if [[ "$UI_LANG" == en ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

if [[ "$_HELP" == "1" ]]; then
  echo ""
  echo "  $(L '用法: bash install.sh [选项]' 'Usage: bash install.sh [options]')"
  echo ""
  echo "  $(L '选项:' 'Options:')"
  echo "    -u <user>       $(L '管理员用户名（默认: admin）' 'admin username (default: admin)')"
  echo "    -p <pass>       $(L '管理员密码（必填，传参时跳过交互）' 'admin password (required; skips the prompts)')"
  echo "    -P <port>       $(L '监听端口（默认: 8310）' 'listen port (default: 8310)')"
  echo "    -L, --lang <zh|en>  $(L '界面语言（默认: zh，也可用 RCC_LANG 环境变量）' 'UI language (default: zh; RCC_LANG also works)')"
  echo "    -s              $(L '启用 IS_SANDBOX 危险模式' 'enable IS_SANDBOX dangerous mode')"
  echo "    -y              $(L '自动确认所有提示（CI/脚本模式）' 'auto-confirm all prompts (CI/script mode)')"
  echo "    -h              $(L '显示此帮助' 'show this help')"
  echo ""
  echo "  $(L '示例（非交互一键安装）:' 'Example (non-interactive install):')"
  echo "    bash install.sh -u admin -p mypassword -P 8310 -s -y"
  echo "    bash install.sh --lang en"
  echo ""
  exit 0
fi

# 传入密码则进入非交互模式
[[ -n "$_PASS" || "$_YES" == "1" ]] && NON_INTERACTIVE=1

W=$(tput cols 2>/dev/null || echo 80)
HR=$(printf '%0.s─' $(seq 1 $W))

print_banner() {
  clear
  echo -e "${CYAN}${B}"
  echo "  ██████╗  ██████╗ ██████╗ "
  echo "  ██╔══██╗██╔════╝██╔════╝ "
  echo "  ██████╔╝██║     ██║      "
  echo "  ██╔══██╗██║     ██║      "
  echo "  ██║  ██║╚██████╗╚██████╗ "
  echo "  ╚═╝  ╚═╝ ╚═════╝ ╚═════╝ "
  echo -e "${R}"
  echo -e "  ${B}RemoteCC${R}  ${GRAY}— $(L '多端协同终端工具' 'multi-device terminal for coding agents')${R}"
  echo -e "  ${D}${HR}${R}"
  echo ""
}

step() { echo -e "\n  ${CYAN}${B}▶ $1${R}"; }
ok()   { echo -e "  ${GREEN}✓ $1${R}"; }
warn() { echo -e "  ${YELLOW}⚠ $1${R}"; }
err()  { echo -e "  ${RED}✗ $1${R}"; exit 1; }
info() { echo -e "  ${GRAY}$1${R}"; }
ask()  { echo -en "  ${CYAN}$1${R}" > /dev/tty; }

confirm() {
  local default="${1:-y}"
  local prompt="(Y/n)"; [[ "$default" == "n" ]] && prompt="(y/N)"
  ask "$2 $prompt: "; read -r ans < /dev/tty; ans="${ans:-$default}"
  [[ "$ans" =~ ^[Yy] ]]
}

input() {
  local def="${1:-}" msg="$2" val
  [[ -n "$def" ]] && ask "$msg [${def}]: " || ask "$msg: "
  read -r val < /dev/tty
  echo "${val:-$def}"
}

proxy_input() {
  local current="${1:-}" msg="$2" val
  ask "$msg: "
  read -r val < /dev/tty
  echo "${val:-$current}"
}

# 显式选择语言时记住，rcc-tui / remotecc 之后沿用
if [[ "$LANG_EXPLICIT" == "1" ]]; then
  mkdir -p "$HOME/.rcc" && echo "$UI_LANG" > "$LANG_FILE"
fi

# ═══════════════════════════════════════════════════════════════════════════════
[[ "$NON_INTERACTIVE" == "0" ]] && print_banner
echo -e "  $(L "欢迎使用 ${B}RemoteCC${R} 一键部署向导" "Welcome to the ${B}RemoteCC${R} setup wizard")\n"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -f "$SCRIPT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1090
  source <(grep -E '^[A-Z_]+=.*' "$SCRIPT_DIR/.env")
  set +a
fi

# ── Step 1: 检查环境 ──────────────────────────────────────────────────────────
step "$(L '检查运行环境' 'Checking environment')"

# Node.js
if ! command -v node &>/dev/null; then err "$(L '未找到 Node.js，请先安装 Node.js >= v18' 'Node.js not found; install Node.js >= v18 first')"; fi
NODE_VER=$(node --version)
NODE_MAJOR=$(echo "$NODE_VER" | sed 's/v\([0-9]*\).*/\1/')
[[ "$NODE_MAJOR" -ge 18 ]] || err "$(L "Node.js 版本过低 ($NODE_VER)，需要 >= v18" "Node.js $NODE_VER is too old, >= v18 required")"
ok "Node.js $NODE_VER"

# npm
command -v npm &>/dev/null || err "$(L '未找到 npm' 'npm not found')"
ok "npm $(npm --version)"

# g++（node-pty-prebuilt-multiarch 使用预编译二进制，通常不需要 g++）
if command -v g++ &>/dev/null; then
  ok "g++ $(g++ --version | head -1 | grep -oP '\d+\.\d+\.\d+' | head -1)"
else
  info "$(L '未检测到 g++（使用预编译 node-pty，无需编译）' 'g++ not found (prebuilt node-pty is used, no compiling needed)')"
fi

# ── Step 2: 自动检测 Agent CLI ────────────────────────────────────────────────
step "$(L '检测 Agent CLI' 'Detecting agent CLIs')"

# 复用服务端解析逻辑，支持本机首选命令和同协议 CLI。
resolve_installed_agent() {
  node -e '
    const { resolveAgentBin } = require(process.argv[1]);
    const agent = resolveAgentBin(process.argv[2]);
    if (agent.available) process.stdout.write(agent.command);
  ' "$SCRIPT_DIR/server/agent-config.js" "$1"
}

# 自动检测候选路径
NVM_NODE_DIRS=()
if [[ -d "$HOME/.nvm/versions/node" ]]; then
  while IFS= read -r d; do NVM_NODE_DIRS+=("$d"); done < \
    <(ls -1 "$HOME/.nvm/versions/node/" 2>/dev/null | sort -rV | head -5)
fi

CANDIDATES=(
  "$(resolve_installed_agent claude)"
  "$(command -v claude 2>/dev/null || true)"
)
for v in ${NVM_NODE_DIRS[@]+"${NVM_NODE_DIRS[@]}"}; do
  CANDIDATES+=("$HOME/.nvm/versions/node/$v/bin/claude")
done

CLAUDE_BIN=""
for c in "${CANDIDATES[@]}"; do
  if [[ -n "$c" && -x "$c" ]]; then
    CLAUDE_BIN="$c"
    CLAUDE_VER=$("$CLAUDE_BIN" --version 2>/dev/null | head -1 || echo "unknown")
    ok "Claude Code: $CLAUDE_BIN ($CLAUDE_VER)"
    break
  fi
done

CODEX_CANDIDATES=(
  "$(resolve_installed_agent codex)"
  "$(command -v codex 2>/dev/null || true)"
)
for v in ${NVM_NODE_DIRS[@]+"${NVM_NODE_DIRS[@]}"}; do
  CODEX_CANDIDATES+=("$HOME/.nvm/versions/node/$v/bin/codex")
done

CODEX_BIN=""
for c in "${CODEX_CANDIDATES[@]}"; do
  if [[ -n "$c" && -x "$c" ]]; then
    CODEX_BIN="$c"
    CODEX_VER=$("$CODEX_BIN" --version 2>/dev/null | head -1 || echo "unknown")
    ok "Codex: $CODEX_BIN ($CODEX_VER)"
    break
  fi
done

if [[ -z "$CLAUDE_BIN" && -z "$CODEX_BIN" ]]; then
  err "$(L '未找到 Claude Code 或 Codex。请先安装其中一个：npm install -g @anthropic-ai/claude-code 或 npm install -g @openai/codex' 'Neither Claude Code nor Codex was found. Install one first: npm install -g @anthropic-ai/claude-code or npm install -g @openai/codex')"
fi

# ── Step 3: IS_SANDBOX 自动检测 ──────────────────────────────────────────────
step "$(L '检测沙箱环境' 'Checking sandbox mode')"

IS_SANDBOX_FLAG=""
if [[ "$_SANDBOX" == "1" || "${IS_SANDBOX:-}" == "1" ]]; then
  warn "$(L '启用危险模式（IS_SANDBOX=1）' 'Dangerous mode enabled (IS_SANDBOX=1)')"
  IS_SANDBOX_FLAG="IS_SANDBOX=1 "
else
  info "$(L '普通模式（如需危险模式：-s 参数或 IS_SANDBOX=1 环境变量）' 'Normal mode (for dangerous mode use -s or IS_SANDBOX=1)')"
fi

# ── Step 4: 服务配置 ──────────────────────────────────────────────────────────
step "$(L '配置服务参数' 'Configuring the service')"

if [[ "$NON_INTERACTIVE" == "1" ]]; then
  # 非交互模式：直接用参数，校验必要字段
  RC_USER="${_USER:-${RC_USER:-admin}}"
  RC_PASS="${_PASS:-${RC_PASS:-}}"
  PORT="${_PORT:-${PORT:-8310}}"
  [[ -z "$RC_PASS" ]] && err "$(L '非交互模式必须提供密码: -p <password>' 'Non-interactive mode requires a password: -p <password>')"
  [[ "$PORT" =~ ^[0-9]+$ && "$PORT" -ge 1024 && "$PORT" -le 65535 ]] || err "$(L "端口号无效: $PORT" "Invalid port: $PORT")"
  ok "$(L "用户名: $RC_USER  端口: $PORT" "Username: $RC_USER  Port: $PORT")"
else
  echo -e "  ${GRAY}$(L '配置 Web 界面的登录账号和监听端口，安装完成后用此账号登录浏览器界面。' 'Set the Web UI login and listen port; use this account to sign in from the browser.')${R}\n"

  RC_USER=$(input "${_USER:-${RC_USER:-admin}}" "$(L '管理员用户名（Web 登录用）' 'Admin username (for Web login)')")

  while true; do
    echo -n "  $(L '管理员密码（Web 登录用，输入不显示）' 'Admin password (for Web login, hidden)'): " > /dev/tty; read -rs RC_PASS < /dev/tty; echo "" > /dev/tty
    [[ -z "$RC_PASS" ]] && { echo -e "  ${RED}✗ $(L '密码不能为空' 'Password cannot be empty')${R}"; continue; }
    echo -n "  $(L '再次输入密码确认' 'Confirm password'): " > /dev/tty; read -rs RC_PASS2 < /dev/tty; echo "" > /dev/tty
    [[ "$RC_PASS" != "$RC_PASS2" ]] && { echo -e "  ${RED}✗ $(L '两次密码不一致，请重新输入' 'Passwords do not match, try again')${R}"; continue; }
    [[ "$RC_PASS" == "changeme" ]] && warn "$(L '建议使用更安全的密码' 'Consider a stronger password')"
    break
  done

  PORT=$(input "${_PORT:-${PORT:-8310}}" "$(L '监听端口（浏览器访问 http://<IP>:<端口>）' 'Listen port (browse to http://<IP>:<port>)')")
  [[ "$PORT" =~ ^[0-9]+$ && "$PORT" -ge 1024 && "$PORT" -le 65535 ]] || err "$(L "端口号无效: $PORT" "Invalid port: $PORT")"

  echo ""
  ok "$(L "配置完成：用户名 ${RC_USER}，端口 ${PORT}" "Configured: username ${RC_USER}, port ${PORT}")"
fi

# ── Step 5: Agent 代理配置 ───────────────────────────────────────────────────
step "$(L '配置 Agent 代理' 'Configuring agent proxies')"

CLAUDE_PROXY="${CLAUDE_PROXY:-}"
CODEX_PROXY="${CODEX_PROXY:-}"
AGENT_NO_PROXY="${AGENT_NO_PROXY:-localhost,127.0.0.1,::1}"

if [[ "$NON_INTERACTIVE" == "1" ]]; then
  info "$(L '非交互模式：沿用环境变量或现有 .env 中的 CLAUDE_PROXY / CODEX_PROXY' 'Non-interactive mode: keeping CLAUDE_PROXY / CODEX_PROXY from the environment or existing .env')"
else
  echo -e "  ${GRAY}$(L '代理只会注入 Claude/Codex CLI 启动环境，不会写入 RemoteCC 服务全局代理。留空表示不使用代理。' 'Proxies are only injected into the Claude/Codex CLI environment, never the RemoteCC service itself. Leave empty for no proxy.')${R}\n"
  CODEX_PROXY=$(proxy_input "$CODEX_PROXY" "$(L 'Codex 代理 URL（示例 http://127.0.0.1:7890，留空保持现有配置）' 'Codex proxy URL (e.g. http://127.0.0.1:7890, empty keeps the current value)')")
  CLAUDE_PROXY=$(proxy_input "$CLAUDE_PROXY" "$(L 'Claude Code 代理 URL（示例 http://127.0.0.1:7890，留空保持现有配置）' 'Claude Code proxy URL (e.g. http://127.0.0.1:7890, empty keeps the current value)')")
  if [[ -n "$CODEX_PROXY" || -n "$CLAUDE_PROXY" ]]; then
    AGENT_NO_PROXY=$(input "$AGENT_NO_PROXY" "$(L 'NO_PROXY（Agent CLI 使用）' 'NO_PROXY (for agent CLIs)')")
  fi
fi

[[ -n "$CODEX_PROXY" ]] && ok "$(L 'Codex 代理已配置' 'Codex proxy configured')"
[[ -n "$CLAUDE_PROXY" ]] && ok "$(L 'Claude Code 代理已配置' 'Claude Code proxy configured')"
[[ -z "$CODEX_PROXY" && -z "$CLAUDE_PROXY" ]] && info "$(L '未配置 Agent 代理' 'No agent proxy configured')"

# ── Step 6: 写入 Agent 路径配置 ───────────────────────────────────────────────
step "$(L '写入配置' 'Writing configuration')"

DEFAULT_AGENT="${RCC_AGENT:-}"
if [[ -z "$DEFAULT_AGENT" ]]; then
  DEFAULT_AGENT="claude"
  [[ -z "$CLAUDE_BIN" && -n "$CODEX_BIN" ]] && DEFAULT_AGENT="codex"
fi

ENV_FILE="$SCRIPT_DIR/.env"
# rcc-server 用 source 加载 .env：含特殊字符的值用单引号包裹，避免密码里的空格、$、反引号被 shell 解释
envq() {
  if [[ "$1" =~ ^[A-Za-z0-9_./:@,+=%-]*$ ]]; then printf '%s' "$1"
  else printf "'%s'" "${1//\'/\'\\\'\'}"; fi
}
# 重装时保留用户手动加的其他配置（GROK_BIN、CODEX_HOME、FS_ROOTS 等）：先备份，再把非托管行追加回去
MANAGED_ENV_KEYS='RC_USER|RC_PASS|PORT|RCC_AGENT|CLAUDE_BIN|CODEX_BIN|CLAUDE_PROXY|CODEX_PROXY|AGENT_NO_PROXY|IS_SANDBOX'
PRESERVED_ENV=""
if [[ -f "$ENV_FILE" ]]; then
  cp -p "$ENV_FILE" "$ENV_FILE.bak" 2>/dev/null && chmod 600 "$ENV_FILE.bak" 2>/dev/null
  PRESERVED_ENV="$(grep -Ev "^[[:space:]]*(#|$)|^[[:space:]]*(export[[:space:]]+)?($MANAGED_ENV_KEYS)=" "$ENV_FILE" || true)"
fi
cat > "$ENV_FILE" << EOF
# $(L 'RemoteCC 环境配置（由 install.sh 生成' 'RemoteCC environment (generated by install.sh') $(date '+%Y-%m-%d %H:%M')$(L '）' ')')
RC_USER=$(envq "$RC_USER")
RC_PASS=$(envq "$RC_PASS")
PORT=$(envq "$PORT")
RCC_AGENT=$(envq "$DEFAULT_AGENT")
CLAUDE_BIN=$(envq "$CLAUDE_BIN")
CODEX_BIN=$(envq "$CODEX_BIN")
CLAUDE_PROXY=$(envq "$CLAUDE_PROXY")
CODEX_PROXY=$(envq "$CODEX_PROXY")
AGENT_NO_PROXY=$(envq "$AGENT_NO_PROXY")
${IS_SANDBOX_FLAG:+IS_SANDBOX=1}
EOF
if [[ -n "$PRESERVED_ENV" ]]; then
  printf '# %s\n%s\n' "$(L '以下为保留的自定义配置' 'Preserved custom settings')" "$PRESERVED_ENV" >> "$ENV_FILE"
fi
chmod 600 "$ENV_FILE"
ok "$(L '.env 已生成（权限 600）' '.env written (mode 600)')"

# ── Step 7: 安装依赖 ──────────────────────────────────────────────────────────
step "$(L '安装依赖' 'Installing dependencies')"

echo -e "  ${GRAY}$(L '安装服务端依赖（含 node-pty 原生编译）...' 'Installing server dependencies (including native node-pty)...')${R}"

# node-gyp 编译原生模块时使用 ~/.cache/node-gyp/<ver>/include/node/common.gypi，
# 该缓存由 node-gyp 从 node 安装目录复制而来。
# 策略：
#   1. 清除旧缓存（避免缓存里残留的 gnu++20 干扰）
#   2. patch node 安装目录的 common.gypi（gcc<10 不支持 gnu++20，需改为 gnu++2a）
#   3. npm install（node-gyp 重建缓存时会复制 patch 后的版本，从而正常编译）
#   4. 还原 node 安装目录的 common.gypi
NODE_VER_FULL=$(node -e "process.stdout.write(process.version.slice(1))")
NODE_GYP_CACHE="$HOME/.cache/node-gyp/${NODE_VER_FULL}"
if [[ -d "$NODE_GYP_CACHE" ]]; then
  info "$(L "清除 node-gyp 旧缓存 $NODE_GYP_CACHE ..." "Clearing old node-gyp cache $NODE_GYP_CACHE ...")"
  rm -rf "$NODE_GYP_CACHE"
fi

COMMON_GYPI="$(node -e "process.stdout.write(require('path').join(process.execPath,'../../include/node/common.gypi'))")"
PATCHED=false
GPP_MAJOR=""
if command -v g++ &>/dev/null; then
  GPP_MAJOR=$(g++ -dumpversion 2>/dev/null | cut -d. -f1 || true)
fi

restore_common_gypi() {
  if [[ "$PATCHED" == "true" && -f "${COMMON_GYPI}.rcc_bak" ]]; then
    mv "${COMMON_GYPI}.rcc_bak" "$COMMON_GYPI"
  fi
}

patch_gypi_std() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  sed -i 's/gnu++20/gnu++2a/g' "$file"
}

ensure_node_gyp_cache() {
  local node_gyp_js=""
  local p
  for p in \
    "$(npm root -g 2>/dev/null)/npm/node_modules/node-gyp/bin/node-gyp.js" \
    "$(dirname "$(dirname "$(command -v npm)")")/lib/node_modules/npm/node_modules/node-gyp/bin/node-gyp.js"; do
    if [[ -f "$p" ]]; then
      node_gyp_js="$p"
      break
    fi
  done
  [[ -n "$node_gyp_js" ]] || return 0
  node "$node_gyp_js" install --target="$NODE_VER_FULL" >/dev/null 2>&1 || return 0
}

if [[ -n "$GPP_MAJOR" && "$GPP_MAJOR" -lt 10 ]]; then
  if [[ -f "${COMMON_GYPI}.rcc_bak" ]]; then
    info "$(L '恢复上次安装遗留的 common.gypi 备份 ...' 'Restoring the common.gypi backup left by a previous install ...')"
    mv "${COMMON_GYPI}.rcc_bak" "$COMMON_GYPI"
  fi
  if [[ -f "$COMMON_GYPI" ]] && grep -q "gnu++20" "$COMMON_GYPI" 2>/dev/null; then
    info "$(L "gcc $GPP_MAJOR 不支持 gnu++20，临时 patch node 安装目录 common.gypi ..." "gcc $GPP_MAJOR lacks gnu++20, temporarily patching common.gypi in the node install ...")"
    cp "$COMMON_GYPI" "${COMMON_GYPI}.rcc_bak"
    patch_gypi_std "$COMMON_GYPI"
    PATCHED=true
  fi
  ensure_node_gyp_cache
  patch_gypi_std "$NODE_GYP_CACHE/include/node/common.gypi"
fi

trap restore_common_gypi EXIT
(cd "$SCRIPT_DIR/server" && npm install --loglevel=warn 2>&1 | tail -2)
restore_common_gypi
trap - EXIT

if ! node -e "require('$SCRIPT_DIR/server/node_modules/node-pty')" 2>/dev/null; then
  err "$(L 'node-pty 编译失败。请确认 g++ 已安装：' 'node-pty failed to build. Make sure g++ is installed:')\n  CentOS: yum install gcc-c++\n  Ubuntu: apt install g++ build-essential"
fi
ok "$(L '服务端依赖完成' 'Server dependencies installed')"

echo -e "  ${GRAY}$(L '安装前端依赖...' 'Installing frontend dependencies...')${R}"
(cd "$SCRIPT_DIR/client" && npm install --loglevel=warn 2>&1 | tail -2)
ok "$(L '前端依赖完成' 'Frontend dependencies installed')"

# ── Step 8: 构建前端 ──────────────────────────────────────────────────────────
step "$(L '构建前端' 'Building the frontend')"

(cd "$SCRIPT_DIR/client" && npm run build 2>&1 | tail -3)
ok "$(L '前端已构建 → client/dist/' 'Frontend built → client/dist/')"

# ── Step 9: 安装命令行工具 ────────────────────────────────────────────────────
step "$(L '安装命令行工具' 'Installing command-line tools')"

BIN_DIR="/usr/local/bin"
for tool in remotecc rcc-tui rcc-server; do
  src="$SCRIPT_DIR/$tool"
  [[ -f "$src" ]] || continue
  chmod +x "$src"
  if ln -sf "$src" "$BIN_DIR/$tool" 2>/dev/null; then
    ok "$tool → $BIN_DIR/$tool"
  else
    warn "$(L "无法写入 $BIN_DIR，跳过 $tool（可手动 ln -s $src $BIN_DIR/$tool）" "Cannot write to $BIN_DIR, skipping $tool (link it manually: ln -s $src $BIN_DIR/$tool)")"
  fi
done

# 更新 rcc-server 脚本里的项目路径
sed -i "s|RCC_DIR=\"/paddle/project/local_tools/remote_cc\"|RCC_DIR=\"$SCRIPT_DIR\"|g" \
  "$SCRIPT_DIR/rcc-server" 2>/dev/null || true

# ── Step 10: 启动服务 ─────────────────────────────────────────────────────────
step "$(L '启动服务' 'Starting the service')"

if [[ "$NON_INTERACTIVE" == "1" && "$_YES" == "1" ]] || confirm "y" "$(L '现在启动 RemoteCC 服务?' 'Start the RemoteCC service now?')"; then
  # 用 rcc-server stop 正确停止 watchdog + node（同时清 pid 文件）
  bash "$SCRIPT_DIR/rcc-server" stop 2>/dev/null || true
  # 额外等待 node 进程彻底消失，防止 lock 文件残留
  for _i in $(seq 1 15); do
    pgrep -f "$SCRIPT_DIR/server/(proxy|index)\.js" &>/dev/null || break; sleep 0.3
  done
  rm -f "$HOME/.rcc/local.token" "$HOME/.rcc/server.lock"

  # 通过 rcc-server start 启动（带 watchdog，读取 .env 配置）
  bash "$SCRIPT_DIR/rcc-server" start

  # 以 local.token 出现作为"服务就绪"的判断依据，等待最多 5s
  for _i in $(seq 1 10); do
    sleep 0.5
    [[ -f "$HOME/.rcc/local.token" ]] && break
  done

  if [[ -f "$HOME/.rcc/local.token" ]]; then
    ok "$(L "服务已启动（端口 $PORT）" "Service started (port $PORT)")"
  else
    err "$(L '服务启动失败，查看日志: cat /tmp/rcc.log' 'Service failed to start; see the log: cat /tmp/rcc.log')"
  fi
fi

# ── 完成提示 ──────────────────────────────────────────────────────────────────
IFACE_IP=$(ip route get 1.1.1.1 2>/dev/null | grep -oP 'src \K\S+' \
  || hostname -I 2>/dev/null | awk '{print $1}' || echo "YOUR_IP")

echo ""
echo -e "  ${D}${HR}${R}"
echo -e "\n  ${GREEN}${B}✓ $(L '部署完成！' 'Setup complete!')${R}\n"
echo -e "  ${B}$(L 'Web 访问' 'Web access')${R}"
echo -e "    $(L '本机:  ' 'Local:')    ${CYAN}http://localhost:${PORT}${R}"
echo -e "    $(L '局域网:' 'LAN:  ')    ${CYAN}http://${IFACE_IP}:${PORT}${R}"
echo ""
echo -e "  ${B}$(L '账号' 'Account')${R}  ${RC_USER} / ${D}$(L '(已配置)' '(configured)')${R}"
echo ""
echo -e "  ${B}$(L '常用命令' 'Common commands')${R}"
echo -e "    ${CYAN}remotecc start${R}    $(L '启动服务' 'start the service')"
echo -e "    ${CYAN}remotecc stop${R}     $(L '停止服务' 'stop the service')"
echo -e "    ${CYAN}remotecc status${R}   $(L '服务状态' 'service status')"
echo -e "    ${CYAN}remotecc ls${R}       $(L '查看会话' 'list sessions')"
echo -e "    ${CYAN}rcc-tui${R}      $(L '交互式 TUI' 'interactive TUI')"
echo ""
echo -e "  ${D}${HR}${R}\n"
