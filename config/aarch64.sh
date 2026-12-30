# ============================================================
# aarch64 / arm64（ARM 64 位，如 Jetson Orin、瑞芯微、鲲鹏等）安装项配置
# 系统目标：Ubuntu 22.04 (jammy)
# ------------------------------------------------------------
# 用法与 x86_64.sh 完全一致，本文件只放 ARM 架构要执行的命令。
# 两个文件中的安装项 ID 可以相同也可以不同（例如 x86 用 vision-realsense，
# ARM 用 vision-realsense-src），你在各自文件里独立维护即可。
#
#   add_item <分组ID> <安装项ID> <名称> <说明> <检测命令|-|> <默认勾选 on|off> <<'EOF'
#   命令...
#   EOF
#   可用分组：fisher / udev / base / radar / vision（见 groups.sh）
#
# 可用的环境变量：$HOME、$ONEKEY_CACHE_DIR（持久缓存）、$ONEKEY_ARCH
# ============================================================

# ---------- 鱼香ROS 工具箱（独立交互菜单，检测写 - 表示每次都可以打开） ----------

add_item fisher fish_install \
  "鱼香ROS 一键工具箱" \
  "启动鱼香ROS菜单：换源/ROS/常用软件" \
  '-' \
  on <<'EOF'
wget http://fishros.com/install -O fishros && . fishros
EOF

add_item fisher ssh \
  "Nomachine" \
  "远程连接软件（NoMachine 9.8.2）" \
  'dpkg -s nomachine >/dev/null 2>&1' \
  on <<'EOF'
mkdir -p "$ONEKEY_CACHE_DIR/src"
cd "$ONEKEY_CACHE_DIR/src"
wget -O nomachine_9.8.2_1_arm64.deb \
  https://github.com/DashBear/nomachine-9.8.2-archive/releases/download/NoMachine_9.8.2/nomachine_9.8.2_1_arm64.deb
# 用 apt 安装本地 deb，自动补齐依赖（dpkg -i 缺依赖会直接失败）
sudo apt-get install -y ./nomachine_9.8.2_1_arm64.deb
EOF


# ---------- 基础环境 ----------

add_item base base-tools \
  "基础工具链" \
  "git、编译工具、CMake、Python venv" \
  'for c in git curl wget gcc g++ make cmake pkg-config python3; do command -v "$c" >/dev/null 2>&1 || exit 1; done; python3 -c "import venv, ensurepip" >/dev/null 2>&1 && python3 -m pip --version >/dev/null 2>&1' \
  on <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -o Acquire::Retries=3
sudo apt-get install -y --no-install-recommends \
  git curl wget ca-certificates build-essential cmake pkg-config \
  python3 python3-pip python3-venv python3-dev \
  software-properties-common lsb-release gnupg
EOF

add_item base base_update \
  "基础系统配置" \
  "更新系统内核、显卡驱动（Jetson 走 L4T 仓库）" \
  '-' \
  on <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -o Acquire::Retries=3

# Jetson 使用 NVIDIA L4T 定制内核/驱动，不能装通用 linux-generic-hwe（可能导致无法启动）
if [ -f /etc/nv_tegra_release ] || command -v nvpmodel >/dev/null 2>&1 || dpkg -s nvidia-l4t-core >/dev/null 2>&1; then
  echo "检测到 Jetson / L4T，通过 NVIDIA 仓库升级内核与驱动..."
  sudo apt-get full-upgrade -y
else
  sudo apt-get install -y --install-recommends linux-generic-hwe-22.04
  sudo apt-get install -y ubuntu-drivers-common
  sudo ubuntu-drivers autoinstall
fi
EOF

add_item base base-system_host \
  "系统服务配置" \
  "热点开机自启动" \
  '-' \
  on <<'EOF'
export DEBIAN_FRONTEND=noninteractive
# 热点使用 ipv4.method shared，需要 NetworkManager 的 dnsmasq(8) 支持
sudo apt-get update
sudo apt-get install -y --no-install-recommends dnsmasq-base

if ! command -v nmcli >/dev/null 2>&1; then
  echo "未找到 nmcli，请确认主机已安装并启用 NetworkManager" >&2
  exit 1
fi

