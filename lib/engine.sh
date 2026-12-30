# shellcheck shell=bash
# 执行引擎：日志、已安装检测、顺序执行、dry-run

ONEKEY_LOG_DIR=""
ONEKEY_CACHE_DIR=""
ONEKEY_WORK_DIR=""
ONEKEY_LOG_FILE=""

_engine_cleanup() {
  if [[ -n "${ONEKEY_WORK_DIR:-}" && -d "${ONEKEY_WORK_DIR:-}" ]]; then
    rm -rf -- "$ONEKEY_WORK_DIR"
  fi
}

engine_init() {
  local state_root="${XDG_STATE_HOME:-$HOME/.local/state}/onekey-env"
  ONEKEY_LOG_DIR="${ONEKEY_LOG_DIR:-$state_root/logs}"
  ONEKEY_CACHE_DIR="${ONEKEY_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/onekey-env}"

  mkdir -p "$ONEKEY_LOG_DIR" "$ONEKEY_CACHE_DIR" || die "无法创建日志/缓存目录：$ONEKEY_LOG_DIR / $ONEKEY_CACHE_DIR"
  ONEKEY_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/onekey-env.XXXXXX")" || die "无法创建临时目录"

  local stamp
  stamp="$(date +%Y%m%d-%H%M%S)"
  ONEKEY_LOG_FILE="$ONEKEY_LOG_DIR/onekey-${stamp}-$$.log"
  : >"$ONEKEY_LOG_FILE" || die "无法写入日志文件：$ONEKEY_LOG_FILE"
  ln -sfn "$(basename "$ONEKEY_LOG_FILE")" "$ONEKEY_LOG_DIR/latest.log" 2>/dev/null || true

  export ONEKEY_ARCH ONEKEY_CACHE_DIR ONEKEY_WORK_DIR ONEKEY_LOG_FILE
  trap '_engine_cleanup' EXIT
}

# 执行安装项的“已安装检测命令”；返回 0 表示已安装
item_is_installed() {
  local id="${1-}" check="${ITEM_CHECK[$1]:-}"
  [[ -n "$check" && "$check" != "-" ]] || return 1
  if have timeout; then
    timeout "${ONEKEY_CHECK_TIMEOUT:-15}" bash -c "$check" >/dev/null 2>&1
  else
    bash -c "$check" >/dev/null 2>&1
  fi
}

# 把配置里的命令正文包装成独立脚本
_make_item_script() {
  local id="$1" path="$2"
  {
    printf '#!/usr/bin/env bash\n'
    printf '# 由 onekey-env 自动生成，安装项：%s\n' "$id"
    printf 'set -eo pipefail\n'
    printf 'export DEBIAN_FRONTEND=noninteractive\n'
    printf '# 普通 sudo 命令自动带上非交互环境，避免 apt/debconf 卡在配置弹窗\n'
    printf 'if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then\n'
    printf '  sudo() { "$@"; }\n'
    printf 'else\n'
    printf '  sudo() {\n'
    printf '    if [[ "${1-}" == -* ]]; then\n'
    printf '      command sudo "$@"\n'
    printf '    else\n'
    printf '      command sudo env DEBIAN_FRONTEND=noninteractive "$@"\n'
    printf '    fi\n'
    printf '  }\n'
    printf 'fi\n'
    printf 'export ONEKEY_ARCH=%q\n' "$ONEKEY_ARCH"
    printf 'export ONEKEY_CACHE_DIR=%q\n' "$ONEKEY_CACHE_DIR"
    printf 'export ONEKEY_WORK_DIR=%q\n' "$ONEKEY_WORK_DIR"
    printf 'export ONEKEY_ITEM_ID=%q\n' "$id"
    printf 'export ONEKEY_ITEM_NAME=%q\n' "${ITEM_NAME[$id]}"
    printf 'cd "${HOME:-/tmp}"\n'
    printf '%s\n' "${ITEM_BODY[$id]}"
  } >"$path"
}

_print_item_commands() {
  local id="$1" line
  printf '  %s[dry-run]%s 将执行以下命令：\n' "$C_YELLOW" "$C_RESET"
  while IFS= read -r line || [[ -n "$line" ]]; do
    printf '    %s\n' "$line"
  done <<<"${ITEM_BODY[$id]}"
  printf '\n'
}

