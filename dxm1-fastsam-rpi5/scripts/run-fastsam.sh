#!/bin/bash
# FastSAM-s on DX-M1 — Python example 경로
#
# 사용법:
#   bash run-fastsam.sh [반복횟수] [출력디렉토리]
#
# 주의: C++ 바이너리(bin/yolov8n_seg_sync)로 이 모델을 실행하면 OOM이 발생한다.
#       docs/05-failures.md 참조.

set -e

LOOPS="${1:-1}"
OUTDIR="${2:-$HOME/fastsam_out}"

SUITE="$HOME/dx-all-suite/dx-runtime"
APP="$SUITE/dx_app"
VENV="$SUITE/venv-dx-runtime"
SCRIPT="src/python_example/instance_segmentation/fastsam_s/fastsam_s_sync.py"

# venv 확인
if [ ! -d "$VENV" ]; then
    echo "ERROR: venv not found at $VENV"
    echo "       dx_engine module is only installed inside this venv."
    exit 1
fi

# shellcheck disable=SC1091
source "$VENV/bin/activate"

python3 -c "import dx_engine" 2>/dev/null || {
    echo "ERROR: dx_engine import failed even inside venv"
    exit 1
}

# NPU 확인
dxrt-cli --status > /dev/null 2>&1 || {
    echo "ERROR: DX-M1 not responding."
    echo "       If missing from lspci, POWER CYCLE (not reboot)."
    exit 1
}

echo "--- thermal before ---"
vcgencmd get_throttled

# 메모리 안전장치: 시스템 전체가 아니라 프로세스만 죽게 한다
ulimit -v 4000000

cd "$APP"
mkdir -p "$OUTDIR"

python3 "$SCRIPT" -l "$LOOPS" --no-display -s --save-dir "$OUTDIR"

echo "--- thermal after ---"
vcgencmd get_throttled

echo "--- output ---"
find "$OUTDIR" -type f -newermt "-5 minutes"
