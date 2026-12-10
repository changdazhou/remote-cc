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
    p) _PASS="$OPTARG"; NON_INTERACTIVE=1 ;;
    P) _PORT="$OPTARG" ;;
    L) _LANG="$OPTARG" ;;
    s) _SANDBOX=1 ;;
    y) _YES=1 ;;
    h) _HELP=1 ;;
    *) echo "Invalid or incomplete option. Run bash install.sh -h." >&2; exit 2 ;;
  esac
done
shift "$((OPTIND - 1))"
if (( $# )); then
  echo "Unexpected argument: $1. Run bash install.sh -h." >&2
  exit 2
fi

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
  echo "    -y              $(L '非交互安装并启动服务' 'install and start the service without prompts')"
  echo "    -h              $(L '显示此帮助' 'show this help')"
  echo ""
  echo "  $(L '示例（非交互一键安装）:' 'Example (non-interactive install):')"
  echo "    bash install.sh -u admin -p mypassword -P 8310 -s -y"
  echo "    bash install.sh --lang en"
  echo ""
  exit 0
fi

# 传入密码则进入非交互模式
[[ "$_YES" == "1" ]] && NON_INTERACTIVE=1
if [[ "$NON_INTERACTIVE" == "0" && ! -t 0 ]]; then
  echo "$(L '交互安装需要终端，脚本环境请传 -p，需立即启动时再加 -y。' 'Interactive setup needs a terminal. Pass -p for unattended setup and add -y to start the service.')" >&2
  exit 2
fi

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
  source <(grep -E '^[[:blank:]]*(export[[:blank:]]+)?[A-Z_][A-Z0-9_]*=' "$SCRIPT_DIR/.env")
  set +a
fi

# ── Step 1: 检查环境 ──────────────────────────────────────────────────────────
step "$(L '检查运行环境' 'Checking environment')"

# Node.js
if ! command -v node &>/dev/null; then err "$(L '未找到 Node.js，请先安装 Node.js >= v20' 'Node.js not found; install Node.js >= v20 first')"; fi
NODE_VER=$(node --version)
NODE_MAJOR=$(echo "$NODE_VER" | sed 's/v\([0-9]*\).*/\1/')
[[ "$NODE_MAJOR" -ge 20 ]] || err "$(L "Node.js 版本过低 ($NODE_VER)，需要 >= v20" "Node.js $NODE_VER is too old, >= v20 required")"
ok "Node.js $NODE_VER"

# npm
command -v npm &>/dev/null || err "$(L '未找到 npm' 'npm not found')"
ok "npm $(npm --version)"

# node-pty 缺少平台预编译产物时才需要本地编译。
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
fi
[[ "$PORT" =~ ^[0-9]{1,5}$ ]] && (( 10#$PORT >= 1024 && 10#$PORT <= 65535 )) ||
  err "$(L "端口号无效: $PORT" "Invalid port: $PORT")"
PORT=$((10#$PORT))
ok "$(L "用户名: $RC_USER  端口: $PORT" "Username: $RC_USER  Port: $PORT")"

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

# ── Step 6: 安装依赖 ──────────────────────────────────────────────────────────
step "$(L '安装依赖' 'Installing dependencies')"

echo -e "  ${GRAY}$(L '安装服务端依赖（必要时编译 node-pty）...' 'Installing server dependencies (building node-pty if needed)...')${R}"
install_server_dependencies() (
  cd "$SCRIPT_DIR/server" || exit 1
  # 生成的 Makefile 可能不引用含空格的 Node 头文件目录。
  if [[ "$HOME" == *[[:space:]]* && -z "${npm_config_devdir:-${NPM_CONFIG_DEVDIR:-}}" &&
    -z "${npm_config_nodedir:-${NPM_CONFIG_NODEDIR:-}}" ]]; then
    headers="$(mktemp -d /tmp/remotecc-node-headers.XXXXXX)" || exit 1
    trap 'rm -rf -- "$headers"' EXIT
    export npm_config_devdir="$headers"
  fi
  npm ci --no-audit --no-fund --loglevel=warn
)
if ! install_server_dependencies; then
  err "$(L '服务端依赖安装失败。请查看上方 npm 错误；编译 node-pty 需要 Python、make 和 C++ 编译器。' 'Server dependency installation failed. See npm output above; building node-pty needs Python, make and a C++ compiler.')"
fi
if ! (cd "$SCRIPT_DIR/server" && node -e 'require("node-pty")'); then
  err "$(L 'node-pty 无法加载，请检查 Node.js 和本机编译环境。' 'node-pty could not load. Check Node.js and the local build environment.')"
fi
ok "$(L '服务端依赖完成' 'Server dependencies installed')"

echo -e "  ${GRAY}$(L '安装前端依赖...' 'Installing frontend dependencies...')${R}"
if ! (cd "$SCRIPT_DIR/client" && npm ci --include=dev --no-audit --no-fund --loglevel=warn); then
  err "$(L '前端依赖安装失败，请查看上方 npm 错误。' 'Frontend dependency installation failed. See npm output above.')"
fi

# ── Step 7: 构建前端 ──────────────────────────────────────────────────────────
step "$(L '构建前端' 'Building the frontend')"

if ! (cd "$SCRIPT_DIR/client" && npm run build); then
  err "$(L '前端构建失败，请查看上方错误。' 'Frontend build failed. See the output above.')"
fi
ok "$(L '前端已构建 → client/dist/' 'Frontend built → client/dist/')"

# ── Step 8: 写入配置 ──────────────────────────────────────────────────────────
step "$(L '写入配置' 'Writing configuration')"

DEFAULT_AGENT="${RCC_AGENT:-}"
if [[ -z "$DEFAULT_AGENT" ]]; then
  DEFAULT_AGENT="claude"
  [[ -z "$CLAUDE_BIN" && -n "$CODEX_BIN" ]] && DEFAULT_AGENT="codex"
fi

ENV_FILE="$SCRIPT_DIR/.env"
envq() {
  if [[ "$1" =~ ^[A-Za-z0-9_./:@,+=%-]*$ ]]; then printf '%s' "$1"
  else printf "'%s'" "${1//\'/\'\\\'\'}"; fi
}
MANAGED_ENV_KEYS='RC_USER|RC_PASS|PORT|RCC_BIND_HOST|RCC_AGENT|CLAUDE_BIN|CODEX_BIN|CLAUDE_PROXY|CODEX_PROXY|AGENT_NO_PROXY|IS_SANDBOX'
ENV_STAGE="$(mktemp -d "$SCRIPT_DIR/.remotecc-env.XXXXXX")"
trap 'unlink "$ENV_STAGE/config" 2>/dev/null || true; unlink "$ENV_STAGE/backup" 2>/dev/null || true; rmdir "$ENV_STAGE"' EXIT
(
  cat << EOF
# $(L 'RemoteCC 环境配置' 'RemoteCC environment')
RC_USER=$(envq "$RC_USER")
RC_PASS=$(envq "$RC_PASS")
PORT=$(envq "$PORT")
RCC_BIND_HOST=$(envq "${RCC_BIND_HOST:-}")
RCC_AGENT=$(envq "$DEFAULT_AGENT")
CLAUDE_BIN=$(envq "$CLAUDE_BIN")
CODEX_BIN=$(envq "$CODEX_BIN")
CLAUDE_PROXY=$(envq "$CLAUDE_PROXY")
CODEX_PROXY=$(envq "$CODEX_PROXY")
AGENT_NO_PROXY=$(envq "$AGENT_NO_PROXY")
${IS_SANDBOX_FLAG:+IS_SANDBOX=1}
EOF
  if [[ -f "$ENV_FILE" ]]; then
    printf '\n# %s\n' "$(L '保留的自定义配置' 'Preserved custom settings')"
    grep -Ev "^[[:space:]]*(#|$)|^[[:space:]]*(export[[:space:]]+)?($MANAGED_ENV_KEYS)=" "$ENV_FILE" || [[ "$?" == "1" ]]
  fi
) > "$ENV_STAGE/config"
chmod 600 "$ENV_STAGE/config"
if [[ -f "$ENV_FILE" ]]; then
  install -m 600 "$ENV_FILE" "$ENV_STAGE/backup"
  mv -f "$ENV_STAGE/backup" "$ENV_FILE.bak"
fi
mv -f "$ENV_STAGE/config" "$ENV_FILE"
rmdir "$ENV_STAGE"
trap - EXIT
ok "$(L '.env 已生成（权限 600）' '.env written (mode 600)')"

# ── Step 9: 安装命令行工具 ────────────────────────────────────────────────────
step "$(L '安装命令行工具' 'Installing command-line tools')"

BIN_DIR="${RCC_BIN_DIR:-/usr/local/bin}"
if [[ -z "${RCC_BIN_DIR:-}" && ! -w "$BIN_DIR" ]]; then
  BIN_DIR="$HOME/.local/bin"
fi
mkdir -p -- "$BIN_DIR" || err "$(L "无法创建命令目录 $BIN_DIR" "Cannot create CLI directory $BIN_DIR")"
for tool in remotecc rcc-tui rcc-server; do
  src="$SCRIPT_DIR/$tool"
  target="$BIN_DIR/$tool"
  [[ -x "$src" ]] || err "$(L "命令文件不存在或不可执行：$src" "CLI missing or not executable: $src")"
  if [[ -e "$target" && ! -L "$target" ]]; then
    warn "$(L "保留已有文件 $target" "Keeping existing file $target")"
  elif ln -sfn -- "$src" "$target"; then
    ok "$tool → $BIN_DIR/$tool"
  else
    err "$(L "无法注册命令 $target" "Cannot register $target")"
  fi
done
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) info "$(L "请将 $BIN_DIR 加入 PATH 后使用命令行工具。" "Add $BIN_DIR to PATH to use the CLI tools.")" ;;
esac

# ── Step 10: 启动服务 ─────────────────────────────────────────────────────────
step "$(L '启动服务' 'Starting the service')"

if [[ "$_YES" == "1" ]] || { [[ "$NON_INTERACTIVE" == "0" ]] && confirm "y" "$(L '现在启动 RemoteCC 服务?' 'Start the RemoteCC service now?')"; }; then
  "$SCRIPT_DIR/rcc-server" restart
  ok "$(L "服务已启动（端口 $PORT）" "Service started (port $PORT)")"
fi

# ── 完成提示 ──────────────────────────────────────────────────────────────────
echo ""
echo -e "  ${D}${HR}${R}"
echo -e "\n  ${GREEN}${B}✓ $(L '部署完成！' 'Setup complete!')${R}\n"
echo -e "  ${B}$(L 'Web 访问' 'Web access')${R}"
if [[ -n "${RCC_BIND_HOST:-}" && "$RCC_BIND_HOST" != '0.0.0.0' && "$RCC_BIND_HOST" != '::' ]]; then
  DISPLAY_HOST="$RCC_BIND_HOST"
  [[ "$DISPLAY_HOST" == *:* ]] && DISPLAY_HOST="[$DISPLAY_HOST]"
  echo -e "    ${CYAN}http://${DISPLAY_HOST}:${PORT}${R}"
else
  IFACE_IP=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1; i<NF; i++) if ($i=="src") {print $(i+1); exit}}' || true)
  [[ -n "$IFACE_IP" ]] || IFACE_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
  echo -e "    $(L '本机:  ' 'Local:')    ${CYAN}http://localhost:${PORT}${R}"
  if [[ -n "$IFACE_IP" ]]; then
    [[ "$IFACE_IP" == *:* ]] && IFACE_IP="[$IFACE_IP]"
    echo -e "    $(L '局域网:' 'LAN:  ')    ${CYAN}http://${IFACE_IP}:${PORT}${R}"
  fi
fi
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
