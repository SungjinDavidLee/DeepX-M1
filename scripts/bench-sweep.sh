#!/bin/bash
# Sweep a list of models through sync and async, logging everything.
#
#   ./bench-sweep.sh [sync|async] [loops]
#
# Run from dx_app. Close other applications first - a browser left open
# is enough to move the numbers.

set -u

MODE="${1:-async}"
LOOPS="${2:-500}"
IMG="sample/img/sample_crowd.jpg"
OUT="bench_${MODE}_$(date +%Y%m%d_%H%M%S).log"

MODELS="yolov8-n yolo11-s yolo11-m yolo11-l yolo11-x"
BIN="./bin/yolov11n_${MODE}"

if [ ! -x "$BIN" ]; then
    echo "not found: $BIN (run from dx_app)"; exit 1
fi

{
    echo "mode=$MODE loops=$LOOPS image=$IMG"
    date -Iseconds
    dxrt-cli --status | grep temperature
    echo

    for M in $MODELS; do
        F="assets/models/${M}_640x640.dxnn"
        [ -f "$F" ] || { echo "=== $M: missing ==="; continue; }
        echo "=== $M ==="
        "$BIN" -m "$F" -i "$IMG" --no-display -l "$LOOPS"
        echo
    done

    echo "--- after ---"
    dxrt-cli --status | grep temperature
    vcgencmd get_throttled
} 2>&1 | tee "$OUT"

echo
echo "saved: $OUT"
