#!/bin/bash
# Sample NPU and SoC temperature to CSV while a benchmark runs.
#
#   ./scripts/monitor-thermal.sh [interval_seconds] [output.csv]
#
# Start this in a second terminal before the benchmark, Ctrl+C when done.
# The DX-M1 ships without a heatsink by default, so sustained-load
# temperature is worth having next to any throughput figure.

set -u

INTERVAL="${1:-2}"
OUT="${2:-results/thermal/thermal_$(date +%Y%m%d_%H%M%S).csv}"

mkdir -p "$(dirname "$OUT")"
echo "timestamp,elapsed_s,npu0_c,npu1_c,npu2_c,soc_c,throttled" > "$OUT"

echo "logging to $OUT every ${INTERVAL}s — Ctrl+C to stop"
START=$(date +%s)

while true; do
    NOW=$(date +%s)
    ELAPSED=$((NOW - START))

    # dxrt-cli prints one "NPU n: ... temperature NN'C" line per core
    mapfile -t NPU < <(dxrt-cli --status 2>/dev/null \
        | grep -oP "temperature \K[0-9]+" )

    SOC=$(vcgencmd measure_temp 2>/dev/null | grep -oP "[0-9.]+")
    THR=$(vcgencmd get_throttled 2>/dev/null | cut -d= -f2)

    printf "%s,%s,%s,%s,%s,%s,%s\n" \
        "$(date -Iseconds)" "$ELAPSED" \
        "${NPU[0]:-}" "${NPU[1]:-}" "${NPU[2]:-}" \
        "${SOC:-}" "${THR:-}" >> "$OUT"

    sleep "$INTERVAL"
done
