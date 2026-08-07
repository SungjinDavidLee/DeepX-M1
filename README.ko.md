# Raspberry Pi 5 + DEEPX DX-M1 — 셋업과 YOLO 벤치마크

라즈베리파이 5에 DEEPX DX-M1 M.2 가속기를 올리고, YOLO로 성능을 측정한 기록.

이 조합에 대한 문서를 찾지 못했다. 라즈베리파이 공식 M.2 HAT+에는 모듈이 물리적으로 들어가지 않고, DX-M1 제품 브리프의 OS 지원표도 실제와 다르다. 그래서 무엇이 됐고 무엇이 막혔는지, 어떤 숫자가 나왔는지를 남긴다.

[English](README.md)

## 핵심 결과

DX-M1은 라즈베리파이 5에서 **YOLO11-x — 계열 중 가장 큰 모델 — 를 33 FPS로 처리**한다.

그보다 작은 모델에서는 가속기가 한계가 아니다. 파이의 CPU가 한계다. JPEG 디코딩과 렌더링만으로 프레임당 30 ms 정도가 나가고, NPU에 무엇을 올리든 파이프라인이 약 33 FPS에서 막힌다.

웹캠 실시간 검출은 **29.8 FPS**. 추론이 아니라 30 fps 카메라가 상한이었다.

## 하드웨어

<img width="4000" height="3000" alt="image" src="https://github.com/user-attachments/assets/f3ad89c2-b530-4d1b-8bc5-fe7a1b65d9ad" />


| 항목 | 사용한 것 | 비고 |
|---|---|---|
| 호스트 | Raspberry Pi 5 | 정품 액티브 쿨러 |
| 가속기 | DEEPX DX-M1 M.2 Module (DX-M1BNM5604) | 2280 M-key, 25 TOPS INT8, 4GB LPDDR5 |
| 캐리어 | MAKEROBO S457 (PCIe → M.2 어댑터, B형) | **2280**이 들어가는 M-key 어댑터면 됨 |
| 전원 | 정품 27W USB-C | 15W로는 부족 |
| 카메라 | HBU-1517 S1.0 USB 웹캠 | 30fps, 선택 |

라즈베리파이 공식 M.2 HAT+는 2230/2242만 지원한다. DX-M1은 2280이라 들어가지 않는다. [docs/01-hardware.md](docs/01-hardware.md) 참고.

## 환경

```
Raspberry Pi 5
Debian GNU/Linux 13 (trixie), aarch64
kernel 6.18.34+rpt-rpi-2712
DXRT v3.4.0 / RT driver v2.6.0 / PCIe driver v2.5.0 / FW v2.7.4
PCIe Gen3 x1  (LnkSta: Speed 8GT/s, Width x1 downgraded)
dxrt-cli 보고 메모리: LPDDR5 5600 Mbps, 3.92 GiB
```

DX-M1 제품 브리프의 OS 지원란에는 Ubuntu만 있다. DX-AllSuite README 쪽이 정확하다 — 런타임 환경은 **Debian 13/12과 aarch64**를 지원하고, 이 장비가 정확히 그 조건이다.

## 반나절을 잡아먹는 세 가지

**1. `dtparam=pciex1_gen=3`은 속도 설정이 아니다.** 기본 설치 상태에서 `config.txt`의 유일한 PCIe 줄이었다. 주석 처리하는 순간 버스 전체가 내려갔다. 가속기뿐 아니라 브리지까지 `lspci`에서 사라진다.

**2. PCIe 설정 변경 후 `sudo reboot`으로는 부족하다.** 종료하고, 전원을 뽑고, 기다렸다가 다시 꽂아야 한다. "장치가 안 돌아온다"고 한참 헤맸는데 코드를 뽑았다 끼우니 바로 살아났다.

**3. 컴파일은 x86_64 전용이다.** DX-COM(ONNX → `.dxnn`)은 aarch64에서 돌지 않는다. 파이는 런타임만 돌린다. `dx_app`에 딸려오는 모델을 쓰거나, x86 장비에서 컴파일해 `.dxnn`을 복사해 와야 한다.

## 셋업

단계별 검증 명령을 포함한 전체 과정은 [docs/02-bringup.md](docs/02-bringup.md).

```bash
# PCIe 활성화 후 콜드 부팅 (reboot 아님)
echo "dtparam=pciex1_gen=3" | sudo tee -a /boot/firmware/config.txt
sudo shutdown -h now

lspci | grep -i deepx

sudo apt install -y build-essential dkms git
sudo apt install -y linux-headers-$(uname -r)

git clone https://github.com/DEEPX-AI/dx-all-suite
cd dx-all-suite
git submodule update --init --recursive     # 그냥 clone하면 dx-runtime이 빈 폴더

./getting-started/runtime-0_install_dx-runtime.sh 2>&1 | tee ~/dxrt_install.log
sudo shutdown -h now                        # 다시 콜드 부팅

lspci -k | grep -A2 -i deepx
dxrt-cli --status
```

