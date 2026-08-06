#!/bin/bash
# Dump everything needed to reproduce a measurement session.
# Run this before each benchmark run and keep the output with the results.
#
# Output contains hostname and possibly MAC/IP addresses. Review before
# committing — logs/env_*.txt is gitignored by default for that reason.

set -u

DEV=$(lspci -D 2>/dev/null | grep -i deepx | awk '{print $1}')
OUTDIR="${1:-logs}"
OUT="${OUTDIR}/env_$(date +%Y%m%d_%H%M%S).txt"

mkdir -p "$OUTDIR"

{
    echo "=== TIMESTAMP ==="
    date -Iseconds

    echo
    echo "=== SYSTEM ==="
    uname -a
    cat /etc/os-release 2>/dev/null

    echo
    echo "=== MODEL ==="
    cat /proc/device-tree/model 2>/dev/null; echo

    echo
    echo "=== PCIE CONFIG ==="
    grep -in pcie /boot/firmware/config.txt 2>/dev/null || echo "(no pcie lines)"

    echo
    echo "=== LSPCI ==="
    lspci

    if [ -n "$DEV" ]; then
        echo
        echo "=== DEVICE ($DEV) ==="
        lspci -k -s "$DEV"
        lspci -v -s "$DEV"

        echo
        echo "=== LINK STATUS ==="
        sudo lspci -vv -s "$DEV" 2>/dev/null | grep -E "LnkCap:|LnkSta:" \
            || echo "(needs sudo)"
    else
        echo
        echo "=== DEVICE ==="
        echo "no DEEPX device found on the bus"
    fi

    echo
    echo "=== KERNEL MODULE ==="
    lsmod | grep -i dx_dma || echo "(dx_dma not loaded)"

    echo
    echo "=== DEVICE NODES ==="
    ls -l /dev/dx* 2>/dev/null || echo "(none)"

    echo
    echo "=== DXRT ==="
    dxrt-cli --status 2>/dev/null || echo "(dxrt-cli unavailable)"
    dxrt-cli --info   2>/dev/null

    echo
    echo "=== CPU ==="
    for f in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
        [ -e "$f" ] && echo "$f: $(cat "$f")"
    done

    echo
    echo "=== THERMAL ==="
    vcgencmd measure_temp 2>/dev/null
    vcgencmd get_throttled 2>/dev/null

    echo
    echo "=== MEMORY ==="
    free -h
} > "$OUT" 2>&1

echo "saved: $OUT"
