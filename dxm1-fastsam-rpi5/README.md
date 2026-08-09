# FastSAM on DEEPX DX-M1 + Raspberry Pi 5

Raspberry Pi 5에 장착한 **DEEPX DX-M1 M.2 NPU** 위에서 **FastSAM-s**를 실행한 기록이다.
실행 과정, 실패한 경로, 그 원인까지 재현 가능한 형태로 남기는 것이 목적이다.

![FastSAM-s segmentation result](images/fastsam-s_sample_street.png)

---

## ⚠️ 먼저 읽을 것 — 이것은 Meta의 SAM이 아니다

이 저장소에서 실행한 모델은 **FastSAM-s**이며, Meta AI의 원조 **Segment Anything Model(SAM)이 아니다.**

| | SAM (Meta, 2023) | FastSAM (CASIA-IVA-Lab) |
|---|---|---|
| 구조 | ViT 이미지 인코더 + 프롬프트 디코더 (2단계) | **YOLOv8-seg 기반 CNN (단일 그래프)** |
| 파라미터 | ViT-B 91M ~ ViT-H 636M | **11.84 M** |
| 학습 데이터 | SA-1B 전량 | SA-1B의 약 2% |
| 프롬프트 처리 | 모델 내부 디코더가 점/박스를 입력으로 받음 | 모델은 "전부 분할"만 수행, 프롬프트는 호스트에서 결과 필터링 |

FastSAM은 SAM의 경량화 버전이 아니라, **같은 태스크(class-agnostic segment-everything)를 다른 아키텍처로 푸는 별개 모델**이다.
MobileSAM·EdgeSAM은 SAM 인코더를 증류한 것이라 "SAM 계열"로 부를 수 있지만, FastSAM은 계보가 다르다.

**DX-AllSuite가 기본 제공하는 347개 `.dxnn` 모델 중 SAM 계열은 `fastsam-s_1024x1024.dxnn` 하나뿐이며,
원조 SAM·MobileSAM·EdgeSAM·SAM2의 컴파일된 모델은 포함되어 있지 않다.** (2026-08 기준, DXRT v3.4.0)

---

## 결과 요약

| 항목 | 값 |
|---|---|
| 모델 | `fastsam-s_1024x1024.dxnn` (57.15 GMACs / 11.84 M params) |
| 하드웨어 | Raspberry Pi 5 + DEEPX DX-M1 (M.2, PCIe Gen3 x1) |
| 실행 경로 | **Python example + `venv-dx-runtime`** |
| NPU 추론 지연 | 약 144–165 ms (N=1, 잠정치) |
| 전체 파이프라인 | 약 2.3–2.9 FPS (N=1, 잠정치) |
| C++ 바이너리 경로 | **실패 (OOM, 7.84 GB 점유 후 강제 종료)** |

> **주의:** 위 지연 수치는 `N=1` 단일 측정이며 warm-up을 거치지 않았다.
> p50/p95/p99가 없으므로 **성능 비교에 인용해서는 안 된다.** 자세한 내용은 [04-results](docs/04-results.md).

---

## 문서

| 문서 | 내용 |
|---|---|
| [01-environment.md](docs/01-environment.md) | 하드웨어·드라이버·SDK 상태와 확인 방법 |
| [02-fastsam-vs-sam.md](docs/02-fastsam-vs-sam.md) | 모델 선정 근거, SAM 계열 비교, NPU 실행 가능성 |
| [03-running.md](docs/03-running.md) | 실행 절차 (재현용) |
| [04-results.md](docs/04-results.md) | 측정 결과와 그 한계 |
| [05-failures.md](docs/05-failures.md) | **실패 기록** — OOM, 시스템 리셋, PCIe 장치 소실 |

**`05-failures.md`가 이 저장소에서 가장 실용적인 문서다.** 검색으로는 나오지 않는 내용이다.

---

## 빠른 실행

```bash
source ~/dx-all-suite/dx-runtime/venv-dx-runtime/bin/activate
cd ~/dx-all-suite/dx-runtime/dx_app
python3 src/python_example/instance_segmentation/fastsam_s/fastsam_s_sync.py \
    -l 1 --no-display -s --save-dir ~/fastsam_out
```

C++ 바이너리(`./bin/yolov8n_seg_sync`)로 이 모델을 실행하면 **시스템이 멈춘다.**
반드시 [05-failures.md](docs/05-failures.md)를 먼저 읽을 것.

---

## 신뢰도 표기

이 저장소는 주장마다 확인 강도를 표기한다.

- `[확인]` — 직접 실행해서 확인했거나 공식 1차 문서로 대조함
- `[추론]` — 일반 기술지식에 기반한 해석, 직접 검증하지 않음
- `[확인 불가]` — 근거를 찾지 못함. 추측으로 채우지 않음

---

## 라이선스 및 출처

- FastSAM: https://github.com/CASIA-IVA-Lab/FastSAM
- DEEPX DX-AllSuite: https://github.com/DEEPX-AI/dx-all-suite
- 이 저장소의 문서와 스크립트는 위 프로젝트들의 라이선스를 따른다.
