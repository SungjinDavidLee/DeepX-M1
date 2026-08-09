#!/bin/bash
# 측정 조건을 기록한다. 모든 측정 전후에 실행할 것.
# 조건을 적지 않은 숫자는 재현 불가능하며, 따라서 무효다.

echo "=== timestamp ==="
date -Iseconds

echo "=== host ==="
uname -a
cat /etc/os-release | head -2

echo "=== memory ==="
free -h

echo "=== dxrt status ==="
dxrt-cli --status 2>&1

echo "=== pcie ==="
lspci | grep -i deepx 2>&1

echo "=== driver ==="
lsmod | grep -i dx 2>&1

echo "=== device node ==="
ls -l /dev/dxrt0 2>&1

echo "=== thermal ==="
vcgencmd get_throttled
vcgencmd measure_temp

echo "=== cpu governor ==="
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>&1

echo "=== ulimit ==="
ulimit -v

echo "=== python ==="
which python3
python3 -c "import sys; print(sys.version)"
python3 -c "import dx_engine; print('dx_engine ok')" 2>&1
