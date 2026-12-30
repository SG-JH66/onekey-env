# ============================================================
# 环境分组（所有架构共用）
# 语法：add_group <ID> <显示名称> <说明> <交互菜单默认勾选 on|off>
# 顺序就是交互菜单里的显示顺序
# ============================================================

add_group fisher "鱼香ROS 工具箱" "换源、ROS 2、VSCode、QQ/微信、浏览器" on
add_group udev   "系统规则" "串口规则、d435规则、用户组" off
add_group base   "基础系统配置" "更新系统内核、显卡驱动、服务" off
add_group radar  "雷达环境" "雷达 SDK、ROS2驱动、点云工具" off
add_group vision "视觉环境" "相机工具、OpenCV、Python 视觉依赖" off
