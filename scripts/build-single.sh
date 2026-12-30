#!/usr/bin/env bash
# 把 install.sh + lib/ + config/ 打包成单个可直接分发的脚本
# 用法：./scripts/build-single.sh [输出路径]   默认 dist/onekey-env.sh
set -Eeuo pipefail

ROOT="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/dist/onekey-env.sh}"
OUT_DIR="$(dirname -- "$OUT")"
mkdir -p "$OUT_DIR"
OUT="$(cd -P -- "$OUT_DIR" && pwd)/$(basename -- "$OUT")"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/onekey-build.XXXXXX")"
trap 'rm -rf -- "$TMP_DIR"' EXIT
PAYLOAD_B64="$TMP_DIR/payload.b64"

tar -czf - -C "$ROOT" install.sh lib config | base64 -w0 >"$PAYLOAD_B64"

{
  cat <<'HEADER'
#!/usr/bin/env bash
# onekey-env 单文件版（由 scripts/build-single.sh 自动生成，请勿直接修改）
# 用法：bash onekey-env.sh [install.sh 的参数]
#       curl -fsSL <地址>/onekey-env.sh | bash
#       curl -fsSL <地址>/onekey-env.sh | bash -s -- --all --dry-run
set -Eeuo pipefail

_pkg_dir="$(mktemp -d "${TMPDIR:-/tmp}/onekey-env-pkg.XXXXXX")" || exit 1
_pkg_tar="$_pkg_dir/payload.tar.gz"
_cleanup_pkg() { rm -rf -- "${_pkg_dir:-}"; }
trap '_cleanup_pkg' EXIT

base64 -d >"$_pkg_tar" <<'ONEKEY_PAYLOAD_EOF'
HEADER
  cat "$PAYLOAD_B64"
  cat <<'FOOTER'

ONEKEY_PAYLOAD_EOF

tar -xzf "$_pkg_tar" -C "$_pkg_dir" || { echo "onekey-env: 解压内置安装包失败" >&2; exit 1; }
rm -f "$_pkg_tar"

_rc=0
bash "$_pkg_dir/install.sh" "$@" || _rc=$?
exit "$_rc"
FOOTER
} >"$OUT"

chmod +x "$OUT"
printf '已生成单文件安装器：%s（%s）\n' "$OUT" "$(du -h "$OUT" | cut -f1)"
