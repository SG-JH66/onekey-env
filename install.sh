#!/usr/bin/env bash
# onekey-env 入口：Ubuntu 22.04 雷达 / 视觉环境一键安装
set -Eeuo pipefail

ONEKEY_VERSION="0.1.0"
# 解析脚本真实路径（支持 ~/.local/bin/onekey 这种软链接启动）
_SOURCE_PATH="${BASH_SOURCE[0]}"
while [[ -L "$_SOURCE_PATH" ]]; do
  _SOURCE_DIR="$(cd -P -- "$(dirname -- "$_SOURCE_PATH")" && pwd)"
  _SOURCE_PATH="$(readlink -- "$_SOURCE_PATH")"
  [[ "$_SOURCE_PATH" == /* ]] || _SOURCE_PATH="$_SOURCE_DIR/$_SOURCE_PATH"
done
SCRIPT_DIR="$(cd -P -- "$(dirname -- "$_SOURCE_PATH")" && pwd)"
unset _SOURCE_PATH _SOURCE_DIR
ONEKEY_CONFIG_DIR="${ONEKEY_CONFIG_DIR:-$SCRIPT_DIR/config}"
export ONEKEY_CONFIG_DIR

# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/detect.sh
source "$SCRIPT_DIR/lib/detect.sh"
# shellcheck source=lib/ui.sh
source "$SCRIPT_DIR/lib/ui.sh"
# shellcheck source=lib/registry.sh
source "$SCRIPT_DIR/lib/registry.sh"
# shellcheck source=lib/engine.sh
source "$SCRIPT_DIR/lib/engine.sh"

# ---------- 命令行参数状态 ----------
OPT_ARCH_RAW="auto"
OPT_ARCH=""
OPT_LIST=0
OPT_ALL=0
OPT_YES=0
OPT_DRY_RUN=0
OPT_FORCE=0
OPT_HELP=0
OPT_VERSION=0
CLI_GROUPS=()
CLI_ITEMS=()
CLI_PLAN=()

# 交互流程状态
SELECTED_ARCH=""
SELECTED_GROUPS=()
SELECTED_PLAN=()

usage() {
  cat <<EOF
onekey-env ${ONEKEY_VERSION} — Ubuntu 22.04 雷达 / 视觉环境一键安装框架

用法：
  ./install.sh                              交互式：确认架构 → 选环境类别 → 勾选项目 → 执行
  ./install.sh --all --yes                  非交互：执行当前架构全部项目
  ./install.sh --arch aarch64 --list        查看 ARM 架构可安装项
  ./install.sh --groups radar,vision --yes  非交互：安装分组内全部项目
  ./install.sh --items radar-livox-sdk2,vision-config --yes
  ./install.sh --all --dry-run              只打印每个项目将执行的命令，不执行
  ./install.sh --arch aarch64 --all --dry-run --force   预览 ARM 配置的全部命令

选项：
  --arch <auto|x86_64|aarch64>  指定架构；默认 auto（用 uname -m 自动识别，amd64/arm64/arm 等别名均可）
  --groups <a,b>                非交互：按分组选择（选中分组内的全部安装项），可重复/逗号分隔
  --items <id,id>               非交互：按安装项 ID 选择，可重复/逗号分隔；与 --groups 取并集
  --all                         非交互：选择当前架构的全部安装项
  --yes, -y                     配合 --groups/--items/--all 跳过确认；没有交互终端时必需
  --dry-run                     只预览命令，不执行（已安装项仍会按检测跳过，加 --force 可全部预览）
  --force                       忽略“已安装”检测，强制重新执行
  --list                        列出当前/指定架构的分组、安装项、检测命令及是否已安装，然后退出
  -h, --help                    显示本帮助
  --version                     显示版本号

交互界面：
  默认使用 whiptail（方向键移动，空格勾选，回车确认，Esc 取消）。
  没有 whiptail 或设置 ONEKEY_UI=plain 时使用纯文本编号菜单。

环境变量：
  ONEKEY_UI=auto|whiptail|plain   交互界面实现（默认 auto）
  ONEKEY_CONFIG_DIR=<目录>        覆盖配置目录（默认 ./config）
  ONEKEY_CACHE_DIR=<目录>         配置命令里的持久缓存目录（默认 ~/.cache/onekey-env）
  ONEKEY_LOG_DIR=<目录>           日志目录（默认 ~/.local/state/onekey-env/logs）
  ONEKEY_CHECK_TIMEOUT=15         “已安装”检测命令的超时秒数
  ONEKEY_ALLOW_UNSUPPORTED_OS=1   非 Ubuntu 22.04 时允许继续（不推荐）
  NO_COLOR=1                      关闭终端颜色

修改安装命令：
  编辑 config/x86_64.sh 或 config/aarch64.sh；分组在 config/groups.sh。
  每个 add_item 的命令写在 <<'EOF' ... EOF 之间，详见 README.md。
EOF
}

arg_error() {
  log_err "$*"
  printf '使用 --help 查看用法。\n' >&2
  exit 2
}

parse_args() {
  while (( $# > 0 )); do
    case "$1" in
      --arch)
        (( $# >= 2 )) || arg_error "--arch 需要一个参数"
        OPT_ARCH_RAW="$2"
        shift 2
        ;;
      --arch=*)
        OPT_ARCH_RAW="${1#*=}"
        shift
        ;;
      --groups)
        (( $# >= 2 )) || arg_error "--groups 需要一个参数，例如 radar,vision"
        append_csv CLI_GROUPS "$2"
        shift 2
        ;;
      --groups=*)
        append_csv CLI_GROUPS "${1#*=}"
        shift
        ;;
      --items)
        (( $# >= 2 )) || arg_error "--items 需要一个参数，例如 radar-livox-sdk2,vision-config"
        append_csv CLI_ITEMS "$2"
        shift 2
        ;;
      --items=*)
        append_csv CLI_ITEMS "${1#*=}"
        shift
        ;;
      --all)     OPT_ALL=1; shift ;;
      --yes|-y)  OPT_YES=1; shift ;;
      --dry-run) OPT_DRY_RUN=1; shift ;;
      --force)   OPT_FORCE=1; shift ;;
      --list)    OPT_LIST=1; shift ;;
      -h|--help) OPT_HELP=1; shift ;;
      --version) OPT_VERSION=1; shift ;;
      --)
        shift
        if (( $# > 0 )); then
          arg_error "不支持位置参数：$1"
        fi
        ;;
      *)
        arg_error "未知参数：$1"
        ;;
    esac
  done

  case "${OPT_ARCH_RAW,,}" in
    ""|auto)
      OPT_ARCH=""
      ;;
    *)
      if ! OPT_ARCH="$(normalize_arch "$OPT_ARCH_RAW")"; then
        arg_error "不支持的 --arch 值：${OPT_ARCH_RAW}（可用 auto / x86_64 / aarch64，也支持 amd64、x86、arm64、arm）"
      fi
      ;;
  esac

  if (( OPT_YES == 1 )) && (( ${#CLI_GROUPS[@]} == 0 )) && (( ${#CLI_ITEMS[@]} == 0 )) && (( OPT_ALL == 0 )); then
    arg_error "--yes 需要和 --groups / --items / --all 一起使用，用来跳过确认"
  fi
}

has_cli_selection() {
  if (( ${#CLI_GROUPS[@]} > 0 || ${#CLI_ITEMS[@]} > 0 || OPT_ALL == 1 )); then
    return 0
  fi
  return 1
}

resolve_arch_from_cli() {
  if [[ -n "$OPT_ARCH" ]]; then
    ONEKEY_ARCH="$OPT_ARCH"
  else
    ONEKEY_ARCH="$ONEKEY_HOST_ARCH"
  fi
  if [[ "$ONEKEY_ARCH" != "$ONEKEY_HOST_ARCH" ]]; then
    log_warn "当前使用手动指定架构 ${ONEKEY_ARCH}，主机实际架构为 ${ONEKEY_HOST_ARCH}。"
  fi
}

# 列出当前架构的分组与安装项
list_arch_config() {
  local g id check tag prefix
  printf '架构：%s\n' "$(arch_label "$ONEKEY_ARCH")"
  printf '配置：%s/%s.sh\n' "$ONEKEY_CONFIG_DIR" "$ONEKEY_ARCH"

  for g in "${GROUP_ORDER[@]}"; do
    printf '\n[%s] %s — %s\n' "$g" "${GROUP_NAME[$g]}" "${GROUP_DESC[$g]}"
    while IFS= read -r id; do
      [[ -n "$id" ]] || continue
      tag=""
      if item_is_installed "$id"; then
        tag=" ${C_GREEN}[已安装]${C_RESET}"
      fi
      check="${ITEM_CHECK[$id]}"
      if [[ "$check" == "-" ]]; then
        check="（不检测，每次都执行）"
      fi
      printf '  %s%-22s%s %s%s\n' "$C_CYAN" "$id" "$C_RESET" "${ITEM_NAME[$id]}" "$tag"
      printf '      说明：%s\n' "${ITEM_DESC[$id]}"
      printf '      默认：%s | 检测：%s\n' "${ITEM_DEFAULT[$id]}" "$check"
    done < <(items_in_group "$g")
  done

  printf '\n提示：非交互安装用 --groups 分组ID 或 --items 安装项ID，例如：\n'
  printf '  ./install.sh --arch %s --groups radar,vision --yes\n' "$ONEKEY_ARCH"
  printf '  ./install.sh --arch %s --items <安装项ID> --yes\n' "$ONEKEY_ARCH"
}

build_cli_plan() {
  local g id avail_groups avail_items
  local -A chosen_group=() chosen_item=()

  for g in "${CLI_GROUPS[@]}"; do
    if [[ -z "${GROUP_NAME[$g]+x}" ]]; then
      avail_groups="$(IFS=,; printf '%s' "${GROUP_ORDER[*]}")"
      die "未知分组：${g}（架构 ${ONEKEY_ARCH} 可用分组：${avail_groups}）"
    fi
    chosen_group[$g]=1
  done

  for id in "${CLI_ITEMS[@]}"; do
    if [[ -z "${ITEM_NAME[$id]+x}" ]]; then
      avail_items="$(IFS=,; printf '%s' "${ITEM_ORDER[*]}")"
      die "未知安装项：${id}（架构 ${ONEKEY_ARCH} 可用安装项：${avail_items}）"
    fi
    chosen_item[$id]=1
  done

  CLI_PLAN=()
  for id in "${ITEM_ORDER[@]}"; do
    if (( OPT_ALL == 1 )) \
        || [[ -n "${chosen_item[$id]+x}" ]] \
        || [[ -n "${chosen_group[${ITEM_GROUP[$id]}]+x}" ]]; then
      CLI_PLAN+=("$id")
    fi
  done
  if (( ${#CLI_PLAN[@]} == 0 )); then
    die "未选择任何安装项。请用 --groups / --items / --all 指定，或直接交互运行。"
  fi
}

run_noninteractive() {
  resolve_arch_from_cli
  load_arch_config "$ONEKEY_ARCH"

  if (( OPT_LIST == 1 )); then
    list_arch_config
    return 0
  fi

  build_cli_plan

  # 指定了选择参数但既不是 dry-run 也没有 --yes：在终端里做一次简单确认
  if (( OPT_DRY_RUN == 0 && OPT_YES == 0 )); then
    ui_require_tty
    printf '\n%s\n\n' "$(build_plan_summary "$ONEKEY_ARCH" "${CLI_PLAN[@]}")"
    if ! ui_yesno "确认执行以上计划？" "开始执行" "取消"; then
      log_info "已取消，未做任何修改。"
      return 0
    fi
  fi

  engine_init
  execute_plan "$OPT_DRY_RUN" "$OPT_FORCE" "${CLI_PLAN[@]}"
  return $?
}

# ---------- 交互流程 ----------

select_arch_interactive() {
  if [[ -n "$OPT_ARCH" ]]; then
    SELECTED_ARCH="$OPT_ARCH"
    if [[ "$SELECTED_ARCH" != "$ONEKEY_HOST_ARCH" ]]; then
      log_warn "使用命令行指定的架构 ${SELECTED_ARCH}（主机实际为 ${ONEKEY_HOST_ARCH}）。"
    fi
    return 0
  fi

  local -a options=(
    "auto" "使用检测到的架构：${ONEKEY_HOST_ARCH}（推荐）"
  )
  if [[ "$ONEKEY_HOST_ARCH" != "x86_64" ]]; then
    options+=("x86_64" "改为 x86_64（Intel/AMD 64 位）")
  fi
  if [[ "$ONEKEY_HOST_ARCH" != "aarch64" ]]; then
    options+=("aarch64" "改为 aarch64（ARM 64 位）")
  fi
  options+=("quit" "退出")

  local prompt
  prompt="检测到系统：${ONEKEY_OS_PRETTY}"$'\n'"主机架构：${ONEKEY_HOST_ARCH_LABEL}"$'\n\n'"不同架构使用不同的安装命令，请确认要使用的架构："

  if ! ui_menu "$prompt" "auto" "${options[@]}"; then
    return 1
  fi

  case "$UI_RESULT" in
    auto)  SELECTED_ARCH="$ONEKEY_HOST_ARCH" ;;
    quit)  return 1 ;;
    *)     SELECTED_ARCH="$UI_RESULT" ;;
  esac

  if [[ "$SELECTED_ARCH" != "$ONEKEY_HOST_ARCH" ]]; then
    log_warn "已手动选择架构 ${SELECTED_ARCH}（主机实际为 ${ONEKEY_HOST_ARCH}）。"
  fi
  return 0
}

choose_groups_interactive() {
  local -a rows=()
  local -a picked=()
  local -A mark=()
  local g tag
  for g in "${GROUP_ORDER[@]}"; do
    rows+=("$g" "${GROUP_NAME[$g]}：${GROUP_DESC[$g]}" "${GROUP_DEFAULT[$g]}")
  done

  local prompt key_hint="回车确认"
  if [[ "$UI_BACKEND" == "whiptail" ]]; then
    key_hint="空格勾选，回车确认"
  fi
  prompt="当前架构：$(arch_label "$ONEKEY_ARCH")"$'\n'"第 1 步：选择要配置的环境类别（可多选，${key_hint}）"

  while :; do
    if ! ui_checklist "$prompt" "${rows[@]}"; then
      return 1
    fi
    picked=()
    if [[ -n "$UI_RESULT" ]]; then
      mapfile -t picked <<<"$UI_RESULT"
    fi
    mark=()
    for tag in "${picked[@]}"; do
      if [[ -n "${GROUP_NAME[$tag]+x}" ]]; then
        mark[$tag]=1
      fi
    done
    SELECTED_GROUPS=()
    for g in "${GROUP_ORDER[@]}"; do
      if [[ -n "${mark[$g]+x}" ]]; then
        SELECTED_GROUPS+=("$g")
      fi
    done
    if (( ${#SELECTED_GROUPS[@]} > 0 )); then
      return 0
    fi
    ui_msgbox "至少需要选择一个环境类别。"
  done
}

choose_items_interactive() {
  SELECTED_PLAN=()
  local -a rows=()
  local -A mark=()
  local g id tag prompt key_hint step=0 total_groups=${#SELECTED_GROUPS[@]}

  # 对第 1 步勾选的每个类别，依次弹出一页安装项清单：
  # 全部不选直接确认 = 跳过该类别，不影响其它类别
  for g in "${SELECTED_GROUPS[@]}"; do
    step=$((step + 1))
    rows=()
    while IFS= read -r id; do
      [[ -n "$id" ]] || continue
      rows+=("$id" "${ITEM_NAME[$id]} — ${ITEM_DESC[$id]}" "${ITEM_DEFAULT[$id]}")
    done < <(items_in_group "$g")

    if (( ${#rows[@]} == 0 )); then
      log_warn "分组 ${GROUP_NAME[$g]} 在 ${ONEKEY_ARCH} 配置下没有安装项，跳过。"
      continue
    fi

    if [[ "$UI_BACKEND" == "whiptail" ]]; then
      key_hint="空格勾选 / 取消，回车进入下一步"
    else
      key_hint="输入序号切换，回车确认"
    fi
    prompt="当前架构：$(arch_label "$ONEKEY_ARCH")"$'\n'"第 2 步（${step}/${total_groups}）：[${GROUP_NAME[$g]}] 选择要安装的项目"$'\n'"${key_hint}；全部不选直接下一步 = 跳过该类别"

    if ! ui_checklist "$prompt" "${rows[@]}"; then
      return 1
    fi
    mark=()
    if [[ -n "$UI_RESULT" ]]; then
      while IFS= read -r tag; do
        if [[ -n "${ITEM_NAME[$tag]+x}" && "${ITEM_GROUP[$tag]}" == "$g" ]]; then
          mark[$tag]=1
        fi
      done <<<"$UI_RESULT"
    fi

    for id in "${ITEM_ORDER[@]}"; do
      if [[ "${ITEM_GROUP[$id]}" == "$g" && -n "${mark[$id]+x}" ]]; then
        SELECTED_PLAN+=("$id")
      fi
    done
  done
  return 0
}

run_interactive() {
  ui_require_tty

  if ! select_arch_interactive; then
    log_info "已取消，未做任何修改。"
    return 0
  fi

  load_arch_config "$SELECTED_ARCH"

  while :; do
    if ! choose_groups_interactive; then
      log_info "已取消，未做任何修改。"
      return 0
    fi
    if ! choose_items_interactive; then
      log_info "已取消，未做任何修改。"
      return 0
    fi
    if (( ${#SELECTED_PLAN[@]} == 0 )); then
      ui_msgbox "没有选中任何安装项，请重新选择。"
      continue
    fi

    local summary choice
    local -a options=()
    summary="$(build_plan_summary "$ONEKEY_ARCH" "${SELECTED_PLAN[@]}")"

    if (( OPT_DRY_RUN == 1 )); then
      options=(
        "run"  "预览全部命令（dry-run，不执行）"
        "back" "返回重新选择"
        "quit" "退出"
      )
    else
      options=(
        "run"  "开始执行安装"
        "dry"  "仅预览命令（不执行）"
        "back" "返回重新选择"
        "quit" "退出"
      )
    fi

    if ! ui_menu "${summary}"$'\n\n'"请选择操作：" "run" "${options[@]}"; then
      log_info "已取消，未做任何修改。"
      return 0
    fi
    choice="$UI_RESULT"

    case "$choice" in
      back)
        continue
        ;;
      quit)
        log_info "已退出，未做任何修改。"
        return 0
        ;;
      dry)
        engine_init
        execute_plan 1 "$OPT_FORCE" "${SELECTED_PLAN[@]}"
        return $?
        ;;
      run)
        if (( OPT_DRY_RUN == 1 )); then
          engine_init
          execute_plan 1 "$OPT_FORCE" "${SELECTED_PLAN[@]}"
          return $?
        fi
        engine_init
        execute_plan 0 "$OPT_FORCE" "${SELECTED_PLAN[@]}"
        return $?
        ;;
      *)
        log_err "未知选择：${choice}"
        return 1
        ;;
    esac
  done
}

main() {
  parse_args "$@"

  if (( OPT_HELP == 1 )); then
    usage
    exit 0
  fi
  if (( OPT_VERSION == 1 )); then
    printf 'onekey-env %s\n' "$ONEKEY_VERSION"
    exit 0
  fi

  detect_os
  check_os_supported
  detect_host_arch
  ui_init

  if has_cli_selection; then
    run_noninteractive
    exit $?
  fi

  if (( OPT_LIST == 1 )); then
    resolve_arch_from_cli
    load_arch_config "$ONEKEY_ARCH"
    list_arch_config
    exit 0
  fi

  run_interactive
  exit $?
}

main "$@"