정상 상태:

```
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
	Subsystem: DEEPX Co., Ltd. DX_M1
	Kernel driver in use: dx_dma_pcie
	Kernel modules: dx_dma
```

## YOLO 실행

`dx-runtime/dx_app`에 빌드된 바이너리가 들어 있고, `setup_sample_models.sh`를 돌리면 컴파일된 `.dxnn`이 170개 가까이 받아진다. 이 부분은 컴파일 호스트가 필요 없다.

```bash
cd ~/dx-all-suite/dx-runtime/dx_app
./setup_sample_models.sh
./setup_sample_videos.sh

# 정지 이미지
./bin/yolov11n_async -m assets/models/yolo11-s_640x640.dxnn \
    -i sample/img/sample_crowd.jpg -s

# 웹캠
./bin/yolov11n_async -m assets/models/yolo11-s_640x640.dxnn -c 0
```

이 바이너리에는 `_ppu`가 **붙지 않은** 모델을 써야 한다. PPU 버전은 후처리가 NPU 안에서 끝나 출력 형태가 다르고, `yolov11n_sync`는 `AnchorlessYOLOPostProcess - Aligned outputs are empty`로 실패한다.

`--loop` 기본값이 `-1`이라 무한 반복한다. `-l N`을 명시할 것.

## 결과

전체 표와 해석은 [results/summary.md](results/summary.md).

Sync — NPU 1코어, 추론이 직렬이라 NPU 지연이 그대로 드러난다:

| 모델 | Inference | Overall FPS |
|---|---|---|
| yolov8-n | 40.24 ms | 17.4 |
| yolo11-s | 46.57 ms | 15.5 |
| yolo11-m | 56.81 ms | 12.9 |
| yolo11-l | 66.33 ms | 11.5 |
| yolo11-x | 91.64 ms | 8.8 |

Async — 3코어, 단계가 중첩된다:

| 모델 | Overall FPS | sync 대비 |
|---|---|---|
| yolov8-n | 32.7 | 1.31× |
| yolo11-s | 32.5 | 1.51× |
| yolo11-m | 33.1 | 1.88× |
| yolo11-l | 33.1 | 2.19× |
| yolo11-x | 33.3 | **3.05×** |

모델이 커질수록 가속비가 올라가 yolo11-x에서 3.05배에 도달한다. DX-M1의 NPU 코어는 3개이고 `10.9 × 3 = 32.7`이 관측값 33.3과 맞물린다. 여기가 교차점이다 — yolo11-x에서 비로소 NPU가 기다리게 하는 쪽이 되고, 그보다 작으면 호스트가 병목이다.

측정 조건: PCIe Gen3 x1, 27W 전원, 모듈 히트싱크 없음, 브라우저 종료, sync N=300, async N=500, `sample_crowd.jpg` 640×640, INT8.

발열: 아이들 39 °C, 장시간 async 후 46 °C, 전 구간 `throttled=0x0`. 이 부하에서는 히트싱크가 필요 없다.

## 측정하지 않은 것

- CPU 기준선 (ONNX Runtime, FP32, 동일 모델·이미지). export까지는 됐고 실행은 안 했다. 필요하면 `scripts/cpu_bench.py`가 준비돼 있다.
- 검출 정확도. 박스와 라벨이 눈으로 보기에 정확했지만 정답과 대조해 점수를 매기지는 않았다.
- p50/p95/p99. `dx_app` 프로파일러는 평균만 낸다. 백분위를 내려면 반복별 타이밍이 필요하고, 앱을 고치거나 API로 직접 재야 한다.

## 구조

```
docs/       하드웨어 선정, 셋업, 트러블슈팅, 측정 방법, SAM 메모
results/    측정값과 해석
scripts/    환경 수집, 스윕 실행, CPU 기준선
logs/       터미널 원본 출력
```

## 다음

같은 셋업에서 SAM 계열 세그멘테이션을 시도할 때 이어지는 내용과, YOLO와 다른 문제로 만드는 제약들을 [docs/05-sam-notes.md](docs/05-sam-notes.md)에 정리했다.

## 라이선스

미정. 여기 있는 터미널 출력과 설정은 직접 작성한 것이고, DEEPX SDK 내용물은 각자의 라이선스를 따른다.
