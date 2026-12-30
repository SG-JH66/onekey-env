# ============================================================
# x86_64（Intel / AMD 64 位）安装项配置
# 系统目标：Ubuntu 22.04 (jammy)
# ------------------------------------------------------------
# 新增/修改安装项：
#   add_item <分组ID> <安装项ID> <名称> <说明> <检测命令|-|> <默认勾选 on|off> <<'EOF'
#   这里写要执行的命令，一行一条，按顺序在同一个 bash 进程中执行
#   EOF
#
# 说明：
#   - 分组 ID 必须先在 config/groups.sh 里用 add_group 定义（当前：fisher / udev / base / radar / vision）
#   - 安装项 ID 只能用小写字母、数字、点、下划线、短横线，且不能与同文件重复
#   - 检测命令返回 0 表示“已安装”，之后会跳过；写 - 表示每次都执行
#   - 命令正文用单引号 here-doc（<<'EOF'），$HOME、$(...) 等会在执行时展开
#   - 可用的环境变量：$HOME、$ONEKEY_CACHE_DIR（持久缓存）、$ONEKEY_ARCH
#   - 下面命令是可直接替换的示例，请按你的雷达/相机型号、网络环境调整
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
wget -O nomachine_9.8.2_1_amd64.deb \
  https://github.com/DashBear/nomachine-9.8.2-archive/releases/download/NoMachine_9.8.2/nomachine_9.8.2_1_amd64.deb
# 用 apt 安装本地 deb，自动补齐依赖（dpkg -i 缺依赖会直接失败）
sudo apt-get install -y ./nomachine_9.8.2_1_amd64.deb
EOF

# ---------- 基础环境 ----------

add_item base base-tools \
  "基础工具链" \
  "git、编译工具、CMake、Python venv" \
  'for c in git curl wget gcc g++ make cmake pkg-config python3; do command -v "$c" >/dev/null 2>&1 || exit 1; done; python3 -c "import venv, ensurepip" >/dev/null 2>&1 && python3 -m pip --version >/dev/null 2>&1' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -o Acquire::Retries=3
sudo apt-get install -y --no-install-recommends \
  git curl wget ca-certificates build-essential cmake pkg-config \
  python3 python3-pip python3-venv python3-dev \
  software-properties-common lsb-release gnupg
EOF

add_item base base_update \
  "基础系统配置" \
  "更新系统内核、显卡驱动" \
  '-' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -o Acquire::Retries=3
sudo apt-get install -y --install-recommends linux-generic-hwe-22.04
sudo apt-get install -y ubuntu-drivers-common
sudo ubuntu-drivers autoinstall
EOF

add_item base base-system \
  "系统服务配置" \
  "热点开机自启动（雷神 titr-9：hostapd + dnsmasq）" \
  '-' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive

# 可在此直接修改热点参数
SSID="titr-9"
PASSWORD="999999999"                   # 至少 8 位
IFNAME="${ONEKEY_WIFI_IFACE:-wlo1}"    # 雷神主机无线网卡；不存在时自动探测第一块 Wi-Fi 网卡

# 脚本依赖 hostapd / dnsmasq / iw；没有 /etc/hostapd 目录时 tee 会直接失败
sudo apt-get update
sudo apt-get install -y --no-install-recommends hostapd dnsmasq-base iw

if [ ! -d "/sys/class/net/$IFNAME" ]; then
  IFNAME="$(iw dev 2>/dev/null | awk '$1=="Interface" {print $2; exit}')"
fi
if [ -z "$IFNAME" ] || [ ! -d "/sys/class/net/$IFNAME" ]; then
  echo "找不到无线网卡（IFNAME='$IFNAME'），请修改脚本里的 IFNAME" >&2
  exit 1
fi
AP_IFACE="${IFNAME}ap"
echo "使用无线网卡：$IFNAME，热点接口：$AP_IFACE"

sudo mkdir -p /etc/hostapd
sudo tee /etc/hostapd/titr-9-2g.conf >/dev/null <<HOSTAPD_CONF_EOF
interface=${AP_IFACE}
driver=nl80211
ssid=${SSID}
hw_mode=g
channel=6
country_code=CN
ieee80211d=1
ieee80211n=1
ht_capab=[HT20]
wmm_enabled=1
auth_algs=1
wpa=2
wpa_passphrase=${PASSWORD}
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
ieee80211w=0
HOSTAPD_CONF_EOF

