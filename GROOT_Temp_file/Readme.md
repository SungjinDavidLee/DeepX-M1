# GR00T N1.7 × Isaac Sim 4.5 — Franka 연동

NVIDIA Isaac GR00T N1.7(3B VLA)을 Isaac Sim 4.5의 Franka Emika Panda에 연동하여
폐루프로 구동한 기록. 서버-클라이언트(ZMQ) 구조로 Python 환경을 분리했다.

과기정통부/IITP「(세부4) 자율행동체를 위한 온디바이스 AI 반도체 기반 특화
라이브러리 기술개발」수행 중 작성.

> **신뢰도 표기:** `[확인]` 직접 실행/측정, `[추론]` 근거 기반 해석, `[확인 필요]` 미검증

---

## 1. 결과

Franka가 GR00T의 출력으로 구동됨을 확인했다. `[확인]`

| 항목 | 상태 |
|---|---|
| Isaac Sim 4.5 기동 (드라이버 535) | 완료 |
| Franka + 큐브 씬 구성 | 완료 |
| 카메라 2대 → 관측 생성 | 완료 |
| ZMQ ↔ GR00T 정책 서버 | 완료 |
| 관절 7축 구동 | 완료 |
| 그리퍼 구동 | 완료 |
| 태스크 수행(집기·옮기기) | **미달성** — 5장 참조 |

관절 변화량(30스텝, 절대값 합): 0.101 ~ 0.294 rad.
값이 매 스텝 달라지고 한 방향으로 누적되므로, 무작위 지터가 아니라
일관된 정책 출력으로 판단된다. `[추론]`

---

## 2. 환경

| 항목 | 값 |
|---|---|
| GPU | RTX 3090 24GB × 2 |
| OS / 커널 | Ubuntu 22.04.5 / 5.15.0-139-generic |
| NVIDIA 드라이버 | 535.309.01 (CUDA 12.2) |
| GLIBC | 2.35 |
| 정책 서버 | Isaac-GR00T, Python 3.12 (uv), GPU 0 |
| 시뮬레이터 | Isaac Sim 4.5.0 (pip), Python 3.10 |
| 모델 | `nvidia/GR00T-N1.7-3B` |
| embodiment tag | `OXE_DROID_RELATIVE_EEF_RELATIVE_JOINT` |

GR00T는 Python 3.12를, Isaac Sim 4.x는 3.10을 요구하므로 단일 환경에 넣을 수 없다.
환경 분리는 우회가 아니라 정상 설계다.

---

## 3. 구조

```mermaid
flowchart LR
    subgraph SIM["venv-isaacsim / Python 3.10"]
        CAM["Camera x2<br/>exterior, wrist<br/>256x256 RGB"]
        FR["Franka Panda<br/>7 joints + gripper"]
        OBS["관측 조립<br/>video / state / language"]
        ACT["관절 목표 적용"]
    end

    subgraph SRV["Isaac-GR00T / Python 3.12 / GPU0"]
        VLM["Cosmos-Reason2-2B<br/>VLM backbone"]
        DIT["DiT head<br/>1.09B params"]
    end

    CAM --> OBS
    FR -- "joint_position<br/>eef_9d" --> OBS
    OBS -- "ZMQ REQ :5555<br/>msgpack + msgpack-numpy" --> VLM
    VLM --> DIT
    DIT -- "action chunk<br/>(1, 40, 7)" --> ACT
    ACT --> FR
```

---

## 4. 관측 스키마

공개 문서에 명세가 없어 서버의 `check_observation` 오류 메시지를 역추적해 확정했다. `[확인]`

```python
observation = {
    "video": {
        "exterior_image_1_left": np.ndarray,  # (B, T, H, W, C) uint8, T=2
        "wrist_image_left":      np.ndarray,  # (B, T, H, W, C) uint8, T=2
    },
    "state": {
        "eef_9d":           np.ndarray,  # (B, T, 9) float32, XYZ + ROT6D
        "gripper_position": np.ndarray,  # (B, T, 1) float32
        "joint_position":   np.ndarray,  # (B, T, 7) float32
    },
    "language": {
        "annotation.language.language_instruction": [["..."]],  # (B, T)
    },
}
```

응답: `[action, info]`, action의 각 키는 `(1, 40, D)`.

### 확정 과정

| 시도 | 오류 | 수정 |
|---|---|---|
| 1 | `Observation must contain a 'video' key` | 평탄화 키(`video.xxx`) → 중첩 dict |
| 2 | `must be shape (B,T,H,W,C), got (2,256,256,3)` | 배치 차원 추가 (B=1, T=2) |
| 3 | `SVD did not converge` | `eef_9d` 회전을 영벡터 → 단위 ROT6D |
| 4 | — | 통과 |

3번은 `eef_9d` 후반 6개가 회전행렬의 첫 두 열(ROT6D)이기 때문이다.
영행렬은 정규직교화가 불가능해 SVD가 발산한다.
단위 회전은 `[1,0,0, 0,1,0]`.

---

## 5. 미달성 — 폐루프 발산

팔이 큐브 방향으로 접근하다가, 어느 시점에 상방으로 뻗은 뒤 복귀하지 못한다. `[확인]`

```
접근 → 관절이 한계 근처로 이동 → 카메라 시야가 학습 분포를 벗어남
     → 모델 출력이 더 이상해짐 → 시야가 더 벗어남 → 고착
```

모델 출력이 다음 관측을 바꾸기 때문에, 한 번 분포 밖으로 나가면
스스로 복귀할 경로가 없다.

