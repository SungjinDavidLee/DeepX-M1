# 01. 환경

이 문서의 모든 값은 실제 장비에서 확인한 것이다. `[확인]`

## 하드웨어

| 항목 | 값 |
|---|---|
| 호스트 | Raspberry Pi 5 (RAM 7.9 GiB, swap 2.0 GiB) |
| 가속기 | DEEPX DX-M1 (M.2 2280, Board Rev 1.0) |
| NPU 메모리 | LPDDR5 5600 Mbps, 3.92 GiB |
| NPU 코어 | 3코어 (각 750 mV / 1000 MHz) |
| PCIe 링크 | **Gen3 x1** (칩 스펙은 x4, 어댑터 구성으로 x1) |
| 저장장치 | 117 GB (여유 62 GB) |

## 소프트웨어

| 항목 | 값 |
|---|---|
| DXRT | v3.4.0+fad14d6 |
| RT Driver | v2.6.0 |
| PCIe Driver | v2.5.0 |
| Firmware | v2.7.4 |
| Python (venv) | 3.13 |
| PyTorch threads | 4 |

## 상태 확인

```bash
# NPU 상태
dxrt-cli --status

# PCIe 열거 확인 — DEEPX 항목이 보여야 함
lspci | grep -i deepx

# 디바이스 노드
ls -l /dev/dxrt0

# 드라이버
lsmod | grep -i dx

# 발열·전압 이상 확인 (0x0이 정상)
vcgencmd get_throttled
vcgencmd measure_temp
```

정상이면 `dxrt-cli --status`가 다음과 같이 출력된다.

```
 * Device 0: M1, Accelerator type
 * RT Driver version   : v2.6.0
 * PCIe Driver version : v2.5.0
 * FW version          : v2.7.4
 * Memory : LPDDR5 5600 Mbps, 3.92GiB
 * PCIe   : Gen3 X1 [01:00:00]
 NPU 0/1/2: voltage 750 mV, clock 1000 MHz
```

> `lspci`에서 DEEPX가 사라졌다면 **재부팅으로는 복구되지 않는다.**
> 전원 완전 차단이 필요하다. [05-failures.md](05-failures.md) 참조.

## DX-AllSuite 설치 상태

```
~/dx-all-suite/
├── dx-runtime/
│   ├── dx_app/                  # 예제 애플리케이션
│   │   ├── bin/                 # 빌드된 C++ 바이너리
│   │   ├── assets/models/       # .dxnn 모델 (347개)
│   │   ├── config/
│   │   │   ├── model_registry.json
│   │   │   └── test_models.conf
│   │   ├── scripts/
│   │   └── src/
│   │       ├── cpp_example/
│   │       └── python_example/  # ← FastSAM은 여기로 실행한다
│   ├── dx_rt/
│   │   └── python_package/src/dx_engine/
│   └── venv-dx-runtime/         # ← Python 실행에 필수
└── dx-modelzoo/
```

### venv에 대하여

`venv-dx-runtime`은 DX-AllSuite 설치 과정(`scripts/install_python_and_venv.sh`)에서 **자동 생성된다.**
`dx_engine` 모듈은 이 venv 안에만 설치되어 있으므로, 시스템 파이썬에서는 import되지 않는다.

```bash
# 시스템 파이썬 — 실패한다
python3 -c "import dx_engine"
# ModuleNotFoundError: No module named 'dx_engine'

# venv 활성화 후 — 성공
source ~/dx-all-suite/dx-runtime/venv-dx-runtime/bin/activate
python3 -c "import dx_engine; print('ok')"
# ok
```

C++ 바이너리만 쓰는 동안에는 venv가 필요 없어서, 이 존재를 모르고 지나가기 쉽다.

## 저널 영구화 (권장)

Raspberry Pi OS 기본 설정에서는 systemd 저널이 메모리에만 남아,
**예기치 않은 재부팅이 발생하면 원인 로그가 통째로 사라진다.**

```bash
sudo mkdir -p /var/log/journal
sudo systemctl restart systemd-journald
```

이후 `journalctl -b -1`로 직전 부팅의 로그를 확인할 수 있다.
NPU 부하 실험 전에 먼저 해두는 것을 권한다.
