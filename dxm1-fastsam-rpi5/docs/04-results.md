# 04. 결과

## 출력 이미지

![FastSAM-s on DX-M1](../images/fastsam-s_sample_street.png)

입력: `sample/img/sample_street.jpg`
모델: `fastsam-s_1024x1024.dxnn`

### 관찰

- 개, 자동차, 바닥 패널(핑크/초록), 벽면, 나무가 각각 별개 인스턴스로 분리됐다.
  **클래스 라벨 없이 영역만 분리**하는 class-agnostic 동작이 의도대로 나온다. `[확인]`
- **자전거는 마스크로 잡히지 않았다.** 프레임이 가늘고 배경이 비쳐서
  신뢰도가 `score_threshold: 0.7`을 넘지 못한 것으로 보인다. `[추론]`
  임계값을 낮춘 실험은 아직 수행하지 않았다.
- 개 마스크의 경계가 털 부분에서 뭉툭하다.
  프로토타입 마스크 해상도 한계와 INT8 양자화의 복합 영향으로 보인다. `[추론]`
  FP32 기준선과 대조하지 않았으므로 원인을 분리하지 못했다. `[확인 불가]`

---

## 측정치 (⚠️ 잠정)

### 측정 조건

| 항목 | 값 |
|---|---|
| 모델 | `fastsam-s_1024x1024.dxnn` |
| 입력 | `sample/img/sample_street.jpg` |
| 실행 경로 | `python_example` / sync |
| DXRT | v3.4.0, FW v2.7.4, RT driver v2.6.0 |
| PCIe | Gen3 x1 |
| Python | 3.13 (`venv-dx-runtime`) |
| `ulimit -v` | 4000000 |
| 반복 | **N = 1 (warm-up 없음)** |
| config | `score_threshold` 0.7 / `nms_threshold` 0.45 |
| 발열 | `throttled=0x0`, 48–51 °C |

### 결과

| 단계 | 1차 (ms) | 2차 (ms) |
|---|---|---|
| Read | 27.49 | 4.76 |
| Preprocess | 21.40 | 6.01 |
| **Inference (NPU)** | **164.70** | **144.42** |
| Postprocess | 193.71 | 168.45 |
| Render | — | 13.01 |
| Save | — | 6.81 |
| **Overall FPS** | **2.3** | **2.9** |

---

## ⚠️ 이 숫자를 인용하면 안 되는 이유

1. **N = 1이다.** p50/p95/p99가 없다. 단일 샘플은 분포가 아니다.
2. **warm-up이 없다.** 1차와 2차의 Read 시간이 27.49 ms → 4.76 ms로 5.8배 차이 난다.
   파일시스템 캐시 효과다. Preprocess도 3.6배 차이가 난다.
3. **`ulimit -v`가 걸린 상태**로 측정했다. 메모리 할당 동작에 영향을 줬을 가능성을 배제하지 못했다.
4. **비교 기준선이 없다.** CPU(ONNX Runtime FP32) 대조군을 측정하지 않았다.

이 표의 용도는 **"실행에 성공했고 대략 이 정도 규모다"**를 보이는 것까지다.
성능 주장에는 쓸 수 없다.

---

## 짚어둘 것 — Postprocess가 지배적이다

2차 실행 기준으로 Postprocess가 168.45 ms, Inference가 144.42 ms다.
**후처리가 NPU 추론보다 오래 걸린다.**

FastSAM 후처리는 프로토타입 마스크와 계수를 곱해 인스턴스별 마스크를 만든 뒤
NMS를 적용하는데, 이것이 NumPy로 호스트 CPU에서 수행된다. `[추론]`
1024×1024 해상도에서는 이 비용이 크다.

즉 **이 파이프라인의 병목은 NPU가 아니라 호스트 CPU일 가능성이 높다.**
다만 N=1 측정으로 단정할 수 없으므로, 정식 측정으로 확인해야 한다.

---

## 다음에 해야 할 측정

- [ ] warm-up 후 N ≥ 100, p50/p95/p99 산출
- [ ] `ulimit` 해제 상태에서 재측정, 차이 확인
- [ ] `*_cpp_postprocess.py` 버전과 대조 — 후처리 병목 가설 검증
- [ ] async 버전 측정 — 3코어 파이프라이닝 효과 확인
- [ ] `score_threshold` 스윕 (0.3 / 0.4 / 0.5 / 0.7) — 마스크 개수와 후처리 시간의 관계
- [ ] CPU(ONNX Runtime FP32) 기준선
- [ ] 매 실행 후 `vcgencmd get_throttled` 확인