**오픈루프 지표로는 이 실패가 보이지 않는다.** 동일 모델의 오픈루프
MSE는 0.0200이었고, 추론 지연도 정상이었다. 폐루프에서만 드러난다.

원인 후보:

| 후보 | 근거 | 상태 |
|---|---|---|
| 체크포인트 미스매치 | DROID 사전학습 베이스이며 이 씬·카메라 배치를 학습한 적 없음 | 유력 `[추론]` |
| `eef_9d` 회전 고정 | RELATIVE 액션의 기준점이 실제와 불일치 → 보정이 한 방향 누적 | 부분 수정, 재현 지속 |
| 관절 한계 | 한계 근처에서 카메라 자세가 급변 | 클램프 적용 |

체크포인트 미스매치가 원인이라면 코드 수정으로는 해결되지 않으며,
파인튜닝 또는 태스크 학습된 체크포인트(`GR00T-N1.7-LIBERO` 등)가 필요하다.

---

## 6. 예측이 틀렸던 항목

작업 전 세운 판단 중 실측으로 뒤집힌 것.

### 6-1. 드라이버 535로는 Isaac Sim이 안 돌 것이다 → **틀림**

Isaac Sim이 `Installed driver: 535.53`으로 오독하고 지원 범위
`[0.0, 535.129)`에 걸린다. 실제 드라이버는 535.309.01이다.

Vulkan 마이너 버전 필드가 8비트라 256 이상에서 감긴다.

| 실제 | 보고값 | 계산 |
|---|---|---|
| 535.**309**.01 (본 환경) | 535.**53** | 309 − 256 = 53 |
| 535.**274**.02 (타 보고 사례) | 535.**18** | 274 − 256 = 18 |

드라이버는 요구치를 충족하며, 검증 로직만 잘못됐다.
드라이버 교체 없이 아래로 우회했다.

```python
import sys
sys.argv += ["--/rtx/verifyDriverVersion/enabled=false"]
from isaacsim import SimulationApp
```

이 두 줄은 모든 Isaac Sim 스크립트 최상단에 필요하다.

### 6-2. `joint_position`이 RELATIVE이므로 델타다 → **틀림**

modality config에 `rep: RELATIVE`로 표기되어 있으나,
서버가 절대각으로 변환해 내보낸다.

| 관절 | 입력 state | 출력 step0 |
|---|---|---|
| j2 | −0.600 | −0.545 |
| j4 | −2.200 | −2.198 |
| j6 | 1.600 | 1.649 |

델타로 간주해 현재각에 더하면 관절이 2배로 튄다. **그대로 대입해야 한다.**

---

## 7. 재현

### 7-1. 정책 서버 (터미널 A)

```bash
cd ~/Isaac-GR00T
export CUDA_VISIBLE_DEVICES=0
uv run python gr00t/eval/run_gr00t_server.py \
  --model-path nvidia/GR00T-N1.7-3B \
  --embodiment-tag OXE_DROID_RELATIVE_EEF_RELATIVE_JOINT \
  --device cuda:0
```

`Server ready — listening on 0.0.0.0:5555` 출력을 확인한다.

### 7-2. Isaac Sim 환경 (최초 1회)

```bash
uv venv --python 3.10 --seed ~/venv-isaacsim
source ~/venv-isaacsim/bin/activate
uv pip install "isaacsim[all,extscache]==4.5.0" --extra-index-url https://pypi.nvidia.com
uv pip install pyzmq msgpack msgpack-numpy
```

첫 실행 시 익스텐션을 레지스트리에서 받아오므로 10분 이상 소요된다.

### 7-3. 시뮬레이션 클라이언트 (터미널 B)

```bash
source ~/venv-isaacsim/bin/activate
python scripts/franka_groot_client.py
```

---

## 8. 측정 조건

수치를 인용할 때 아래 조건을 함께 명시할 것. 조건 없는 수치는 재현 불가.

```
날짜        2026-08-13
하드웨어    RTX 3090 (CUDA_VISIBLE_DEVICES=0), 드라이버 535.309.01
모델        GR00T-N1.7-3B base (파인튜닝 없음)
embodiment  OXE_DROID_RELATIVE_EEF_RELATIVE_JOINT
카메라      256×256 RGB × 2 (exterior, wrist), T=2
액션        chunk 40 중 16 사용, 목표당 물리 3스텝
씬          기본 지면 + DynamicCuboid 0.05m
```

DLSS 경고(`Render resolution (128,128) is below minimal 300`)가 발생했다.
실제 렌더 해상도가 설정값과 다를 가능성이 있어 확인이 필요하다. `[확인 필요]`

---

## 9. 다음 단계

| 순서 | 내용 | 선행 조건 |
|---|---|---|
| 1 | 렌더 해상도 실제값 확인 (DLSS 경고) | 없음 |
| 2 | `eef_9d` 회전을 EEF 실제 포즈에서 계산 | 없음 |
| 3 | 태스크 학습 체크포인트 전환 + IK 연결 | 액션 공간이 EEF 델타로 바뀜 |
| 4 | 온디바이스 이식 검토 | CLIKA 계정(8월말), H1 NPU(11월) |

3번은 본 저장소 범위 밖이며 별도 판단이 필요하다.

---

## 10. 한계

- 태스크 성공률을 측정하지 않았다. 팔의 구동만 확인했다.
- 그리퍼 액션은 적용했으나 물체 파지에는 이르지 못했다.
- 지연·처리율을 이번 작업에서 측정하지 않았다. 연동 확인이 목적이었다.
- DROID 베이스 체크포인트는 본 씬의 카메라 배치를 학습한 적이 없다.
  구동은 확인되나 태스크 수행을 기대할 근거는 없다.