sudo chmod 600 /etc/hostapd/titr-9-2g.conf

sudo tee /etc/dnsmasq-titr-9.conf >/dev/null <<DHCP_EOF
interface=${AP_IFACE}
bind-interfaces
port=0
dhcp-range=10.42.0.10,10.42.0.200,255.255.255.0,12h
dhcp-option=3,10.42.0.1
DHCP_EOF

# 说明：不使用 NetworkManager 的 Hotspot 连接，直接用独立虚拟接口 + hostapd + dnsmasq，
# 避免两套 AP 机制同时抢占同一块无线网卡。
sudo tee /etc/systemd/system/titr-9-ap.service >/dev/null <<AP_EOF
[Unit]
Description=titr-9 2.4GHz hostapd AP
After=NetworkManager.service
Wants=NetworkManager.service
Before=titr-9-dhcp.service

[Service]
Type=simple
ExecStartPre=/bin/bash -c 'for i in \$(seq 1 30); do if /usr/sbin/ip link show ${IFNAME} >/dev/null 2>&1 && ! /usr/sbin/iw dev ${IFNAME} info 2>/dev/null | grep -q "type AP"; then exit 0; fi; sleep 1; done; exit 1'
ExecStartPre=-/usr/sbin/rfkill unblock wifi
ExecStartPre=-/usr/sbin/iw dev ${IFNAME} interface add ${AP_IFACE} type __ap
ExecStartPre=-/usr/sbin/ip link set ${AP_IFACE} up
ExecStartPre=-/usr/sbin/ip addr add 10.42.0.1/24 dev ${AP_IFACE}
ExecStart=/usr/sbin/hostapd /etc/hostapd/titr-9-2g.conf
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
AP_EOF

sudo tee /etc/systemd/system/titr-9-dhcp.service >/dev/null <<'DHCP_SEOF'
[Unit]
Description=DHCP for titr-9 AP
After=titr-9-ap.service
Requires=titr-9-ap.service

[Service]
Type=simple
ExecStart=/usr/sbin/dnsmasq --no-daemon --conf-file=/etc/dnsmasq-titr-9.conf
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
DHCP_SEOF

sudo systemctl daemon-reload
sudo systemctl reset-failed titr-9-ap.service titr-9-dhcp.service 2>/dev/null || true

sudo systemctl enable titr-9-ap.service
sudo systemctl restart titr-9-ap.service
sleep 2
if ! sudo systemctl is-active --quiet titr-9-ap.service; then
  echo "titr-9-ap.service 未正常启动，请查看：journalctl -u titr-9-ap -n 50" >&2
  exit 1
fi

sudo systemctl enable titr-9-dhcp.service
sudo systemctl restart titr-9-dhcp.service
sleep 1
if ! sudo systemctl is-active --quiet titr-9-dhcp.service; then
  echo "titr-9-dhcp.service 未正常启动，请查看：journalctl -u titr-9-dhcp -n 50" >&2
  exit 1
fi
EOF

# ---------- 雷达环境 ----------

add_item radar radar-livox-sdk2 \
  "Livox SDK2" \
  "Livox Mid-360 等雷达底层 SDK（源码）" \
  'ldconfig -p 2>/dev/null | grep -q livox_lidar_sdk' \
  off <<'EOF'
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
sudo apt-get install -y --no-install-recommends libpcl-dev pcl-tools net-tools tcpdump
EOF

add_item radar radar-nav2-stack \
  "Nav2 + PCL + g2o + STVL" \
  "导航栈所需的 ROS 2 Humble 二进制包" \
  'dpkg -s ros-humble-navigation2 ros-humble-nav2-bringup ros-humble-pcl-ros ros-humble-pcl-conversions ros-humble-tf2-ros ros-humble-tf2-sensor-msgs ros-humble-libg2o ros-humble-spatio-temporal-voxel-layer >/dev/null 2>&1' \
  off <<'EOF'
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



# ---------- 视觉环境 ----------

add_item vision cuda-x86 \
  "CUDA 12.9和11.8" \
  "NVIDIA官方runfile静默安装toolkit，opencv4.6用CUDA 11.8编译" \
  'test -x /usr/local/cuda-12.9/bin/nvcc && test -x /usr/local/cuda-11.8/bin/nvcc' \
  on <<'EOF'
