# shellcheck shell=bash
# 终端交互界面：
#   默认使用 whiptail（方向键 + 空格勾选 + 回车确认）
#   没有 whiptail 时自动回退到纯文本编号菜单（ONEKEY_UI=plain 可强制使用）
#
# 所有 ui_* 函数的返回约定：
#   0  = 确认/选中，结果放在全局变量 UI_RESULT
#   1  = 用户取消（Esc / q / Ctrl-C 以外的非零返回）
#   2  = 其他错误/取消（yesno 的取消）

UI_BACKEND="plain"
UI_HAS_TTY=0
UI_RESULT=""
UI_TITLE="onekey-env 一键环境安装"
UI_BACKTITLE=" onekey-env · 雷达 / 视觉环境一键配置 "
UI_WIDTH=78
UI_HEIGHT=22

ui_init() {
  UI_HAS_TTY=0
  if ( : </dev/tty ) 2>/dev/null; then
    UI_HAS_TTY=1
  fi

  case "${ONEKEY_UI:-auto}" in
    whiptail)
      have whiptail || die "ONEKEY_UI=whiptail，但系统未安装 whiptail（sudo apt-get install -y whiptail）"
      UI_BACKEND="whiptail"
      ;;
    plain)
      UI_BACKEND="plain"
      ;;
    auto)
      if (( UI_HAS_TTY == 1 )) && have whiptail && [[ "${TERM:-dumb}" != "dumb" ]]; then
        UI_BACKEND="whiptail"
      else
        UI_BACKEND="plain"
      fi
      ;;
    *)
      die "未知的 ONEKEY_UI=${ONEKEY_UI}（可选：auto / whiptail / plain）"
      ;;
  esac
}

# 交互模式必须先有终端；如果脚本是 curl | bash 启动的，把 stdin 接回终端
ui_require_tty() {
  if (( UI_HAS_TTY != 1 )); then
    die "当前没有可交互终端。请用 --groups/--items/--all 配合 --yes 非交互运行，或查看 --help"
  fi
  if [[ "$UI_BACKEND" == "whiptail" ]] && ! have whiptail; then
    die "系统未安装 whiptail。请执行：sudo apt-get install -y whiptail"
  fi
  if [[ ! -t 0 ]]; then
    exec </dev/tty 2>/dev/null || die "无法把标准输入接回终端 /dev/tty"
  fi
}

ui_clear() {
  if (( UI_HAS_TTY == 1 )) && [[ "${TERM:-dumb}" != "dumb" ]]; then
    clear 2>/dev/null || true
  fi
}

# 调起 whiptail，把结果（--output-fd 3）写入临时文件再读回 UI_RESULT
_ui_wt_run() {
  local out_file rc
  out_file="$(mktemp "${TMPDIR:-/tmp}/onekey-ui.XXXXXX")" || return 2
  if whiptail --title "$UI_TITLE" --backtitle "$UI_BACKTITLE" --clear --output-fd 3 \
      "$@" 3>"$out_file" </dev/tty >/dev/tty 2>&1; then
    rc=0
  else
    rc=$?
  fi
  UI_RESULT="$(cat "$out_file" 2>/dev/null || true)"
  rm -f "$out_file"
  return "$rc"
}

