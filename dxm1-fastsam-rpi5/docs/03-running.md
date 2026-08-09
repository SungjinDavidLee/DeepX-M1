# 03. 실행 절차

## 요약

**FastSAM은 Python example 경로로 실행한다. C++ 바이너리로는 실행되지 않는다.**

이유는 [05-failures.md](05-failures.md)에 있다. 먼저 읽는 것을 권한다.

---

## 0. 사전 확인

```bash
dxrt-cli --status
```

Device 0이 보이고 NPU 3코어가 나오면 정상이다.
안 나오면 [01-environment.md](01-environment.md)의 복구 절차를 따른다.

---

## 1. venv 활성화 (필수)

```bash
source ~/dx-all-suite/dx-runtime/venv-dx-runtime/bin/activate
python3 -c "import dx_engine; print('ok')"
```

`ok`가 나와야 한다. 시스템 파이썬에서는 `dx_engine`이 import되지 않는다.

프롬프트가 `(venv-dx-runtime)`으로 바뀌었는지 확인할 것.

---

## 2. 메모리 안전장치 (권장)

```bash
ulimit -v 4000000
```

프로세스 가상 메모리를 약 4 GB로 제한한다.
Python 경로에서는 OOM이 발생하지 않았지만, 설정을 바꿔가며 실험할 때
**시스템 전체가 멈추는 대신 프로세스만 죽게 하는** 안전장치가 된다.

이 설정은 해당 셸에서만 유효하며, 새 터미널을 열면 사라진다.
반대로, **`ulimit`을 건 셸에서 다른 작업(패키지 설치 등)을 하면 이유 없이 실패**할 수 있으니
실험이 끝나면 새 셸을 여는 것이 낫다.

---

## 3. 실행

```bash
cd ~/dx-all-suite/dx-runtime/dx_app

python3 src/python_example/instance_segmentation/fastsam_s/fastsam_s_sync.py \
    -l 1 --no-display -s --save-dir ~/fastsam_out
```

주요 옵션:

| 옵션 | 의미 |
|---|---|
| `-m <path>` | 모델 경로 (생략 시 `fastsam-s_1024x1024.dxnn` 기본값) |
| `-i <path>` | 입력 이미지 (생략 시 `sample/img/sample_street.jpg`) |
| `-l N` | 반복 횟수. **기본값이 무한이므로 반드시 지정할 것** |
| `--no-display` | 화면 출력 없이 FPS만 |
| `-s` | 결과 이미지 저장 |
| `--save-dir <path>` | 저장 위치 |

비동기 버전은 `fastsam_s_async.py`, C++ 후처리 연동 버전은 `*_cpp_postprocess.py`다.

---

## 4. 결과 확인

```bash
find ~/fastsam_out -type f
```

마스크가 오버레이된 이미지가 생성된다.
결과 예시는 [04-results.md](04-results.md).

---

## 설정 변경

per-model 설정 파일:

```
src/python_example/instance_segmentation/fastsam_s/config.json
```

```json
{
    "score_threshold": 0.7,
    "nms_threshold": 0.45
}
```

`score_threshold`를 낮추면 더 많은 영역이 마스크로 잡힌다.
대신 후처리 시간과 메모리 사용량이 함께 늘어나므로, 낮출 때는 `ulimit`을 반드시 걸어둘 것.

> **주의:** `model_registry.json`의 FastSAM 항목에는 `score_threshold: 0.4`가,
> 실제 예제의 `config.json`에는 `0.7`이 들어 있다. 두 값이 다르다. `[확인]`
> 어느 쪽이 런타임에 적용되는지는 확인하지 않았다. `[확인 불가]`

---

## 실행 경로 비교

| 경로 | 결과 |
|---|---|
| `bin/yolov8n_seg_sync` (C++) | **OOM으로 강제 종료.** 7.84 GB 점유 |
| `python_example/.../fastsam_s_sync.py` | **정상 실행** |

같은 모델, 같은 하드웨어인데 갈린다.
Python 경로는 `dx-modelzoo`의 `FastSAMDecode`와 같은 계열의 후처리를 사용하고,
C++ 바이너리는 YOLOv8-seg용 후처리가 내장되어 있다. `[추론]`