export DEBIAN_FRONTEND=noninteractive
mkdir -p "$ONEKEY_CACHE_DIR/src"
cd "$ONEKEY_CACHE_DIR/src"

CUDA_11_RUN="cuda_11.8.0_520.61.05_linux.run"
CUDA_12_RUN="cuda_12.9.0_575.51.03_linux.run"

[ -f "$CUDA_11_RUN" ] || wget -O "$CUDA_11_RUN" \
  "https://developer.download.nvidia.com/compute/cuda/11.8.0/local_installers/${CUDA_11_RUN}"
[ -f "$CUDA_12_RUN" ] || wget -O "$CUDA_12_RUN" \
  "https://developer.download.nvidia.com/compute/cuda/12.9.0/local_installers/${CUDA_12_RUN}"

# --silent --toolkit：只装 CUDA toolkit，不装 .run 自带的旧驱动，避免覆盖雷神主机现有显卡驱动；
# 同时避免 EULA 交互界面在非交互模式下卡住
sudo sh "$CUDA_11_RUN" --silent --toolkit
sudo sh "$CUDA_12_RUN" --silent --toolkit

# 注册 CUDA 12.9（优先级 200，默认）与 CUDA 11.8（优先级 100）
sudo update-alternatives --install /usr/local/cuda cuda /usr/local/cuda-12.9 200
sudo update-alternatives --install /usr/local/cuda cuda /usr/local/cuda-11.8 100
EOF

add_item vision cudnn-8.9.7-x86 \
  "cuDNN 8.9.7（本地 deb 仓库）" \
  "自动安装本地仓库 deb 并安装 libcudnn8/-dev/samples（默认 CUDA 11.8 变体）" \
  'dpkg -s libcudnn8 >/dev/null 2>&1 && dpkg -s libcudnn8-dev >/dev/null 2>&1' \
  off <<'CUDNN_EOF'
export DEBIAN_FRONTEND=noninteractive
CUDNN_VER="8.9.7.29"
# OpenCV 4.6 用 CUDA 11.8 编译，需要 cuda11.8 变体的 cuDNN；如需 12.2 改这里
CUDNN_CUDA="${CUDNN_CUDA:-11.8}"
CUDNN_PKG_VER="${CUDNN_VER}-1+cuda${CUDNN_CUDA}"
REPO_DIR="/var/cudnn-local-repo-ubuntu2204-${CUDNN_VER}"

# 1) 若还没安装 cuDNN 本地仓库 deb，则从常见下载目录自动寻找并安装
if [ ! -d "$REPO_DIR" ]; then
  REPO_DEB="$(find "$HOME/Downloads" "$HOME/Desktop" "$HOME" "$ONEKEY_CACHE_DIR" /tmp \
      -maxdepth 2 -name "cudnn-local-repo-ubuntu2204-${CUDNN_VER}_*.deb" 2>/dev/null | head -n1)"
  if [ -z "$REPO_DEB" ]; then
    echo "未找到 cudnn-local-repo-ubuntu2204-${CUDNN_VER}_1.0-1_amd64.deb。" >&2
    echo "请先从 NVIDIA 官网下载该文件放到 ~/Downloads 后重试。" >&2
    exit 1
  fi
  echo "安装本地仓库：$REPO_DEB"
  sudo dpkg -i "$REPO_DEB"
fi

# 2) 复制 keyring 并刷新 apt 索引（NVIDIA 官方安装步骤）
sudo cp -f "$REPO_DIR"/cudnn-local-*-keyring.gpg /usr/share/keyrings/ 2>/dev/null || true
sudo apt-get update

# 3) 优先按 NVIDIA 官方 apt 方式安装；失败则回退为直接安装目录里的 deb 文件
if ! sudo apt-get install -y \
      "libcudnn8=${CUDNN_PKG_VER}" \
      "libcudnn8-dev=${CUDNN_PKG_VER}" \
      "libcudnn8-samples=${CUDNN_PKG_VER}"; then
  echo "apt 源方式安装失败，回退为直接安装 $REPO_DIR 下的 deb 包..." >&2
  DEBS=(
    "$REPO_DIR/libcudnn8_${CUDNN_PKG_VER}_amd64.deb"
    "$REPO_DIR/libcudnn8-dev_${CUDNN_PKG_VER}_amd64.deb"
    "$REPO_DIR/libcudnn8-samples_${CUDNN_PKG_VER}_amd64.deb"
  )
  for d in "${DEBS[@]}"; do
    if [ ! -f "$d" ]; then
      echo "找不到 $d；目录内容：" >&2
      ls -1 "$REPO_DIR" >&2 || true
      echo "可设置 CUDNN_CUDA=12.2 重试" >&2
      exit 1
    fi
  done
  sudo dpkg -i "${DEBS[@]}"
  sudo apt-get install -f -y
