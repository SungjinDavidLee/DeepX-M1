# DEEPX DX-M1 on Raspberry Pi 5 — bring-up and YOLO benchmark

Getting a DEEPX DX-M1 M.2 accelerator working on a Raspberry Pi 5, and measuring what it does with YOLO.

I couldn't find a write-up for this combination. The official Raspberry Pi M.2 HAT+ doesn't even fit the module, and the DX-M1 product brief lists an OS support table that turns out to be incomplete. So this repo records what actually worked, what broke, and the numbers that came out.

[한국어](README.ko.md)

## Headline result

DX-M1 handles **YOLO11-x — the largest model in the family — at 33 FPS** on a Raspberry Pi 5.

Below that size the accelerator isn't the limit. The Pi's own CPU is: JPEG decode and render alone account for roughly 30 ms per frame, which caps the pipeline at about 33 FPS no matter which model runs on the NPU.

Live webcam detection ran at **29.8 FPS**, limited by the 30 fps camera rather than by inference.

## Hardware
<img width="4000" height="3000" alt="image" src="https://github.com/user-attachments/assets/ba2f12dd-1bfa-47ad-b825-6f9b348b2223" />


| Part | Used here | Note |
|---|---|---|
| Host | Raspberry Pi 5 | Official active cooler |
| Accelerator | DEEPX DX-M1 M.2 Module (DX-M1BNM5604) | 2280 M-key, 25 TOPS INT8, 4 GB LPDDR5 |
| Carrier | MAKEROBO S457, PCIe to M.2 adapter (Type B) | Any M-key adapter taking **2280** will do |
| PSU | Official 27 W USB-C | 15 W is not enough |
| Camera | HBU-1517 S1.0 USB webcam | 30 fps, optional |

The official Raspberry Pi M.2 HAT+ supports 2230/2242 only. The DX-M1 is 2280 and does not fit. See [docs/01-hardware.md](docs/01-hardware.md).

## Environment

```
Raspberry Pi 5
Debian GNU/Linux 13 (trixie), aarch64
kernel 6.18.34+rpt-rpi-2712
DXRT v3.4.0 / RT driver v2.6.0 / PCIe driver v2.5.0 / FW v2.7.4
PCIe Gen3 x1  (LnkSta: Speed 8GT/s, Width x1 downgraded)
Memory reported by dxrt-cli: LPDDR5 5600 Mbps, 3.92 GiB
```

The DX-M1 product brief lists Ubuntu only under OS support. The DX-AllSuite README is more accurate: the runtime environment supports **Debian 13/12 and aarch64**, which is what this machine is.

## Three things that will cost you an afternoon

**1. `dtparam=pciex1_gen=3` is not just a speed setting.** On a stock Pi 5 install it was the only PCIe line in `config.txt`. Commenting it out took the whole bus down — the bridge disappeared from `lspci`, not just the accelerator.

**2. `sudo reboot` is not enough after a PCIe config change.** Shut down, unplug the supply, wait, plug it back in. I spent real time on a device that "wouldn't come back" and was fine after pulling the cord.

**3. Compilation is x86_64 only.** DX-COM (ONNX → `.dxnn`) does not run on aarch64. The Pi runs the runtime and nothing else. Either use the models that ship with `dx_app`, or compile on an x86 host and copy the `.dxnn` across.

## Setup

Full walkthrough with per-step checks in [docs/02-bringup.md](docs/02-bringup.md).

```bash
# enable PCIe, then power cycle (not reboot)
echo "dtparam=pciex1_gen=3" | sudo tee -a /boot/firmware/config.txt
sudo shutdown -h now

lspci | grep -i deepx

sudo apt install -y build-essential dkms git
sudo apt install -y linux-headers-$(uname -r)

git clone https://github.com/DEEPX-AI/dx-all-suite
cd dx-all-suite
git submodule update --init --recursive     # plain clone leaves dx-runtime empty

./getting-started/runtime-0_install_dx-runtime.sh 2>&1 | tee ~/dxrt_install.log
sudo shutdown -h now                        # power cycle again

lspci -k | grep -A2 -i deepx
dxrt-cli --status
```

Working state:

```
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
	Subsystem: DEEPX Co., Ltd. DX_M1
	Kernel driver in use: dx_dma_pcie
	Kernel modules: dx_dma
```

## Running YOLO

`dx-runtime/dx_app` ships prebuilt binaries and, after `setup_sample_models.sh`, around 170 compiled `.dxnn` models. No compile host needed for this part.

```bash
cd ~/dx-all-suite/dx-runtime/dx_app
./setup_sample_models.sh
./setup_sample_videos.sh

# still image
./bin/yolov11n_async -m assets/models/yolo11-s_640x640.dxnn \
    -i sample/img/sample_crowd.jpg -s

# webcam
./bin/yolov11n_async -m assets/models/yolo11-s_640x640.dxnn -c 0
```

Use models **without** the `_ppu` suffix with these binaries. PPU variants do post-processing inside the NPU and return a different output shape; `yolov11n_sync` fails on them with `AnchorlessYOLOPostProcess - Aligned outputs are empty`.

`--loop` defaults to `-1`, which runs forever. Pass `-l N` explicitly.

## Results

Full tables and interpretation in [results/summary.md](results/summary.md).

Sync — one NPU core, inference is serial, so this isolates NPU latency:

| Model | Inference | Overall FPS |
|---|---|---|
| yolov8-n | 40.24 ms | 17.4 |
| yolo11-s | 46.57 ms | 15.5 |
| yolo11-m | 56.81 ms | 12.9 |
| yolo11-l | 66.33 ms | 11.5 |
| yolo11-x | 91.64 ms | 8.8 |

Async — three cores, stages overlap:

| Model | Overall FPS | vs sync |
|---|---|---|
| yolov8-n | 32.7 | 1.31× |
| yolo11-s | 32.5 | 1.51× |
| yolo11-m | 33.1 | 1.88× |
| yolo11-l | 33.1 | 2.19× |
| yolo11-x | 33.3 | **3.05×** |

The speedup climbs with model size and lands on 3.05× at yolo11-x. The DX-M1 has three NPU cores, and `10.9 × 3 = 32.7` matches the observed 33.3 FPS. That is the crossover: at yolo11-x the NPU is finally the thing doing the waiting. Below it, the host is.

Conditions: PCIe Gen3 x1, 27 W supply, no heatsink on the module, browser closed, sync N=300, async N=500, `sample_crowd.jpg` 640×640, INT8.

Thermals: idle 39 °C, 46 °C after a sustained async run, `throttled=0x0` throughout. No heatsink needed at this load.

## Not measured

- CPU baseline (ONNX Runtime, FP32, same model and image). The export works; the run wasn't done. `scripts/cpu_bench.py` is ready if you want it.
- Detection accuracy. Boxes and labels looked correct by eye, but nothing was scored against ground truth.
- p50/p95/p99. The `dx_app` profiler reports averages only. Percentiles would need per-iteration timings, which means either patching the app or timing through the API directly.

## Layout

```
docs/       hardware selection, bring-up, troubleshooting, method, SAM notes
results/    measurements and interpretation
scripts/    environment capture, sweep runner, CPU baseline
logs/       raw terminal output
```

## Next

[docs/05-sam-notes.md](docs/05-sam-notes.md) collects what carries over if you want to try SAM-family segmentation on the same setup, including the constraints that make it a different problem from YOLO.

## License

Undecided. Terminal output and configuration here are mine; DEEPX SDK contents are under their own license.