# 可手动指定无线网卡名（如 wlan0、wlP1p1s0）；留空则自动探测第一块 Wi-Fi 网卡
IFNAME=""
SSID="titr-6"
PASSWORD="66666666"   # 至少 8 位

if [ -z "$IFNAME" ]; then
  IFNAME="$(nmcli -t -f DEVICE,TYPE device 2>/dev/null | awk -F: '$2=="wifi" {print $1; exit}')"
fi
if [ -z "$IFNAME" ] || [ ! -d "/sys/class/net/$IFNAME" ]; then
  echo "找不到无线网卡（IFNAME='$IFNAME'），请修改脚本里的 IFNAME" >&2
  exit 1
fi
echo "使用无线网卡：$IFNAME"

# 若连接不存在则创建；存在则跳过创建直接修改
if ! nmcli -t -f NAME connection show | grep -qx "Hotspot"; then
  sudo nmcli connection add type wifi ifname "$IFNAME" con-name Hotspot \
    autoconnect yes ssid "$SSID"
fi

# 配置为热点模式（AP），并设置密码
sudo nmcli connection modify Hotspot 802-11-wireless.ssid "$SSID"
sudo nmcli connection modify Hotspot connection.interface-name "$IFNAME"
sudo nmcli connection modify Hotspot 802-11-wireless.mode ap
sudo nmcli connection modify Hotspot 802-11-wireless.band bg
sudo nmcli connection modify Hotspot wifi-sec.key-mgmt wpa-psk
sudo nmcli connection modify Hotspot wifi-sec.psk "$PASSWORD"
sudo nmcli connection modify Hotspot ipv4.method shared
sudo nmcli connection modify Hotspot connection.autoconnect yes

# 创建 systemd 服务，确保 NetworkManager 就绪后主动拉起热点
sudo tee /etc/systemd/system/jetson-hotspot.service > /dev/null <<'UNIT'
[Unit]
Description=Jetson WiFi Hotspot Auto Start
After=NetworkManager.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/bin/nmcli connection up Hotspot
Restart=on-failure
RestartSec=5
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT

sudo systemctl daemon-reload
sudo systemctl enable jetson-hotspot.service
sudo systemctl restart jetson-hotspot.service
EOF


add_item base base-system_fan \
   "Jetson 风扇与性能模式开机服务" \
  "systemd oneshot：nvpmodel -m 0 + jetson_clocks --fan" \
  'test -x /usr/local/bin/jetson_fan.sh && test -f /etc/systemd/system/jetson-fan.service && systemctl is-enabled jetson-fan.service >/dev/null 2>&1' \
  off <<'OUTER_EOF'
# 依赖检查
if ! command -v nvpmodel >/dev/null 2>&1; then
  echo "未找到 nvpmodel，本机可能不是 Jetson 或 JetPack 未完整安装" >&2
  exit 1
fi
if ! command -v jetson_clocks >/dev/null 2>&1; then
  echo "未找到 jetson_clocks，请确认 JetPack 已安装 nvidia-l4t-tools" >&2
  exit 1
fi

# ---------- 1. 创建执行脚本 ----------
sudo tee /usr/local/bin/jetson_fan.sh >/dev/null <<'FAN_SCRIPT_EOF'
#!/bin/bash
# 等待多用户阶段稳定，再切性能模式和风扇满转
sleep 5

# -m 0 通常为 MAXN（最高性能模式），按板子型号可能不同
nvpmodel -m 0 || true
jetson_clocks --fan || true
FAN_SCRIPT_EOF

sudo chmod +x /usr/local/bin/jetson_fan.sh

# ---------- 2. 创建 systemd 服务 ----------
# 注意：不能同时写 After=multi-user.target 和 WantedBy=multi-user.target，
# 否则会形成启动顺序环（systemd 会直接丢弃该服务的启动任务）。脚本里已有 sleep 5 等待。
sudo tee /etc/systemd/system/jetson-fan.service >/dev/null <<'FAN_SERVICE_EOF'
[Unit]
Description=Jetson Fan and Performance Setup
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/jetson_fan.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
FAN_SERVICE_EOF

# ---------- 3. 启用并立即测试一次 ----------
sudo systemctl daemon-reload
sudo systemctl enable jetson-fan.service
sudo systemctl start jetson-fan.service
OUTER_EOF



