# shellcheck shell=bash
# 系统与 CPU 架构检测

ONEKEY_OS_ID=""
ONEKEY_OS_VERSION=""
ONEKEY_OS_PRETTY=""
ONEKEY_OS_CODENAME=""
ONEKEY_HOST_ARCH=""
ONEKEY_HOST_ARCH_LABEL=""

# 把常见写法统一成配置文件名：x86_64 / aarch64
normalize_arch() {
  case "${1,,}" in
    x86_64|amd64|x64|x86) printf 'x86_64' ;;
    aarch64|arm64|arm)    printf 'aarch64' ;;
    *) return 1 ;;
  esac
}

arch_label() {
  case "${1-}" in
    x86_64)  printf 'x86_64（Intel/AMD 64 位）' ;;
    aarch64) printf 'aarch64（ARM 64 位）' ;;
    *)       printf '%s' "${1-}" ;;
  esac
}

detect_os() {
  [[ -r /etc/os-release ]] || die "无法读取 /etc/os-release，无法识别系统"
  # shellcheck disable=SC1091
  . /etc/os-release
  ONEKEY_OS_ID="${ID:-unknown}"
  ONEKEY_OS_VERSION="${VERSION_ID:-unknown}"
  ONEKEY_OS_PRETTY="${PRETTY_NAME:-$ONEKEY_OS_ID $ONEKEY_OS_VERSION}"
  ONEKEY_OS_CODENAME="${VERSION_CODENAME:-unknown}"
}

detect_host_arch() {
  local raw
  raw="$(uname -m)"
  if ONEKEY_HOST_ARCH="$(normalize_arch "$raw")"; then
    ONEKEY_HOST_ARCH_LABEL="$(arch_label "$ONEKEY_HOST_ARCH")"
    return 0
  fi
  die "不支持的 CPU 架构：$raw（当前仅支持 x86_64 与 aarch64/arm64）"
}

check_os_supported() {
  if [[ "$ONEKEY_OS_ID" != "ubuntu" || "$ONEKEY_OS_VERSION" != "22.04" ]]; then
    log_warn "当前系统是 ${ONEKEY_OS_PRETTY}，本项目默认面向 Ubuntu 22.04 (jammy)。"
    if [[ "${ONEKEY_ALLOW_UNSUPPORTED_OS:-0}" != "1" ]]; then
      die "已停止。如确认要继续，请设置环境变量 ONEKEY_ALLOW_UNSUPPORTED_OS=1 后重试。"
    fi
    log_warn "ONEKEY_ALLOW_UNSUPPORTED_OS=1，继续使用 Ubuntu 22.04 的配置。"
  fi
}
