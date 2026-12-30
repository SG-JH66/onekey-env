# shellcheck shell=bash
# 配置注册表：config/*.sh 通过 add_group / add_item 把安装项登记到这里

declare -ga GROUP_ORDER=()
declare -gA GROUP_NAME=()
declare -gA GROUP_DESC=()
declare -gA GROUP_DEFAULT=()

declare -ga ITEM_ORDER=()
declare -gA ITEM_GROUP=()
declare -gA ITEM_NAME=()
declare -gA ITEM_DESC=()
declare -gA ITEM_CHECK=()
declare -gA ITEM_DEFAULT=()
declare -gA ITEM_BODY=()

registry_reset() {
  GROUP_ORDER=()
  GROUP_NAME=()
  GROUP_DESC=()
  GROUP_DEFAULT=()
  ITEM_ORDER=()
  ITEM_GROUP=()
  ITEM_NAME=()
  ITEM_DESC=()
  ITEM_CHECK=()
  ITEM_DEFAULT=()
  ITEM_BODY=()
}

# add_group <ID> <显示名称> <说明> <默认勾选 on|off>
add_group() {
  local id="${1-}" name="${2-}" desc="${3-}" default="${4:-off}"
  valid_id "$id" || die "config/groups.sh: 非法分组 ID：'$id'（只允许小写字母、数字、. _ -）"
  [[ -n "$name" ]] || die "config/groups.sh: 分组 $id 的名称不能为空"
  if [[ -n "${GROUP_NAME[$id]+x}" ]]; then
    die "config/groups.sh: 分组 ID 重复：$id"
  fi
  if [[ "$default" != "on" && "$default" != "off" ]]; then
    die "config/groups.sh: 分组 $id 的默认值只能是 on 或 off，当前为 '$default'"
  fi
  GROUP_ORDER+=("$id")
  GROUP_NAME[$id]="$name"
  GROUP_DESC[$id]="$desc"
  GROUP_DEFAULT[$id]="$default"
}

# add_item <分组ID> <安装项ID> <名称> <说明> <已安装检测命令|-|> <默认勾选 on|off>
# 命令正文从标准输入（here-doc）读入，例如：
#   add_item radar livox-sdk2 "Livox SDK2" "源码编译" 'ldconfig -p | grep -q livox' off <<'EOF'
#   sudo apt-get update
#   EOF
add_item() {
  local group="${1-}" id="${2-}" name="${3-}" desc="${4-}" check="${5:--}" default="${6:-off}"
  valid_id "$id" || die "config/${ONEKEY_ARCH}.sh: 非法安装项 ID：'$id'（只允许小写字母、数字、. _ -）"
  [[ -n "${GROUP_NAME[$group]+x}" ]] || die "config/${ONEKEY_ARCH}.sh: 安装项 $id 引用了未定义的分组 '$group'"
  [[ -n "$name" ]] || die "config/${ONEKEY_ARCH}.sh: 安装项 $id 的名称不能为空"
  [[ "$default" == "on" || "$default" == "off" ]] || die "config/${ONEKEY_ARCH}.sh: 安装项 $id 的默认值只能是 on 或 off，当前为 '$default'"
  if [[ -n "${ITEM_NAME[$id]+x}" ]]; then
    die "config/${ONEKEY_ARCH}.sh: 安装项 ID 重复：$id"
  fi

  local body=""
  body="$(cat)"
  if [[ -z "${body//[[:space:]]/}" ]]; then
    die "config/${ONEKEY_ARCH}.sh: 安装项 $id 的命令正文为空（检查 add_item 参数续行中间是否夹了 # 注释，或缺少 <<'EOF' ... EOF）"
  fi

  ITEM_ORDER+=("$id")
  ITEM_GROUP[$id]="$group"
  ITEM_NAME[$id]="$name"
  ITEM_DESC[$id]="$desc"
  ITEM_CHECK[$id]="$check"
  ITEM_DEFAULT[$id]="$default"
  ITEM_BODY[$id]="$body"
}

# 按配置中出现的顺序输出某个分组下的安装项 ID，每行一个
items_in_group() {
  local group="$1" id
  for id in "${ITEM_ORDER[@]}"; do
    if [[ "${ITEM_GROUP[$id]}" == "$group" ]]; then
      printf '%s\n' "$id"
    fi
  done
  return 0
}

# 读取 config/groups.sh 和 config/<arch>.sh
# 用法：load_arch_config x86_64
load_arch_config() {
  local arch="$1" groups_file config_file
  ONEKEY_ARCH="$arch"
  groups_file="$ONEKEY_CONFIG_DIR/groups.sh"
  config_file="$ONEKEY_CONFIG_DIR/${arch}.sh"

  [[ -r "$groups_file" ]] || die "找不到分组配置：$groups_file"
  [[ -r "$config_file" ]] || die "找不到架构配置：$config_file"

  registry_reset
  # shellcheck disable=SC1090
  source "$groups_file"
  # shellcheck disable=SC1090
  source "$config_file"

  (( ${#GROUP_ORDER[@]} > 0 )) || die "配置中没有定义任何分组"
  (( ${#ITEM_ORDER[@]} > 0 )) || die "架构 $arch 的配置中没有定义任何安装项"
}