# ---------- 雷达环境 ----------

add_item radar radar-livox-sdk2 \
  "Livox SDK2" \
  "Livox Mid-360 等雷达底层 SDK（源码）" \
  'ldconfig -p 2>/dev/null | grep -q livox_lidar_sdk' \
  on <<'EOF'
sudo apt-get update
sudo apt-get install -y git cmake build-essential

mkdir -p "$ONEKEY_CACHE_DIR/src"
cd "$ONEKEY_CACHE_DIR/src"
rm -rf Livox-SDK2
git clone --depth 1 https://github.com/Livox-SDK/Livox-SDK2.git
cd Livox-SDK2
mkdir -p build
cd build
cmake ..
make -j$(nproc)
sudo make install
sudo ldconfig
EOF

add_item radar radar-pcd-tools \
  "点云与调试工具" \
  "PCL 点云库、pcl-tools、网络调试工具" \
  'dpkg -s libpcl-dev >/dev/null 2>&1 && command -v pcl_viewer >/dev/null 2>&1' \
  off <<'EOF'
sudo apt-get update
sudo apt-get install -y libpcl-dev pcl-tools net-tools tcpdump
EOF

add_item radar radar-nav2-stack \
  "Nav2 + PCL + g2o + STVL" \
  "导航栈所需的 ROS 2 Humble 二进制包" \
  'dpkg -s ros-humble-navigation2 ros-humble-nav2-bringup ros-humble-pcl-ros ros-humble-pcl-conversions ros-humble-tf2-ros ros-humble-tf2-sensor-msgs ros-humble-libg2o ros-humble-spatio-temporal-voxel-layer >/dev/null 2>&1' \
  on <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  ros-humble-navigation2 \
  ros-humble-nav2-bringup \
  libasio-dev \
  ros-humble-pcl-ros \
  ros-humble-pcl-conversions \
  ros-humble-tf2-ros \
  ros-humble-tf2-sensor-msgs \
  ros-humble-libg2o \
  ros-humble-spatio-temporal-voxel-layer
EOF

add_item radar radar-arm-slam-deps \
  "ARM SLAM 编译依赖（Ceres/Sophus/GTSAM）" \
  "fast_lio/point_lio 在 ARM 上源码编译时用" \
  'dpkg -s libceres-dev >/dev/null 2>&1 && { test -f /usr/local/include/gtsam/geometry/Pose3.h || test -f /usr/include/gtsam/geometry/Pose3.h; } && { test -f /usr/local/include/sophus/se3.hpp || test -f /usr/include/sophus/se3.hpp; }' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update

# Ceres / Eigen 等 apt 有现成包；Ubuntu 22.04 没有 libgtsam-dev / libsophus-dev，需要源码编译
sudo apt-get install -y --no-install-recommends \
  libceres-dev libeigen3-dev \
  libgoogle-glog-dev libgflags-dev libatlas-base-dev libabsl-dev \
  libboost-all-dev git cmake build-essential

mkdir -p "$ONEKEY_CACHE_DIR/src"
cd "$ONEKEY_CACHE_DIR/src"

# GTSAM 4.2.0（apt 源里没有 libgtsam-dev）
if [ ! -f /usr/local/include/gtsam/geometry/Pose3.h ] && [ ! -f /usr/include/gtsam/geometry/Pose3.h ]; then
  rm -rf gtsam
  git clone --depth 1 --branch 4.2.0 https://github.com/borglab/gtsam.git
  cd gtsam
  mkdir -p build && cd build
  cmake .. -DCMAKE_BUILD_TYPE=Release \
    -DGTSAM_BUILD_EXAMPLES_ALWAYS=OFF \
    -DGTSAM_BUILD_TESTS=OFF \
    -DGTSAM_BUILD_UNSTABLE=OFF \
    -DGTSAM_BUILD_TIMING_ALWAYS=OFF \
    -DGTSAM_WITH_TBB=OFF \
    -DGTSAM_USE_SYSTEM_EIGEN=ON
  make -j2
  sudo make install
  sudo ldconfig
  cd "$ONEKEY_CACHE_DIR/src"
fi

