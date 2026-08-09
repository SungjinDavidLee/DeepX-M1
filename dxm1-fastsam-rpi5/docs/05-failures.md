# 05. 실패 기록

검색해서는 나오지 않는 내용이다. 이 저장소에서 가장 실용적인 문서다.

---

## 실패 1 — C++ 바이너리로 FastSAM 실행 시 OOM

### 증상

```bash
./bin/yolov8n_seg_sync -m assets/models/fastsam-s_1024x1024.dxnn \
    -i sample/img/sample_crowd.jpg --no-display -l 1
```

```
[DXAPP] [INFO] Model loaded: assets/models/fastsam-s_1024x1024.dxnn
[DXAPP] [INFO] Model input size (WxH): 1024x1024
[DXAPP] [INFO] Starting inference...
Killed
```

`-l 3`으로 실행했을 때는 **시스템 전체가 재부팅**됐다.

### 원인 — `dmesg`로 확정 `[확인]`

```
Out of memory: Killed process 2602 (yolov8n_seg_syn)
total-vm:11250864kB, anon-rss:7843760kB
```

**가상 메모리 11.25 GB, 실제 상주 7.84 GB.**
Raspberry Pi 5의 RAM이 7.9 GiB이므로 사실상 전부를 잡았다.

### 원인 가설 `[추론]`

`model_registry.json`을 비교하면 두 모델의 설정 키가 다르다.

| | `yolov8n_seg` | `fastsam_s` |
|---|---|---|
| `obj_threshold` | **0.25** | **없음** |
| `score_threshold` | 0.25 | 0.4 |
| `num_classes` | 80 (YOLOv8 계열 기본) | 1 (class-agnostic) |

두 가지 가능성이 있고, 어느 쪽인지 확정하지 못했다. `[확인 불가]`

1. C++ 바이너리가 `obj_threshold`를 기대하는데 FastSAM config에 그 키가 없어
   임계값이 0으로 떨어지고, **모든 후보가 통과**한다.
2. 후처리가 클래스 수 80을 전제로 채널 오프셋을 계산하는데
   FastSAM은 37 채널(4 box + 1 class + 32 mask coeff)이라 **마스크 계수 자리에서 신뢰도를 읽는다.**

어느 쪽이든 결과는 같다. 검출 후보가 폭증하고, 각각에 대해
1024×1024 마스크 배열을 만들려다 메모리가 폭발한다.

산수로 확인하면: 검출 1000개 × 1024 × 1024 × 4 bytes ≈ **4.2 GB**.
관측된 7.84 GB와 같은 자릿수다.

### 해결

**Python example 경로를 사용한다.** [03-running.md](03-running.md) 참조.

### 이 진단에 도달한 절차 (재현 가능한 형태)

변수를 하나씩만 늘려 어디서 무너지는지 좁혔다.

| 단계 | 명령 | 결과 | 배제된 가설 |
|---|---|---|---|
| 1 | `yolov8n_seg_sync` + `yolov8-n-seg_640x640` | ○ 61.97 ms | 세그멘테이션 경로 자체의 문제 |
| 2 | `yolo26n_obb_sync` + `yolo26-n-obb_1024x1024` | ○ 40.88 ms | **1024 해상도가 원인이라는 가설** |
| 3 | `yolov8n_seg_sync` + `fastsam-s_1024x1024` | ✗ Killed | — |

2번이 결정적이었다. 1024×1024 입력이 이 하드웨어에서 무해하다는 것이 확인되면서
원인이 **FastSAM 고유의 문제**로 좁혀졌다.

---

## 실패 2 — 시스템 재부팅과 PCIe 장치 소실

### 증상

FastSAM 실행 중 Raspberry Pi 5가 예고 없이 재부팅됐다.
부팅 후:

```bash
lspci | grep -i deepx
# (출력 없음)

ls -l /dev/dxrt0
# ls: cannot access '/dev/dxrt0': No such file or directory
```

**드라이버 문제가 아니라 PCIe 열거 자체에서 빠진 상태다.**

### 초기 오진 (기록해둔다)

처음에는 **전원 부족**을 의심했다. 근거는:

- Pi 5 자체가 피크에서 5V/5A를 요구하고, DX-M1이 추가로 최대 5W를 쓴다
- YOLO 640×640에서는 안 나던 문제가 1024×1024에서 났다
- 입력 픽셀 2.56배 → NPU 활성화율 상승 → 순간 전류 증가

**이 가설은 틀렸다.** 두 가지가 반증했다.

