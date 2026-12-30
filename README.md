# onekey-env 使用说明

Ubuntu 22.04 雷达 / 视觉环境一键安装脚本。自动识别主机架构（`x86_64` / `aarch64`），通过终端菜单勾选要安装的项目，按架构执行对应的安装命令。

#### 一键安装指令

```
curl -fsSL https://github.com/SG-JH66/onekey-env/releases/latest/download/onekey-env.sh | bash
```



## 环境要求

- Ubuntu 22.04
- 使用普通用户运行（脚本内部按需调用 `sudo`），不要直接 `sudo ./install.sh`
- `whiptail` 用于交互菜单（一般系统自带；没有时会自动回退到纯文本编号菜单）

## 快速开始

```bash
chmod +x install.sh

./install.sh --list                   # 查看当前架构有哪些安装项、是否已安装
./install.sh --all --dry-run --force  # 只预览将执行的命令，不安装
./install.sh                          # 交互式安装
```

交互操作：**方向键**移动，**空格**勾选/取消，**回车**确认，**Esc** 取消退出。
流程为：确认架构 → 选择环境类别 → 逐类别勾选安装项 → 汇总确认 → 执行。
已安装的项目会自动跳过；某项失败会立即停止并提示日志位置，修复后重新运行即可。

## 常用命令

```bash
./install.sh --groups radar,vision --yes              # 安装指定分组的全部项目
./install.sh --items radar-livox-sdk2,vision-config --yes   # 安装指定项目
./install.sh --all --yes                              # 安装当前架构全部项目
./install.sh --arch aarch64 --list                    # 查看 ARM 架构的安装项
./install.sh --arch aarch64 --all --dry-run --force   # 预览 ARM 架构的全部命令
```

| 选项 | 说明 |
|---|---|
| `--arch <auto\|x86_64\|aarch64>` | 指定架构，默认自动识别 |
| `--groups a,b` | 按分组选择（组内全部项目） |
| `--items id,id` | 按项目 ID 选择，可与 `--groups` 同时使用 |
| `--all` | 选择全部项目 |
| `--yes`, `-y` | 配合上面三个选项跳过确认 |
| `--dry-run` | 只打印命令不执行 |
| `--force` | 忽略“已安装”检测，强制重跑 |
| `--list` | 列出安装项及安装状态 |
| `-h`, `--help` | 查看完整帮助 |

## 自定义安装项

- 分组定义在 `config/groups.sh`（`add_group`）
- 安装项定义在 `config/x86_64.sh` 和 `config/aarch64.sh`（`add_item`）

```bash
add_item <分组ID> <项目ID> <名称> <说明> <检测命令|-> <默认勾选 on|off> <<'EOF'
# 这里写要执行的 shell 命令
EOF
```

- 检测命令返回 0 表示已安装，之后会跳过；写 `-` 表示每次执行
- 命令在独立 bash 中执行，任何一步失败都会停止
- 修改 `config/` 后无需改其他文件；用 `--dry-run` 确认无误，建议先在 `off` 状态下测试

## 打包成单文件

```bash
./scripts/build-single.sh              # 生成 dist/onekey-env.sh

bash dist/onekey-env.sh                # 直接运行
curl -fsSL https://你的地址/onekey-env.sh | bash
curl -fsSL https://你的地址/onekey-env.sh | bash -s -- --all --dry-run
```

每次修改 `config/*.sh` 后需要重新打包并上传。

## 日志与缓存

- 日志：`~/.local/state/onekey-env/logs/latest.log`（每次运行另有独立日志文件）
- 缓存：`~/.cache/onekey-env/`

## 注意事项

- 仅支持 Ubuntu 22.04
- `config/` 中的安装命令是按常见流程编写的示例，正式使用前请按自己的硬件和网络环境核对
- `--arch` 只是切换配置文件，在 x86 上指定 `aarch64` 不会模拟 ARM 环境