fi
CUDNN_EOF

add_item vision vision-opencv-dev \
  "OpenCV + 依赖包" \
  "OpenCV 4.6.0 + contrib 源码编译安装（CUDA 11.8）" \
  'test -f /usr/local/lib/libopencv_core.so && test -f /usr/local/include/opencv4/opencv2/opencv.hpp' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive
OPENCV_VERSION="4.6.0"
CUDA_HOME_OPENCV="/usr/local/cuda-11.8"
CUDA_ARCH_BIN="8.9"      # 按显卡算力修改（8.9=Ada，如 RTX 40 系）
SRC_ROOT="$ONEKEY_CACHE_DIR/src/opencv-${OPENCV_VERSION}"

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  build-essential cmake pkg-config unzip wget \
  libgtk2.0-dev libgtk-3-dev libtbb-dev \
  libavcodec-dev libavformat-dev libavutil-dev libswscale-dev libswresample-dev \
  libjpeg-dev libpng-dev libtiff5-dev \
  python3-dev python3-numpy

mkdir -p "$SRC_ROOT"
cd "$SRC_ROOT"

if [ ! -d "opencv-${OPENCV_VERSION}" ]; then
  [ -f "opencv-${OPENCV_VERSION}.zip" ] || wget -O "opencv-${OPENCV_VERSION}.zip" \
    "https://github.com/opencv/opencv/archive/refs/tags/${OPENCV_VERSION}.zip"
  unzip -q -o "opencv-${OPENCV_VERSION}.zip"
fi
if [ ! -d "opencv_contrib-${OPENCV_VERSION}" ]; then
  [ -f "opencv_contrib-${OPENCV_VERSION}.zip" ] || wget -O "opencv_contrib-${OPENCV_VERSION}.zip" \
    "https://github.com/opencv/opencv_contrib/archive/refs/tags/${OPENCV_VERSION}.zip"
  unzip -q -o "opencv_contrib-${OPENCV_VERSION}.zip"
fi

# 明确使用 CUDA 11.8：系统默认 /usr/local/cuda 可能已切到 12.9，而 OpenCV 4.6 需要用 11.8 编译
export PATH="${CUDA_HOME_OPENCV}/bin:${PATH}"
export LD_LIBRARY_PATH="${CUDA_HOME_OPENCV}/lib64:${LD_LIBRARY_PATH:-}"

cd "$SRC_ROOT/opencv-${OPENCV_VERSION}"
rm -rf build
mkdir build
cd build
cmake .. \
  -D CMAKE_BUILD_TYPE=RELEASE \
  -D CMAKE_INSTALL_PREFIX=/usr/local \
  -D WITH_CUDA=ON \
  -D CUDA_TOOLKIT_ROOT_DIR="${CUDA_HOME_OPENCV}" \
  -D WITH_CUDNN=ON \
  -D WITH_CUBLAS=ON \
  -D WITH_TBB=ON \
  -D OPENCV_DNN_CUDA=ON \
  -D OPENCV_ENABLE_NONFREE=ON \
  -D CUDA_ARCH_BIN="${CUDA_ARCH_BIN}" \
  -D OPENCV_EXTRA_MODULES_PATH="$SRC_ROOT/opencv_contrib-${OPENCV_VERSION}/modules" \
  -D BUILD_EXAMPLES=OFF \
  -D BUILD_opencv_python3=ON \
  ..
make -j"$(nproc)"
# 原脚本只 make 没有 install，编译结果不会装进系统
sudo make install
sudo ldconfig
EOF


add_item vision vision-config \
  "Tensorrt10.16.1" \
  "TensorRT 10.16.1.11 解压 + 安装 Python wheels（CUDA 12.9）" \
  'test -x "$HOME/TensorRT-10.16.1.11/bin/trtexec" && test -f "$HOME/TensorRT-10.16.1.11/lib/libnvinfer.so"' \
  on <<'EOF'
