# 02. FastSAM과 SAM은 무엇이 다른가

"SAM을 NPU에서 돌린다"는 목표를 세웠을 때 가장 먼저 확정해야 하는 것이 **어떤 SAM인가**다.
이름이 비슷한 모델 여럿이 서로 다른 계보를 가지고 있고, NPU 실행 난이도가 완전히 다르다.

---

## SAM 계열 비교

| 모델 | 만든 곳 | 인코더 | 파라미터 | 계보 |
|---|---|---|---|---|
| SAM (ViT-B/L/H) | Meta AI | ViT | 91M / 308M / 636M | 원조 |
| MobileSAM | Kyung Hee Univ. | TinyViT | 약 10M | **SAM 인코더 증류** |
| EdgeSAM | S-Lab NTU | RepViT (CNN) | 약 9M | **SAM 인코더 증류** |
| SAM2 | Meta AI | Hiera + memory | 39M ~ 224M | 원조 후속 |
| **FastSAM** | **CASIA-IVA-Lab** | **YOLOv8-seg** | **11.84M** | **별개 아키텍처** |

MobileSAM과 EdgeSAM은 **SAM의 인코더를 증류하고 디코더는 Meta 원본을 그대로 사용**한다.
그래서 "SAM 계열"이라 부르는 것이 정당하다.

FastSAM은 다르다. YOLOv8-seg를 SA-1B 데이터의 약 2%로 학습시켜
**class-agnostic segment-everything이라는 같은 태스크를 수행하게 만든 것**이다.
논문에서도 SAM의 경량 버전이 아니라 **경쟁 모델**로 비교된다.

### 구조적 차이가 실행 방식을 바꾼다

```
SAM 계열 (2단계)
  이미지 → [ViT 인코더] → embedding  ← 이미지당 1회, 무겁다
           프롬프트(점/박스) + embedding → [디코더] → 마스크  ← 프롬프트당 1회, 가볍다

FastSAM (1단계)
  이미지 → [YOLOv8-seg] → 모든 인스턴스 마스크  ← 1회
           프롬프트는 호스트에서 결과를 필터링
```

이 차이 때문에 SAM 계열은 `.dxnn` 파일이 **2개**(인코더/디코더) 필요하고,
`dx_app`의 단일 그래프 전제가 깨진다. FastSAM은 그런 문제가 없다.

---

## 왜 FastSAM이었나 — 실행 가능성 판정

DX-AllSuite가 기본 제공하는 347개 `.dxnn` 중 SAM 계열은 `fastsam-s_1024x1024.dxnn` **하나뿐이다.** `[확인]`

```bash
ls ~/dx-all-suite/dx-runtime/dx_app/assets/models/ | grep -iE "sam|mobile|edge|efficient"
# fastsam-s_1024x1024.dxnn  ← 유일
```

Model Zoo에도 정식 태스크로 등록되어 있다.

```
dx-modelzoo/src/dx_modelzoo/models/cv/zero_shot_instance_segmentation/fastsam/
├── custom_ops.py                 # FastSAMDecode 후처리 구현
└── fastsam-s_1024x1024.yaml      # 스펙·전처리·양자화 프로파일
```

### 다른 SAM 계열을 쓰려면

| 필요한 것 | 비고 |
|---|---|
| **x86_64 리눅스 호스트** | DX-COM 컴파일러는 x86 전용. Pi 5에서는 컴파일 불가 |
| 인코더·디코더 ONNX | 2개 파일 |
| INT8 캘리브레이션 데이터셋 | 배포 분포를 대표해야 함 |
| 2단계 실행 코드 | 기존 예제로는 안 됨. `dx_engine` API 직접 사용 |
| op 커버리지 통과 | ViT의 attention·LayerNorm이 관건 `[확인 불가]` |

EdgeSAM은 인코더가 RepViT — 재파라미터화된 순수 CNN이라
NPU op 커버리지 관점에서 SAM 계열 중 가장 유리할 것으로 보인다. `[추론]`
다만 실제 컴파일 성공 여부는 DX-COM에 넣어보기 전까지 알 수 없다. `[확인 불가]`

**이 저장소는 컴파일 없이 실행 가능한 FastSAM만 다룬다.**

---

## FastSAM-s 스펙

`dx-modelzoo` yaml 기준. `[확인]`

| 항목 | 값 |
|---|---|
| 입력 | `1, 3, 1024, 1024` float32, NCHW |
| 연산량 | 57.15 GMACs |
| 파라미터 | 11.84 M |
| 전처리 | letterbox(edge pad, 값 114) → `/255` → BGR2RGB → transpose → expand |
| 후처리 | `fastsam_decode` (proto × coeff → sigmoid → 박스로 crop → NMS) |
| 출력 | 검출 박스 + 32개 마스크 계수 + 프로토타입 마스크 브랜치 |
| 평가 | COCO zero-shot, AR@10 / AR@100 / AR@1000 |

`model_registry.json` 등록 내용:

```json
{
  "model_name": "fastsam_s",
  "dxnn_file": "fastsam-s_1024x1024.dxnn",
  "original_name": "FastSAM-s",
  "csv_task": "ISEG",
  "add_model_task": "instance_segmentation",
  "postprocessor": "yolov8seg",
  "input_width": 1024,
  "input_height": 1024,
  "config": {
    "score_threshold": 0.4,
    "nms_threshold": 0.45
  },
  "source": "auto_classify",
  "supported": true
}
```

---

## 문서·발표에서 지켜야 할 표기

이 구분을 흐리면 결과 전체의 신뢰가 무너진다.

| ❌ 쓰지 말 것 | ✅ 대신 |
|---|---|
| "SAM을 NPU에서 실행했다" | "FastSAM-s를 NPU에서 실행했다" |
| "SAM 경량 버전을 썼다" | "SAM과 같은 태스크를 수행하는 별개 모델을 썼다" |
| "Segment Anything을 포팅했다" | "SDK가 제공하는 컴파일된 FastSAM 모델을 실행했다" |