# 生成交互确认页使用的计划摘要
# 用法：build_plan_summary "x86_64" id1 id2 ...
build_plan_summary() {
  local arch="$1"
  shift
  local -a plan=("$@")
  local text g id count
  local -a lines=()

  lines+=("当前架构：$(arch_label "$arch")")
  lines+=("计划安装 ${#plan[@]} 个项目（按列表顺序执行）：")
  for g in "${GROUP_ORDER[@]}"; do
    count=0
    for id in "${plan[@]}"; do
      if [[ "${ITEM_GROUP[$id]}" == "$g" ]]; then
        count=$((count + 1))
      fi
    done
    if (( count > 0 )); then
      lines+=("  · ${GROUP_NAME[$g]}：${count} 项")
    fi
  done
  lines+=("")
  lines+=("已安装的项目会自动跳过（--force 可强制重装）。")

  text="${lines[0]}"
  local i
  for (( i = 1; i < ${#lines[@]}; i++ )); do
    text+=$'\n'"${lines[$i]}"
  done
  printf '%s' "$text"
}

# 按顺序执行计划
# 用法：execute_plan <dry_run:0|1> <force:0|1> <id1> <id2> ...
execute_plan() {
  local dry_run="$1" force="$2"
  shift 2
  local -a plan=("$@")
  local total=${#plan[@]}
  local index=0 ok=0 skipped=0 previewed=0 failed=0
  local id group_label name rc

  {
    printf '================ onekey-env 运行记录 ================\n'
    printf '时间：%s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
    printf '主机：%s\n' "$(hostname 2>/dev/null || printf unknown)"
    printf '系统：%s | 架构：%s\n' "$ONEKEY_OS_PRETTY" "$ONEKEY_ARCH"
    printf '模式：%s | 强制重装：%s\n' "$( ((dry_run)) && printf dry-run || printf run )" "$( ((force)) && printf yes || printf no )"
    printf '计划：%s\n' "${plan[*]}"
    printf '====================================================\n'
  } >>"$ONEKEY_LOG_FILE"

  ui_clear
  printf '%s============================================================%s\n' "$C_BOLD" "$C_RESET"
  printf ' %sonekey-env%s | 系统：%s | 架构：%s\n' "$C_BOLD" "$C_RESET" "$ONEKEY_OS_PRETTY" "$ONEKEY_ARCH"
  printf ' 模式：%s | 日志：%s\n' "$( ((dry_run)) && printf '仅预览 dry-run（不执行）' || printf '执行安装' )" "$ONEKEY_LOG_FILE"
  printf '%s============================================================%s\n' "$C_BOLD" "$C_RESET"

  for id in "${plan[@]}"; do
    index=$((index + 1))
    group_label="${GROUP_NAME[${ITEM_GROUP[$id]}]}"
    name="${ITEM_NAME[$id]}"

    printf '\n%s[%d/%d] [%s] %s%s  (%s)\n' \
      "$C_BOLD$C_CYAN" "$index" "$total" "$group_label" "$name" "$C_RESET" "$id"

    # 已安装检测（--force 时忽略）
    if (( force == 0 )) && item_is_installed "$id"; then
      log_ok "已安装（检测通过），跳过。"
      printf '\n[跳过] %s | 已安装：%s\n' "$id" "${ITEM_CHECK[$id]}" >>"$ONEKEY_LOG_FILE"
      skipped=$((skipped + 1))
      continue
    fi

    if (( dry_run == 1 )); then
      _print_item_commands "$id"
      previewed=$((previewed + 1))
      continue
    fi

    local script="$ONEKEY_WORK_DIR/item-${id}.sh"
    local out_file="$ONEKEY_WORK_DIR/item-${id}.out"
    _make_item_script "$id" "$script"

    {
      printf '\n===== [%s] %s (%s) =====\n' "$group_label" "$name" "$id"
      printf -- '--- 命令 ---\n%s\n--- 输出 ---\n' "${ITEM_BODY[$id]}"
    } >>"$ONEKEY_LOG_FILE"

    set +e
    if (( UI_HAS_TTY == 1 )); then
      bash "$script" 2>&1 </dev/tty | tee "$out_file"
    else
      bash "$script" 2>&1 | tee "$out_file"
    fi
    rc=${PIPESTATUS[0]}
    set -e
    cat "$out_file" >>"$ONEKEY_LOG_FILE"

    if (( rc == 0 )); then
      log_ok "完成。"
      printf '[成功] %s\n' "$id" >>"$ONEKEY_LOG_FILE"
      ok=$((ok + 1))
    else
      log_err "失败（退出码 $rc）：[${group_label}] ${name}"
      printf '\n%s---- 失败输出末尾 ----%s\n' "$C_YELLOW" "$C_RESET" >&2
      tail -n 30 "$out_file" >&2
      log_err "完整日志：$ONEKEY_LOG_FILE"
      printf '[失败] %s | 退出码：%s\n' "$id" "$rc" >>"$ONEKEY_LOG_FILE"
      failed=1
      break
    fi
  done

  printf '\n%s============================================================%s\n' "$C_BOLD" "$C_RESET"
  if (( dry_run == 1 )); then
    log_ok "预览完成：将执行 ${previewed} 项，已安装跳过 ${skipped} 项，共 ${total} 项。"
    printf ' 日志：%s\n' "$ONEKEY_LOG_FILE"
    return 0
  fi

  if (( failed > 0 )); then
    log_err "执行中断：成功 ${ok} 项，已安装跳过 ${skipped} 项，失败 1 项。修复后可重新运行（已成功的项目会按检测命令自动跳过）。"
    printf ' 日志：%s\n' "$ONEKEY_LOG_FILE"
    return 1
  fi

  log_ok "全部完成：成功 ${ok} 项，已安装跳过 ${skipped} 项，共 ${total} 项。"
  printf ' 日志：%s\n' "$ONEKEY_LOG_FILE"
  return 0
}