TRT_VERSION="10.16.1.11"
TRT_TAR="TensorRT-${TRT_VERSION}.Linux.x86_64-gnu.cuda-12.9.tar.gz"
TRT_URL="https://developer.nvidia.com/downloads/compute/machine-learning/tensorrt/10.16.1/tars/${TRT_TAR}"
TRT_DIR="$HOME/TensorRT-${TRT_VERSION}"

cd "$HOME"
if [ ! -x "$TRT_DIR/bin/trtexec" ]; then
  [ -f "$TRT_TAR" ] || wget -O "$TRT_TAR" "$TRT_URL"
  tar -xzf "$TRT_TAR" -C "$HOME"
fi
if [ ! -x "$TRT_DIR/bin/trtexec" ]; then
  echo "TensorRT 解压后未找到 $TRT_DIR/bin/trtexec，请检查压缩包" >&2
  exit 1
fi
echo "TensorRT 已解压到：$TRT_DIR"

# tar 包自带 Python wheels（python/ 目录），安装后 python3 -c 'import tensorrt' 可用
if [ -d "$TRT_DIR/python" ] && command -v python3 >/dev/null 2>&1; then
  if python3 -m pip --version >/dev/null 2>&1; then
    shopt -s nullglob
    TRT_WHEELS=( "$TRT_DIR"/python/tensorrt*.whl )
    if (( ${#TRT_WHEELS[@]} > 0 )); then
      python3 -m pip install --user --no-index "${TRT_WHEELS[@]}" || \
        echo "警告：TensorRT Python wheels 安装失败，可稍后手动 pip 安装 $TRT_DIR/python/*.whl" >&2
    else
      echo "警告：$TRT_DIR/python 下没有找到 tensorrt*.whl" >&2
    fi
  else
    echo "警告：未找到 pip3，跳过 Python 绑定安装（可先安装 python3-pip 后重试）" >&2
  fi
fi
EOF


add_item vision cuda-trt-bashrc-x86 \
  "写入系统环境变量" \
  "写入 ~/.bashrc（CUDA 12.9 + TensorRT 10.16.1.11）" \
  'grep -q "TensorRT-10.16.1.11" "$HOME/.bashrc" 2>/dev/null && test -x "$HOME/TensorRT-10.16.1.11/bin/trtexec"' \
  off <<'OUTER_EOF'
if ! grep -q "TensorRT-10.16.1.11" "$HOME/.bashrc" 2>/dev/null; then
  cat >> "$HOME/.bashrc" <<'ENV_EOF'

# CUDA 12.9
export CUDA_HOME=/usr/local/cuda-12.9
export PATH=$CUDA_HOME/bin:$PATH
export LD_LIBRARY_PATH=$CUDA_HOME/lib64:$LD_LIBRARY_PATH

# TensorRT 10.16.1.11
export TENSORRT_ROOT=$HOME/TensorRT-10.16.1.11
export PATH=$TENSORRT_ROOT/bin:$PATH
export LD_LIBRARY_PATH=$TENSORRT_ROOT/lib:$LD_LIBRARY_PATH
ENV_EOF

fi
source "$HOME/.bashrc" 2>/dev/null || true
OUTER_EOF
#---摄像头配置---
add_item vision cam_d435 \
  "D435摄像头环境" \
  "librealsense 源码编译（RSUSB）、依赖库、工具、udev" \
  'test -f /usr/local/lib/librealsense2.so && test -x /usr/local/bin/rs-enumerate-devices && test -f /etc/udev/rules.d/99-realsense-usb.rules' \
  off <<'EOF'
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  build-essential cmake pkg-config git wget \
  libssl-dev libusb-1.0-0-dev libudev-dev \
  libgtk-3-dev libglfw3-dev libgl1-mesa-dev libglu1-mesa-dev

REALSENSE_DIR="$ONEKEY_CACHE_DIR/src/librealsense"
mkdir -p "$ONEKEY_CACHE_DIR/src"
if [ ! -d "$REALSENSE_DIR/.git" ]; then
  git clone --depth 1 --branch v2.55.1 https://github.com/IntelRealSense/librealsense.git "$REALSENSE_DIR"
fi
cd "$REALSENSE_DIR"
rm -rf build
mkdir build && cd build
cmake .. -DCMAKE_BUILD_TYPE=Release -DFORCE_RSUSB_BACKEND=ON -DBUILD_EXAMPLES=ON
make -j"$(nproc)"
sudo make install
sudo ldconfig

sudo tee /etc/udev/rules.d/99-realsense-usb.rules >/dev/null <<'SERIAL_RULES_EOF'
# Intel RealSense D435
SUBSYSTEM=="usb", ATTR{idVendor}=="8086", ATTR{idProduct}=="0b07", MODE="0666", GROUP="plugdev"
SERIAL_RULES_EOF

sudo udevadm control --reload-rules
sudo udevadm trigger

TARGET_USER="${SUDO_USER:-$USER}"
getent group plugdev >/dev/null 2>&1 && sudo usermod -aG plugdev "$TARGET_USER"
EOF

add_item vision vision-azure-kinect-x86 \
  "DK依赖包 (x86)" \
  "k4a-tools 1.4.1 + libk4a + udev 规则" \
  'command -v k4aviewer >/dev/null 2>&1 && dpkg -s libk4a1.4 >/dev/null 2>&1 && test -f /etc/udev/rules.d/99-k4a.rules' \
  off <<'OUTER_EOF'
export DEBIAN_FRONTEND=noninteractive

command -v curl >/dev/null 2>&1 && command -v gpg >/dev/null 2>&1 && command -v wget >/dev/null 2>&1 || {
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends curl ca-certificates gnupg wget
}

# libk4a1.4 安装时会询问 EULA，非交互模式下必须预先写入 debconf，否则安装失败
echo 'libk4a1.4 libk4a1.4/accepted-eula-hash string 0f5d5c5de396e4fee4c0753a21fee0c1ed726cf0316204edda484f08cb266d76' | sudo debconf-set-selections
echo 'libk4a1.4 libk4a1.4/accept-eula boolean true' | sudo debconf-set-selections

sudo mkdir -p /usr/share/keyrings
curl -sSL https://packages.microsoft.com/keys/microsoft.asc \
  | gpg --dearmor \
  | sudo tee /usr/share/keyrings/microsoft-prod.gpg > /dev/null

echo "deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] \
https://packages.microsoft.com/ubuntu/22.04/prod jammy main" \
  | sudo tee /etc/apt/sources.list.d/microsoft-prod.list > /dev/null

sudo apt-get update


if sudo apt-get install -y --no-install-recommends \
      libk4a1.4 libk4a1.4-dev k4a-tools; then
  echo "✓ apt 安装 Azure Kinect SDK 成功"
else
  echo "apt 源中未找到完整包，回退手动 dpkg 流程..." >&2


  mkdir -p "$ONEKEY_CACHE_DIR/src/kinect"
  cd "$ONEKEY_CACHE_DIR/src/kinect"
  for f in \
    https://packages.microsoft.com/ubuntu/18.04/prod/pool/main/libk/libk4a1.4/libk4a1.4_1.4.1_amd64.deb \
    https://packages.microsoft.com/ubuntu/18.04/prod/pool/main/libk/libk4a1.4-dev/libk4a1.4-dev_1.4.1_amd64.deb \
    https://packages.microsoft.com/ubuntu/18.04/prod/pool/main/k/k4a-tools/k4a-tools_1.4.1_amd64.deb; do
    wget -q "$f" || true
  done


  if ! sudo apt-get install -y --no-install-recommends libsoundio1; then
    wget -q http://ftp.de.debian.org/debian/pool/main/libs/libsoundio/libsoundio1_1.1.0-1_amd64.deb
    sudo dpkg -i libsoundio1_1.1.0-1_amd64.deb
  fi

  sudo dpkg -i libk4a1.4_1.4.1_amd64.deb
  sudo dpkg -i libk4a1.4-dev_1.4.1_amd64.deb
  sudo dpkg -i k4a-tools_1.4.1_amd64.deb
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


sudo udevadm control --reload-rules
sudo udevadm trigger
OUTER_EOF


add_item vision vision-k4a-wrapper-x86 \
  "Orbbec K4A Wrapper v2.0.11 (x86)" \
  "官方 x86_64 预编译包解压安装（已内置 OrbbecSDK v2）" \
  'test -f /usr/local/lib/libk4a.so && test -f /usr/local/lib/libOrbbecSDK.so' \
  off <<'OUTER_EOF'
export DEBIAN_FRONTEND=noninteractive

# v2.x 的 Wrapper 已内置 OrbbecSDK v2，不需要预先安装 libOrbbecSDK.so
WRAPPER_ZIP="OrbbecSDK_K4A_Wrapper_v2.0.11_linux_202510221452.zip"
WRAPPER_URL="https://github.com/orbbec/OrbbecSDK-K4A-Wrapper/releases/download/v2.0.11/${WRAPPER_ZIP}"
WORK_DIR="$ONEKEY_CACHE_DIR/src/k4a-wrapper"

sudo apt-get update
sudo apt-get install -y --no-install-recommends unzip file ca-certificates wget

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

if [ ! -f "$WRAPPER_ZIP" ]; then
  wget -O "$WRAPPER_ZIP" "$WRAPPER_URL" || {
    rm -f "$WRAPPER_ZIP"
    echo "下载 $WRAPPER_ZIP 失败，可手动下载放到 $WORK_DIR 后重试" >&2
    exit 1
  }
fi

rm -rf OrbbecSDK_K4A_Wrapper_*
unzip -q -o "$WRAPPER_ZIP"

# 兼容不同解压目录层级：找到 libk4a.so 所在目录
LIB_DIR="$(find . -maxdepth 4 -name 'libk4a.so*' -printf '%h\n' 2>/dev/null | head -n1)"
if [ -z "$LIB_DIR" ]; then
  echo "压缩包中未找到 libk4a.so，请检查 $WRAPPER_ZIP" >&2
  exit 1
fi
if file "$LIB_DIR/libk4a.so" 2>/dev/null | grep -q 'ARM aarch64'; then
  echo "当前 $WRAPPER_ZIP 是 ARM64 包，请改用 ARM 架构的 vision-k4a-wrapper-arm64 条目" >&2
  exit 1
fi

PKG_ROOT="$(dirname "$LIB_DIR")"
echo "安装目录：$PKG_ROOT"
sudo cp -f "$LIB_DIR"/libk4a.so* /usr/local/lib/ 2>/dev/null || true
sudo cp -f "$LIB_DIR"/libOrbbecSDK.so* /usr/local/lib/ 2>/dev/null || true
if [ -d "$PKG_ROOT/bin" ]; then
  sudo cp -f "$PKG_ROOT/bin/"* /usr/local/bin/ 2>/dev/null || true
fi
if [ -d "$PKG_ROOT/include" ]; then
  sudo cp -rf "$PKG_ROOT/include/"* /usr/local/include/
fi
sudo ldconfig

# 包内 install.sh 可能负责 udev 规则等收尾工作
if [ -f "$PKG_ROOT/install.sh" ]; then
  ( cd "$PKG_ROOT" && sudo chmod +x install.sh && sudo ./install.sh )
fi

echo "K4A Wrapper 库文件已部署到 /usr/local/lib"
OUTER_EOF


add_item vision vision-orbbec-sdk-x86 \
  "Orbbec SDK v2.4.8 (x86 源码)" \
  "编译安装 OrbbecSDK v2 到 /usr/local，含 udev 规则" \
  'test -f /usr/local/lib/libOrbbecSDK.so && test -f /etc/udev/rules.d/99-obsensor-libusb.rules' \
  off <<'OUTER_EOF'
export DEBIAN_FRONTEND=noninteractive

SDK_VERSION="2.4.8"
BUILD_DIR="$ONEKEY_CACHE_DIR/src/OrbbecSDK_v2"

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  git cmake build-essential \
  libudev-dev libusb-1.0-0-dev \
  libopencv-dev pkg-config

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"
rm -rf OrbbecSDK_v2
git clone --depth 1 --branch "v${SDK_VERSION}" \
  https://github.com/orbbec/OrbbecSDK_v2.git

cd OrbbecSDK_v2
mkdir -p build && cd build
cmake .. -DCMAKE_BUILD_TYPE=Release
make -j"$(nproc)"
sudo make install
sudo ldconfig

cd "$BUILD_DIR/OrbbecSDK_v2"
sudo chmod +x scripts/env_setup/install_udev_rules.sh
sudo ./scripts/env_setup/install_udev_rules.sh
sudo udevadm control --reload-rules
sudo udevadm trigger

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