# Sophus：header-only，固定到与 gcc 11 / C++17 兼容的 1.22.10
if [ ! -f /usr/local/include/sophus/se3.hpp ] && [ ! -f /usr/include/sophus/se3.hpp ]; then
  rm -rf Sophus
  git clone --depth 1 --branch 1.22.10 https://github.com/strasdat/Sophus.git
  cd Sophus
  mkdir -p build && cd build
  cmake .. -DCMAKE_BUILD_TYPE=Release -DBUILD_SOPHUS_TESTS=OFF
  make -j2
  sudo make install
  sudo ldconfig
fi
EOF

# ---------- 视觉环境 ----------

add_item vision vision-camera-tools \
  "D435依赖包" \
  "Jetson 源码编译 librealsense（jetsonhacks 脚本）" \
  'test -f /usr/local/lib/librealsense2.so && test -x /usr/local/bin/rs-enumerate-devices' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update
sudo apt-get install -y git ca-certificates

# 说明：ARM64 上没有可用的 librealsense2-dev / librealsense2-dkms apt 包，
# 由 jetsonhacks 的 buildLibrealsense.sh 从源码编译安装到 /usr/local，并自动写入 udev 规则。
REPO_DIR="$ONEKEY_CACHE_DIR/src/installRealSenseSDK"
mkdir -p "$ONEKEY_CACHE_DIR/src"
rm -rf "$REPO_DIR"
git clone --depth 1 https://github.com/jetsonhacks/installRealSenseSDK.git "$REPO_DIR"
cd "$REPO_DIR"

# 脚本开头有 "Press any key to continue" 交互提示，重定向 stdin 避免卡住；
# -j2 限制 Jetson 编译并发，避免内存不足。
sudo -v || true
bash ./buildLibrealsense.sh -j2 </dev/null

# librealsense 已由脚本安装并配置 udev 规则，这里把当前用户加入设备权限组
TARGET_USER="${SUDO_USER:-$USER}"
for g in plugdev video; do
  getent group "$g" >/dev/null 2>&1 && sudo usermod -aG "$g" "$TARGET_USER"
done
EOF

add_item vision dk-arm64 \
  "DK (ARM64)" \
  "libk4a1.4 + k4a-tools" \
  'dpkg -s libk4a1.4 >/dev/null 2>&1 && command -v k4aviewer >/dev/null 2>&1 && test -f /etc/udev/rules.d/99-k4a.rules' \
  off <<'OUTER_EOF'
export DEBIAN_FRONTEND=noninteractive

command -v curl >/dev/null 2>&1 && command -v gpg >/dev/null 2>&1 || {
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends curl ca-certificates gnupg
}

echo 'libk4a1.4 libk4a1.4/accepted-eula-hash string 0f5d5c5de396e4fee4c0753a21fee0c1ed726cf0316204edda484f08cb266d76' | sudo debconf-set-selections
echo 'libk4a1.4 libk4a1.4/accept-eula boolean true' | sudo debconf-set-selections

sudo mkdir -p /usr/share/keyrings
curl -sSL https://packages.microsoft.com/keys/microsoft.asc \
  | gpg --dearmor \
  | sudo tee /usr/share/keyrings/microsoft-prod.gpg > /dev/null

echo "deb [arch=arm64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] \
https://packages.microsoft.com/ubuntu/18.04/multiarch/prod bionic main" \
  | sudo tee /etc/apt/sources.list.d/microsoft-prod.list > /dev/null

sudo apt-get update

if sudo apt-get install -y --no-install-recommends \
      libk4a1.4 libk4a1.4-dev k4a-tools; then
  echo "✓ apt 安装 Azure Kinect SDK (ARM64) 成功"
else
  echo "apt 源不可用，回退手动 dpkg 流程..." >&2


  mkdir -p "$ONEKEY_CACHE_DIR/src/kinect-arm64"
  cd "$ONEKEY_CACHE_DIR/src/kinect-arm64"

  wget -q https://packages.microsoft.com/ubuntu/18.04/multiarch/prod/pool/main/libk/libk4a1.4/libk4a1.4_1.4.1_arm64.deb || true
  wget -q https://packages.microsoft.com/ubuntu/18.04/multiarch/prod/pool/main/libk/libk4a1.4-dev/libk4a1.4-dev_1.4.1_arm64.deb || true
  wget -q https://packages.microsoft.com/ubuntu/18.04/multiarch/prod/pool/main/k/k4a-tools/k4a-tools_1.4.1_arm64.deb || true

  sudo dpkg -i libk4a1.4_1.4.1_arm64.deb
  sudo dpkg -i libk4a1.4-dev_1.4.1_arm64.deb
  sudo dpkg -i k4a-tools_1.4.1_arm64.deb
  sudo apt-get install -f -y