1. `yolo26-n-obb_1024x1024`가 같은 조건에서 정상 실행됐다 → 1024 해상도는 무해
2. `dmesg`에서 OOM killer 로그가 나왔다 → 메모리 고갈이 원인

전원 문제였다면 `dmesg`에 아무 기록도 남지 않고 즉시 리셋된다.

### 복구 — `sudo reboot`으로는 안 된다 `[확인]`

```bash
sudo shutdown -h now
```

그다음 **물리적으로:**

1. 전원 케이블 분리
2. **30초 이상 대기** (커패시터 방전)
3. 재연결

`sudo reboot`은 PCIe 링크를 재협상하지 않으므로 이 상태에서는 소용없다.

복구 확인:

```bash
lspci | grep -i deepx      # DEEPX Co., Ltd. DX_M1 (rev 01)
ls -l /dev/dxrt0           # crw-rw-rw- ... 509, 0
dxrt-cli --status          # Device 0 정상 출력
```

---

## 실패 3 — 재부팅 원인 로그가 남지 않음

`journalctl -b -1`을 실행했더니:

```
Specifying boot ID or boot offset has no effect, no persistent journal was found.
```

**저널이 메모리에만 있어서 재부팅과 함께 전부 사라졌다.**
첫 번째 재부팅의 원인을 그 자리에서 확정하지 못한 이유다.

### 대응

```bash
sudo mkdir -p /var/log/journal
sudo systemctl restart systemd-journald
```

**NPU 부하 실험을 시작하기 전에 먼저 해둘 것.**
디스크 여유가 수십 GB 있다면 부담이 없고, 사고 한 번의 원인 규명 가치가 훨씬 크다.

---

## 실패 4 — 터미널 붙여넣기 문자 유실

이 하드웨어/터미널 조합에서 명령을 붙여넣으면 특정 문자가 사라진다.

| 유실되는 문자 | 실제 사례 |
|---|---|
| `_` (밑줄) | `ultralytics.__version__` → `ultralytics.version` |
| `*` (별표) | `find -name "*.json"` → `find -name ".json"` (빈 결과) |
| `\` (역슬래시) | 줄 연속이 깨짐 |
| 개행 | 두 명령이 한 줄로 붙어 `check-sam-0.logpython3` 같은 파일이 생성됨 |

### 대응

명령을 직접 붙여넣지 말고, **heredoc으로 스크립트 파일을 만든 뒤 실행한다.**

```bash
cat > ~/run.sh << 'EOF'
# 명령을 여기 작성
EOF
```

그다음 **반드시 생성을 확인하고** 실행한다.

```bash
wc -l ~/run.sh    # 0이거나 파일이 없으면 붙여넣기가 깨진 것
bash ~/run.sh
```

확인 없이 실행하면 `No such file or directory`가 나면서
"명령이 틀렸나?"를 의심하느라 시간을 버린다.

heredoc 안에서도 밑줄이 유실되는 경우가 있었다.
파이썬 스크립트에서 `__version__` 같은 이름이 필요하면 우회한다.

```python
U = chr(95)
name = "mobile" + U + "sam.pt"
```

---

## 실패 5 — `_ppu` 모델 변형 비호환 (YOLO 작업에서 이월)

| 증상 | 원인 |
|---|---|
| `AnchorlessYOLOPostProcess - Aligned outputs are empty` | `_ppu` 모델을 호스트 후처리 바이너리로 실행함 |

`_ppu` 접미사가 붙은 모델은 전용 `*_ppu_*` 바이너리와 짝을 이룬다.
표준 바이너리로는 non-`_ppu` 모델을 쓸 것.

---

## 실패 6 — `--loop` 기본값이 무한

`-l` 옵션을 생략하면 `--loop` 기본값이 `-1`이라 **영원히 돈다.**
특히 OOM 위험이 있는 실험에서는 치명적이다. **항상 `-l N`을 명시할 것.**

---

## 교훈 요약

1. **변수를 하나씩만 바꿔라.** 실패 1의 원인은 3단계 이진 탐색으로 특정됐다.
2. **저널을 먼저 영구화하라.** 로그 없는 사고는 원인을 잡을 수 없다.
3. **`ulimit -v`를 걸어라.** 프로세스가 죽는 것과 시스템이 죽는 것은 복구 비용이 다르다.
4. **스크립트 생성을 확인한 뒤 실행하라.** `wc -l` 한 줄이 여러 번의 혼란을 막는다.
5. **첫 진단을 의심하라.** 전원 가설은 그럴듯했지만 틀렸고, `dmesg` 한 줄이 뒤집었다.