# ui_menu <提示文字> <默认tag|""> <tag> <说明> [tag 说明 ...]
ui_menu() {
  local prompt="$1" default_tag="$2"
  shift 2

  if [[ "$UI_BACKEND" == "whiptail" ]]; then
    local -a args=()
    if [[ -n "$default_tag" ]]; then
      args+=(--default-item "$default_tag")
    fi
    local count=$(( $# / 2 ))
    local height=$(( count + 12 ))
    (( height > UI_HEIGHT )) && height=$UI_HEIGHT
    (( height < 14 )) && height=14
    if _ui_wt_run "${args[@]}" --menu "$prompt" "$height" "$UI_WIDTH" "$count" "$@"; then
      return 0
    else
      return 1
    fi
  fi

  _ui_plain_menu "$prompt" "$default_tag" "$@"
}

_ui_plain_menu() {
  local prompt="$1" default_tag="$2"
  shift 2
  local -a tags=() descs=()
  while (( $# >= 2 )); do
    tags+=("$1"); descs+=("$2"); shift 2
  done
  local count=${#tags[@]}

  while :; do
    printf '\n%s\n' "$prompt"
    local i mark
    for (( i = 0; i < count; i++ )); do
      mark="  "
      [[ "${tags[$i]}" == "$default_tag" ]] && mark="* "
      printf '  %s%d) %s  [%s]\n' "$mark" "$((i + 1))" "${descs[$i]}" "${tags[$i]}"
    done
    if [[ -n "$default_tag" ]]; then
      printf '请输入序号（直接回车=默认 %s，q=取消）: ' "$default_tag"
    else
      printf '请输入序号（q=取消）: '
    fi
    local input
    if ! IFS= read -r input; then
      printf '\n'
      return 1
    fi
    input="$(trim "$input")"
    case "$input" in
      q|Q) return 1 ;;
      "")
        if [[ -n "$default_tag" ]]; then
          UI_RESULT="$default_tag"
          return 0
        fi
        printf '请输入 1-%d 的序号。\n' "$count"
        ;;
      *[!0-9]*)
        printf '无效输入：%s\n' "$input"
        ;;
      *)
        if (( input >= 1 && input <= count )); then
          UI_RESULT="${tags[$((input - 1))]}"
          return 0
        fi
        printf '序号超出范围（1-%d）。\n' "$count"
        ;;
    esac
  done
}

# ui_checklist <提示文字> <tag> <说明> <on|off> [tag 说明 on|off ...]
# 结果：UI_RESULT 为选中的 tag，每行一个（可能为空字符串）
ui_checklist() {
  local prompt="$1"
  shift

  if [[ "$UI_BACKEND" == "whiptail" ]]; then
    local count=$(( $# / 3 ))
    local height=$(( count + 12 ))
    (( height > UI_HEIGHT )) && height=$UI_HEIGHT
    (( height < 14 )) && height=14
    local list_height=$count
    (( list_height > 12 )) && list_height=12
    if _ui_wt_run --ok-button "下一步" --cancel-button "取消" --separate-output \
        --checklist "$prompt" "$height" "$UI_WIDTH" "$list_height" "$@"; then
      return 0
    else
      return 1
    fi
  fi

  _ui_plain_checklist "$prompt" "$@"
}

_ui_plain_checklist() {
  local prompt="$1"
  shift
  local -a tags=() descs=() defaults=() states=()
  while (( $# >= 3 )); do
    tags+=("$1"); descs+=("$2"); defaults+=("$3"); shift 3
  done
  states=("${defaults[@]}")
  local count=${#tags[@]}

  while :; do
    printf '\n%s\n' "$prompt"
    local i mark
    for (( i = 0; i < count; i++ )); do
      mark=" "
      [[ "${states[$i]}" == "on" ]] && mark="x"
      printf '  [%s] %d) %s  (%s)\n' "$mark" "$((i + 1))" "${descs[$i]}" "${tags[$i]}"
    done
    printf '输入序号切换勾选（空格/逗号分隔）；a=全选 n=全不选 d=恢复默认；直接回车确认，q=取消: '
    local input
    if ! IFS= read -r input; then
      printf '\n'
      return 1
    fi
    input="${input//,/ }"
    input="$(trim "$input")"

    if [[ -z "$input" ]]; then
      UI_RESULT=""
      for (( i = 0; i < count; i++ )); do
        if [[ "${states[$i]}" == "on" ]]; then
          UI_RESULT+="${tags[$i]}"$'\n'
        fi
      done
      UI_RESULT="${UI_RESULT%$'\n'}"
      return 0
    fi

    local -a tokens=()
    read -ra tokens <<<"$input" || true
    local token
    for token in "${tokens[@]}"; do
      case "$token" in
        q|Q) return 1 ;;
        a|A) for (( i = 0; i < count; i++ )); do states[$i]="on"; done ;;
        n|N) for (( i = 0; i < count; i++ )); do states[$i]="off"; done ;;
        d|D) states=("${defaults[@]}") ;;
        *[!0-9]*|"")
          printf '无效输入：%s（已忽略）\n' "$token"
          ;;
        *)
          if (( token >= 1 && token <= count )); then
            if [[ "${states[$((token - 1))]}" == "on" ]]; then
              states[$((token - 1))]="off"
            else
              states[$((token - 1))]="on"
            fi
          else
            printf '序号超出范围：%s（已忽略）\n' "$token"
          fi
          ;;
      esac
    done
  done
}

# ui_yesno <提示文字> [确认按钮文字] [取消按钮文字]
ui_yesno() {
  local prompt="$1" yes_label="${2:-是}" no_label="${3:-否}"

  if [[ "$UI_BACKEND" == "whiptail" ]]; then
    if _ui_wt_run --yes-button "$yes_label" --no-button "$no_label" --yesno "$prompt" 16 "$UI_WIDTH"; then
      return 0
    else
      local rc=$?
      (( rc == 1 )) && return 1
      return 2
    fi
  fi

  local hint="[y/N]"
  printf '\n%s\n确认？%s（y=确认，直接回车或 n=取消）: ' "$prompt" "$hint"
  local input
  if ! IFS= read -r input; then
    printf '\n'
    return 2
  fi
  input="$(trim "$input")"
  case "${input,,}" in
    y|yes) return 0 ;;
    n|no|"") return 1 ;;
    *) return 1 ;;
  esac
}

# ui_msgbox <提示文字>
ui_msgbox() {
  local prompt="$1"
  if [[ "$UI_BACKEND" == "whiptail" ]]; then
    _ui_wt_run --msgbox "$prompt" 14 "$UI_WIDTH" || true
    return 0
  fi
  printf '\n%s\n' "$prompt"
  if (( UI_HAS_TTY == 1 )); then
    printf '按回车继续...'
    IFS= read -r _ || true
  fi
}