fi

sudo tee /etc/udev/rules.d/99-k4a.rules >/dev/null <<'K4A_RULES_EOF'
# Bus 002 Device 116: ID 045e:097a Microsoft Corp. - Generic Superspeed USB Hub
# Bus 001 Device 015: ID 045e:097b Microsoft Corp. - Generic USB Hub
# Bus 002 Device 118: ID 045e:097c Microsoft Corp. - Azure Kinect Depth Camera
# Bus 002 Device 117: ID 045e:097d Microsoft Corp. - Azure Kinect 4K Camera
# Bus 001 Device 016: ID 045e:097e Microsoft Corp. - Azure Kinect Microphone Array
BUS!="usb", ACTION!="add", SUBSYSTEM!="usb_device", GOTO="k4a_logic_rules_end"

ATTRS{idVendor}=="045e", ATTRS{idProduct}=="097a", MODE="0666", GROUP="plugdev"
ATTRS{idVendor}=="045e", ATTRS{idProduct}=="097b", MODE="0666", GROUP="plugdev"
ATTRS{idVendor}=="045e", ATTRS{idProduct}=="097c", MODE="0666", GROUP="plugdev"
ATTRS{idVendor}=="045e", ATTRS{idProduct}=="097d", MODE="0666", GROUP="plugdev"
ATTRS{idVendor}=="045e", ATTRS{idProduct}=="097e", MODE="0666", GROUP="plugdev"

LABEL="k4a_logic_rules_end"
K4A_RULES_EOF
sudo chmod 644 /etc/udev/rules.d/99-k4a.rules

TARGET_USER="${SUDO_USER:-$USER}"
for g in plugdev video dialout; do
  getent group "$g" >/dev/null 2>&1 && sudo usermod -aG "$g" "$TARGET_USER"
done

# ---------- 6. 重载 udev ----------
sudo udevadm control --reload-rules
sudo udevadm trigger
OUTER_EOF

add_item vision vision-k4a-wrapper-arm64 \
  "Orbbec K4A Wrapper v2.0.11 (ARM64)" \
  "优先官方 ARM64 发布包，不匹配则源码编译（Jetson 适用）" \
  'test -f /usr/local/lib/libk4a.so && test -f /usr/local/lib/libOrbbecSDK.so' \
  off <<'OUTER_EOF'
export DEBIAN_FRONTEND=noninteractive

# v2.x 的 Wrapper 已内置 OrbbecSDK v2，无需预先安装 libOrbbecSDK.so
WRAPPER_VER="v2.0.11"
WRAPPER_ZIP="OrbbecSDK_K4A_Wrapper_v2.0.11_arm64_202510221444.zip"
WRAPPER_URL="https://github.com/orbbec/OrbbecSDK-K4A-Wrapper/releases/download/v2.0.11/${WRAPPER_ZIP}"
WORK_DIR="$ONEKEY_CACHE_DIR/src/k4a-wrapper-arm64"

sudo apt-get update
sudo apt-get install -y --no-install-recommends unzip file ca-certificates wget

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# 1) 尝试官方 ARM64 预编译发布包（已下载则复用）
if [ ! -f "$WRAPPER_ZIP" ]; then
  wget -O "$WRAPPER_ZIP" "$WRAPPER_URL" || {
    rm -f "$WRAPPER_ZIP"
    echo "下载 $WRAPPER_ZIP 失败，可手动下载放到 $WORK_DIR 后重试" >&2
  }
fi

