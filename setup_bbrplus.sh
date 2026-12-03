cat << 'EOF' > setup_bbrplus.sh
#!/bin/bash
set -e

GITHUB_USER="dsjakl1"
GITHUB_REPO="centos-bbrplus"
RELEASE_TAG="v1.0"
TARGET_KERNEL="4.14.129-bbrplus"
CURRENT_KERNEL=$(uname -r)
WORK_DIR="/root/bbrplus"
BASE_URL="https://github.com{GITHUB_USER}/${GITHUB_REPO}/releases/download/${RELEASE_TAG}"

# 2019原版 RPM 包官方 MD5 指纹（防篡改校验）
EXPECTED_KERNEL_MD5="888694ea4ef805180052921cf6eade15"
EXPECTED_HEADERS_MD5="86fe86e9ea639ad3e667274747fb4aaf"

echo "=================================================="
echo "当前系统运行内核: ${CURRENT_KERNEL}"
echo "=================================================="

# --------------------------------------------------
# 阶段一：自动下载你仓库里的内核包 -> 校验 MD5 -> 安装并设默认启动
# --------------------------------------------------
if [[ "${CURRENT_KERNEL}" != *"${TARGET_KERNEL}"* ]]; then
    echo ">>> [阶段 1/2] 准备安装 ${TARGET_KERNEL} 内核..."
    mkdir -p "${WORK_DIR}" && cd "${WORK_DIR}"

    if [[ ! -f "kernel-${TARGET_KERNEL}.rpm" ]]; then
        echo "1. 正在从你的 GitHub 仓库下载内核包..."
        curl -fL -o "kernel-${TARGET_KERNEL}.rpm" "${BASE_URL}/kernel-${TARGET_KERNEL}.rpm"
    fi

    if [[ ! -f "kernel-headers-${TARGET_KERNEL}.rpm" ]]; then
        curl -fL -o "kernel-headers-${TARGET_KERNEL}.rpm" "${BASE_URL}/kernel-headers-${TARGET_KERNEL}.rpm"
    fi

    echo "2. 正在校验 RPM 包 MD5 指纹..."
    ACTUAL_KERNEL_MD5=$(md5sum "kernel-${TARGET_KERNEL}.rpm" | awk '{print $1}')
    if [[ "${ACTUAL_KERNEL_MD5}" != "${EXPECTED_KERNEL_MD5}" ]]; then
        echo "严重警告：kernel-${TARGET_KERNEL}.rpm 的 MD5 不匹配！已中止安装！"
        exit 1
    fi
    echo "   [OK] 主内核包指纹校验通过 (${ACTUAL_KERNEL_MD5})"

    ACTUAL_HEADERS_MD5=$(md5sum "kernel-headers-${TARGET_KERNEL}.rpm" | awk '{print $1}')
    if [[ "${ACTUAL_HEADERS_MD5}" != "${EXPECTED_HEADERS_MD5}" ]]; then
        echo "严重警告：kernel-headers-${TARGET_KERNEL}.rpm 的 MD5 不匹配！已中止安装！"
        exit 1
    fi
    echo "   [OK] 头文件包指纹校验通过 (${ACTUAL_HEADERS_MD5})"

    echo "3. 设置 IPv4 优先访问..."
    if [[ -f "/etc/gai.conf" ]]; then
        sed -i '/^precedence \:\:ffff\:0\:0/d' /etc/gai.conf
        sed -i '/^label 2002\:\:\/16/d' /etc/gai.conf
    fi
    echo "precedence ::ffff:0:0/96  100" >> /etc/gai.conf

    echo "4. 正在安装内核 RPM 包（暂保留旧内核以便安全回退）..."
    rpm -ivh --force --nodeps "kernel-${TARGET_KERNEL}.rpm"
    rpm -ivh --force --nodeps "kernel-headers-${TARGET_KERNEL}.rpm"

    echo "5. 正在更新 GRUB 引导并设置 ${TARGET_KERNEL} 为默认启动项..."
    if [[ -f "/boot/grub2/grub.cfg" ]]; then
        GRUB_CFG="/boot/grub2/grub.cfg"
    elif [[ -f "/boot/efi/EFI/centos/grub.cfg" ]]; then
        GRUB_CFG="/boot/efi/EFI/centos/grub.cfg"
    else
        echo "错误：未找到 grub.cfg 配置文件！"
        exit 1
    fi

    grub2-mkconfig -o "${GRUB_CFG}"
    INDEX=$(awk -F\' '$1=="menuentry " {print i++ " : " $2}' "${GRUB_CFG}" | grep "${TARGET_KERNEL}" | head -n 1 | awk '{print $1}')
    INDEX=${INDEX:-0}

    grub2-set-default "${INDEX}"
    echo "   已将默认启动项序号设为: ${INDEX}"

    echo "=================================================="
    echo ">>> 阶段 1 完成！输入 reboot 重启服务器。"
    echo ">>> 重启连上后，再执行一次同一条一键命令即可完成第二步！"
    echo "=================================================="
    exit 0
fi

# --------------------------------------------------
# 阶段二：开启 BBR Plus + FQ、系统网络优化并清理旧内核
# --------------------------------------------------
echo ">>> [阶段 2/2] 已运行在 ${TARGET_KERNEL} 内核下，开始开启加速与系统优化..."

sed -i '/net.core.default_qdisc/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_congestion_control/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_ecn/d' /etc/sysctl.conf

sed -i '/fs.file-max/d' /etc/sysctl.conf
sed -i '/fs.inotify.max_user_instances/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_syncookies/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_fin_timeout/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_tw_reuse/d' /etc/sysctl.conf
sed -i '/net.ipv4.ip_local_port_range/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_max_syn_backlog/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_max_tw_buckets/d' /etc/sysctl.conf
sed -i '/net.ipv4.route.gc_timeout/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_syn_retries/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_synack_retries/d' /etc/sysctl.conf
sed -i '/net.core.somaxconn/d' /etc/sysctl.conf
sed -i '/net.core.netdev_max_backlog/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_timestamps/d' /etc/sysctl.conf
sed -i '/net.ipv4.tcp_max_orphans/d' /etc/sysctl.conf

cat >> /etc/sysctl.conf << 'SYSCTL_EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbrplus
net.ipv4.tcp_ecn = 2

fs.file-max = 1000000
fs.inotify.max_user_instances = 8192

net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_fin_timeout = 30
net.ipv4.tcp_tw_reuse = 1
net.ipv4.ip_local_port_range = 1024 65000
net.ipv4.tcp_max_syn_backlog = 16384
net.ipv4.tcp_max_tw_buckets = 6000
net.ipv4.route.gc_timeout = 100

net.ipv4.tcp_syn_retries = 1
net.ipv4.tcp_synack_retries = 1
net.core.somaxconn = 32768
net.core.netdev_max_backlog = 32768
net.ipv4.tcp_timestamps = 0
net.ipv4.tcp_max_orphans = 32768
SYSCTL_EOF

if ! grep -q "1000000" /etc/security/limits.conf; then
    cat >> /etc/security/limits.conf << 'LIMITS_EOF'
*               soft    nofile          1000000
*               hard    nofile          1000000
LIMITS_EOF
fi

if ! grep -q "ulimit -SHn 1000000" /etc/profile; then
    echo "ulimit -SHn 1000000" >> /etc/profile
fi

sysctl -p

OLD_KERNELS=$(rpm -qa | grep "^kernel" | grep -v "4.14.129" | grep -v "firmware" || true)
if [[ -n "${OLD_KERNELS}" ]]; then
    echo "发现以下旧内核包，正在安全卸载："
    echo "${OLD_KERNELS}"
    for pkg in ${OLD_KERNELS}; do
        rpm --nodeps -e "${pkg}"
    done
    if [[ -f "/boot/grub2/grub.cfg" ]]; then
        grub2-mkconfig -o /boot/grub2/grub.cfg
        grub2-set-default 0
    elif [[ -f "/boot/efi/EFI/centos/grub.cfg" ]]; then
        grub2-mkconfig -o /boot/efi/EFI/centos/grub.cfg
        grub2-set-default 0
    fi
fi

# 清理下载的临时安装包目录
rm -rf "${WORK_DIR}"

echo "=================================================="
echo ">>> 当前已保留的内核列表："
rpm -qa | grep "^kernel"
echo ">>> 当前拥塞控制算法: $(sysctl -n net.ipv4.tcp_congestion_control)"
echo ">>> 当前队列调度算法: $(sysctl -n net.core.default_qdisc)"
echo ">>> 全部配置已完成！请执行 reboot 进行最后一次重启使全部参数完全生效。"
echo "=================================================="
EOF

