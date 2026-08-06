# Raspberry Pi 5 + DEEPX DX-M1

라즈베리파이 5에 DEEPX DX-M1 M.2 가속기를 올리는 과정과 YOLO 추론 벤치마크 기록.

이 조합에 대한 셋업 문서를 찾지 못했다. 라즈베리파이 공식 M.2 HAT+에는 모듈이 물리적으로 들어가지도 않는다. 그래서 실제로 무엇이 됐고 무엇이 안 됐는지, 빈 보드에서 추론까지 어떻게 가는지를 남긴다.

[English](README.md)

## 진행 상태

- [x] PCIe 열거
- [x] 커널 드라이버 로드
- [x] 런타임(`dxrt-cli`) 장치 인식
- [ ] YOLO 벤치마크 — 진행 중
- [ ] 지속 부하 시 발열
- [ ] CPU(ONNX Runtime) vs NPU 비교

`results/`의 수치는 한 대에서 나온 값이다. 스펙이 아니라 출발점으로 봐야 한다.

## 하드웨어

<img width="4000" height="3000" alt="image" src="https://github.com/user-attachments/assets/71043e02-c59d-4198-8c6b-79353a8c2e46" />


| 항목 | 사용한 것 | 비고 |
|---|---|---|
| 호스트 | Raspberry Pi 5 | 액티브 쿨러 장착 |
| 가속기 | DEEPX DX-M1 M.2 Module, 2280 M-key | 25 TOPS INT8, 4GB LPDDR5 |
| 캐리어 | MAKEROBO S457 (PCIe → M.2 어댑터, B형) | **2280**이 물리적으로 들어가는 M-key 어댑터면 됨 |
| 전원 | 정품 27W USB-C | 15W로는 부족 |

라즈베리파이 공식 M.2 HAT+는 2230/2242만 지원한다. DX-M1은 2280이라 들어가지 않는다. 검토한 보드와 선정 이유는 [docs/01-hardware.md](docs/01-hardware.md)에 있다.

## 시간을 잡아먹는 세 가지

1. **`dtparam=pciex1_gen=3`은 속도 설정이 아니다.** 이 환경에서는 `config.txt`의 유일한 PCIe 줄이었고, 주석 처리하는 순간 PCIe 버스가 통째로 내려갔다. 장치뿐 아니라 브리지까지 `lspci`에서 사라진다.
2. **PCIe 설정을 바꾼 뒤 `sudo reboot`으로는 부족하다.** 전원을 뽑았다 끼우는 콜드 부팅이 필요하다. "장치가 안 돌아온다"고 헤맸는데 코드를 뽑았다 끼우니 바로 복구됐다.
3. **컴파일은 x86_64 전용이다.** DX-COM(ONNX → `.dxnn`)은 aarch64에서 돌지 않는다. 파이는 런타임만 가능하다. x86 장비에서 컴파일해서 `.dxnn`을 복사해 와야 한다.

## 테스트 환경

```
Raspberry Pi 5
Debian GNU/Linux 13 (trixie), aarch64
kernel 6.18.34+rpt-rpi-2712
DXRT v3.4.0 / RT driver v2.6.0 / PCIe driver v2.5.0 / FW v2.7.4
PCIe Gen3 x1
```

DX-M1 제품 브리프에는 OS 지원이 Ubuntu만 적혀 있지만, DX-AllSuite README는 런타임 환경으로 Debian 13과 aarch64를 명시한다. 브리프 쪽이 최신이 아니다.

## 셋업

전체 과정은 [docs/02-bringup.md](docs/02-bringup.md). 요약하면:

```bash
# 1. PCIe 활성화 (Gen3)
echo "dtparam=pciex1_gen=3" | sudo tee -a /boot/firmware/config.txt
sudo shutdown -h now        # 전원 뽑았다 다시 연결

# 2. 버스에 올라왔는지 확인
lspci | grep -i deepx

# 3. 빌드 준비
sudo apt install -y build-essential dkms git
sudo apt install -y linux-headers-$(uname -r)

# 4. SDK (서브모듈 필수 — 그냥 clone하면 dx-runtime이 빈 폴더다)
git clone https://github.com/DEEPX-AI/dx-all-suite
cd dx-all-suite
git submodule update --init --recursive

# 5. 런타임 + 드라이버 + 펌웨어
./getting-started/runtime-0_install_dx-runtime.sh 2>&1 | tee ~/dxrt_install.log
sudo shutdown -h now        # 다시 콜드 부팅

# 6. 확인
lspci -k -s <장치주소>
dxrt-cli --status
```

성공하면 이렇게 나온다.

```
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
	Subsystem: DEEPX Co., Ltd. DX_M1
	Kernel driver in use: dx_dma_pcie
	Kernel modules: dx_dma
```

드라이버 설치 전에는 같은 장치가 `Mem-`, `BusMaster-`, `IRQ 255`로 뜨고 BAR가 전부 `[disabled]`다. 고장이 아니라 정상이다.

## 링크 폭

```
LnkSta: Speed 8GT/s, Width x1 (downgraded)
```

Gen3로 협상됐지만 레인은 하나다. DX-M1 스펙은 Gen3 x4인데 파이 5가 1레인만 내주므로, 설계 대역폭의 대략 1/4이다. `downgraded`는 속도가 아니라 폭을 가리키는 표기이고 고장이 아니다.

이게 문제가 되는지는 추론 한 번에 얼마나 많은 데이터를 보내느냐에 달렸다. 640×640×3 프레임 기준으로 전송에 1 ms 남짓 걸리는 수준이라, 20 ms 예산 안에서 무시할 정도는 아니지만 지배적이지도 않다. 작은 모델은 아예 영향이 없다. 가정하지 말고 측정할 항목이고, 공개하는 모든 수치의 조건란에 들어가야 한다.

## 저장소 구조

```
docs/       셋업, 트러블슈팅, 벤치마크 방법
logs/       터미널 원본 출력 (가공하지 않음)
results/    벤치마크 결과와 발열 로그
scripts/    환경 수집·모니터링 스크립트
```

`logs/`를 원본 그대로 두는 건 의도적이다. 정리한 출력은 틀리기 쉽고 검증도 불가능하다.

## 측정 재현

모든 수치에는 조건이 붙어야 한다. `scripts/collect-env.sh`가 커널, OS, `config.txt`의 PCIe 줄, `lspci`, 링크 상태, `dxrt-cli` 출력, 온도를 타임스탬프 파일로 덤프한다. 측정 세션 전에 한 번 돌려두면 조건이 기억이 아니라 자동으로 기록된다.

## 라이선스

미정. 여기 있는 터미널 출력과 설정은 직접 작성한 것이고, DEEPX SDK 내용물은 각자의 라이선스를 따른다.