if [ -f "$WRAPPER_ZIP" ]; then
  rm -rf OrbbecSDK_K4A_Wrapper_*
  unzip -q -o "$WRAPPER_ZIP"

  # 兼容不同解压目录层级：找到 libk4a.so 所在目录
  LIB_DIR="$(find . -maxdepth 4 -name 'libk4a.so*' -printf '%h\n' 2>/dev/null | head -n1)"
  if [ -n "$LIB_DIR" ] && file "$LIB_DIR/libk4a.so" 2>/dev/null | grep -q 'ARM aarch64'; then
    PKG_ROOT="$(dirname "$LIB_DIR")"
    echo "从发布包安装 ARM64 K4A Wrapper：$PKG_ROOT"
    sudo cp -f "$LIB_DIR"/libk4a.so* /usr/local/lib/ 2>/dev/null || true
    sudo cp -f "$LIB_DIR"/libOrbbecSDK.so* /usr/local/lib/ 2>/dev/null || true
    if [ -d "$PKG_ROOT/bin" ]; then
      sudo cp -f "$PKG_ROOT/bin/"* /usr/local/bin/ 2>/dev/null || true
    fi
    if [ -d "$PKG_ROOT/include" ]; then
      sudo cp -rf "$PKG_ROOT/include/"* /usr/local/include/
    fi
    if [ -f "$PKG_ROOT/install.sh" ]; then
      ( cd "$PKG_ROOT" && sudo chmod +x install.sh && sudo ./install.sh )
    fi
    sudo ldconfig
    echo "✓ 从发布包安装 ARM64 K4A Wrapper 成功"
    exit 0
  else
    echo "发布包不可用或不是 ARM64 架构，切换为源码编译..." >&2
  fi
fi

# 2) 源码编译（原生 ARM64 编译，不能使用 cmake/toolchains/arm64-linux-gnu.cmake 交叉工具链）
echo "从源码编译 K4A Wrapper (ARM64)..."
sudo apt-get install -y --no-install-recommends \
  git cmake ninja-build build-essential \
  pkg-config libusb-1.0-0-dev libssl-dev libudev-dev \
  libgl1-mesa-dev libsoundio-dev libvulkan-dev \
  libx11-dev libxcursor-dev libxinerama-dev libxrandr-dev \
  mesa-common-dev uuid-dev

cd "$WORK_DIR"
rm -rf OrbbecSDK-K4A-Wrapper
git clone --depth 1 --branch "$WRAPPER_VER" \
  https://github.com/orbbec/OrbbecSDK-K4A-Wrapper.git
cd OrbbecSDK-K4A-Wrapper
git submodule update --init --recursive

mkdir -p build && cd build
cmake .. -GNinja -DCMAKE_BUILD_TYPE=Release
ninja -j2
sudo ninja install
sudo ldconfig

echo "✓ 源码编译安装 ARM64 K4A Wrapper 成功"
OUTER_EOF


# ---------- udev ----------
add_item udev udev_config \
  "串口规则" \
  "串口规则(具体端口号自己去查改)" \
  '-' \
  off <<'EOF'
sudo apt-get remove -y brltty || true
sudo apt-get purge -y brltty || true

sudo tee /etc/udev/rules.d/99-serial.rules >/dev/null <<'SERIAL_RULES_EOF'

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-5.1", SYMLINK+="ttyUSB_A", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-5.2", SYMLINK+="ttyUSB_B", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-5.3", SYMLINK+="ttyUSB_C", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-5.4", SYMLINK+="ttyUSB_D", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-8.1", SYMLINK+="ttyUSB_E", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-8.2", SYMLINK+="ttyUSB_F", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-8.3", SYMLINK+="ttyUSB_G", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-8.4", SYMLINK+="ttyUSB_H", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-7.1", SYMLINK+="ttyUSB_J", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-7.2", SYMLINK+="ttyUSB_I", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-7.3", SYMLINK+="ttyUSB_K", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyUSB*", KERNELS=="3-7.4", SYMLINK+="ttyUSB_L", MODE="0777"

SUBSYSTEM=="tty", KERNEL=="ttyACM*", KERNELS=="3-8.4:1.0", SYMLINK+="ttyACM_G", MODE="0777", ENV{ID_MM_DEVICE_IGNORE}="1"
SUBSYSTEM=="tty", KERNEL=="ttyACM*", KERNELS=="3-8.4:1.4", SYMLINK+="ttyACM_H", MODE="0777", ENV{ID_MM_DEVICE_IGNORE}="1"
SERIAL_RULES_EOF

sudo udevadm control --reload-rules
sudo udevadm trigger
EOF


