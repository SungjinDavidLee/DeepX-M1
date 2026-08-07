# Results

All numbers measured on one unit. Conditions are listed with each table; a figure without its conditions isn't a measurement.

## Conditions

```
Host        : Raspberry Pi 5, official active cooler
Carrier     : MAKEROBO S457 (PCIe to M.2, Type B)
Accelerator : DEEPX DX-M1 M.2 (DX-M1BNM5604)
PCIe        : Gen3 x1 — LnkSta Speed 8GT/s, Width x1 (downgraded from spec x4)
PSU         : official 27 W USB-C
Cooling     : no heatsink on the DX-M1 module
OS          : Debian 13 (trixie), kernel 6.18.34+rpt-rpi-2712, aarch64
DXRT        : v3.4.0 / RT v2.6.0 / PCIe v2.5.0 / FW v2.7.4
Input       : sample/img/sample_crowd.jpg, 640x640
Precision   : INT8 (.dxnn)
Desktop     : browser closed
```

`--no-display` throughout except where noted.

## Sync — NPU latency

Sync runs pre-process, inference and post-process in series on a single NPU core, so the inference column is close to raw NPU latency for that model.

N = 300.

| Model | Read | Preprocess | **Inference** | Postprocess | Overall FPS |
|---|---|---|---|---|---|
| yolov8-n | 13.84 ms | 1.52 ms | **40.24 ms** | 1.91 ms | 17.4 |
| yolo11-s | 14.24 | 1.55 | **46.57** | 1.96 | 15.5 |
| yolo11-m | 16.68 | 1.58 | **56.81** | 2.17 | 12.9 |
| yolo11-l | 16.64 | 1.58 | **66.33** | 2.13 | 11.5 |
| yolo11-x | 17.83 | 1.61 | **91.64** | 2.27 | 8.8 |

Inference scales with model size as expected — yolo11-x is 2.3× the latency of yolov8-n.

The Read column is an artefact of the benchmark, not a real pipeline cost: the same JPEG is re-read and re-decoded every iteration. On a webcam it drops to 0.64 ms.

## Async — throughput

Async overlaps stages across frames and uses all three NPU cores. The inference figure here is turnaround time from submit to callback, so it includes queue wait and is not comparable to the sync column.

N = 500, `DXRT_DYNAMIC_CPU_THREAD=ON`.

| Model | Read | Preprocess | Inference (turnaround) | Postprocess | Render | Overall FPS | Queue load |
|---|---|---|---|---|---|---|---|
| yolov8-n | 15.62 ms | 3.84 ms | 179.36 ms | 2.11 ms | 10.16 ms | 32.7 | 71.7% |
| yolo11-s | 16.99 | 2.78 | 184.92 | 2.21 | 12.24 | 32.5 | 57.0% |
| yolo11-m | 17.20 | 3.01 | 179.56 | 2.07 | 11.63 | 33.1 | 56.0% |
| yolo11-l | 16.47 | 3.32 | 179.85 | 2.03 | 10.56 | 33.1 | 56.0% |
| yolo11-x | 16.52 | 3.24 | 182.49 | 2.00 | 11.14 | 33.3 | 38.2% |

Inflight average was 6.1–6.2 across all five, capped at 7.

## The interesting part

| Model | sync FPS | async FPS | speedup |
|---|---|---|---|
| yolov8-n | 24.9* | 32.7 | 1.31× |
| yolo11-s | 21.5* | 32.5 | 1.51× |
| yolo11-m | 17.6* | 33.1 | 1.88× |
| yolo11-l | 15.1* | 33.1 | 2.19× |
| yolo11-x | 10.9* | 33.3 | **3.05×** |

\* inference-stage throughput from the sync runs (1000 / inference latency), which is the fair comparison against async overall FPS.

Two things fall out of this.

**Async throughput is flat across model size.** yolo11-x has roughly ten times the compute of yolov8-n and gets the same 33 FPS. If the NPU were the constraint that could not happen. Summing the host-side stages for yolo11-s gives 16.99 + 2.78 + 2.21 + 12.24 = 34.2 ms, or 29.2 FPS in series; with partial thread overlap, 32.5 FPS observed. The host CPU explains the ceiling almost exactly.

**The speedup converges on 3×.** The DX-M1 has three Genesis NPU cores. At yolo11-x, 10.9 × 3 = 32.7 FPS, which is where the host ceiling also sits. That's the crossover point: yolo11-x is the first model in this family where the accelerator is the thing being waited on rather than the Pi.

So the practical statement is that the DX-M1 has headroom left at the largest YOLO11 model, and on a Raspberry Pi 5 the bottleneck for anything smaller is the host, not the accelerator.

PCIe is not implicated. At 33 FPS with a 640×640×3 input that's about 40 MB/s against roughly 985 MB/s available on a Gen3 x1 link — under 5% utilisation.

## Webcam

HBU-1517 S1.0, `-c 0`.

| Mode | Read | Inference | Render | Display | Frames | Overall FPS |
|---|---|---|---|---|---|---|
| sync | 0.64 ms | 49.47 ms | 0.72 ms | 7.66 ms | 313 | 16.2 |
| async | 31.32 ms | 47.00 ms | 0.59 ms | — | 3841 | **29.8** |

Read at 31.32 ms is 31.9 FPS — the camera is a 30 fps device and that is the ceiling. Inflight average dropped to 1.5 (from 6.2 on repeated file input) because frames simply don't arrive fast enough to fill the queue. That also confirms the 180 ms turnaround figure in the async file runs was queue wait rather than compute.

Live detection at 29.8 FPS with a model the Pi's CPU could not run at anything close to real time.

## DXRT_DYNAMIC_CPU_THREAD

The runtime prints a hint suggesting this variable when queue load is low. It made no meaningful difference here.

yolo11-s, async, N=1000:

| | OFF | ON |
|---|---|---|
| Overall FPS | 31.9 | 32.3 |
| Queue load | 60.0% | 58.7% |
| Inflight avg | 6.2 | 6.2 |

+1.3%, within run-to-run variation. Consistent with the bottleneck being host-side work rather than thread scheduling.

## Thermals

| Point | NPU 0/1/2 |
|---|---|
| Idle, cold | 39 / 39 / 39 °C |
| Before async run | 41 / 41 / 41 |
| After async N=1000 (~31 s) | 45 / 46 / 46 |

`vcgencmd get_throttled` returned `throttled=0x0` before and after every run.

No heatsink was fitted. At this workload none is needed — a 5–7 °C rise against a ceiling in the 65–70 °C range. A longer sustained run would be needed to find the steady-state temperature; that wasn't done.

An earlier set of thermal readings was discarded because other applications were running and two benchmarks ran back to back, so the starting point wasn't clean.

## Not measured

**CPU baseline.** ONNX Runtime FP32 on the Pi 5 CPU, same model and image. The ONNX export succeeded (`yolo11s.onnx`, 36.3 MB, 9,443,760 parameters, 21.6 GFLOPs) but the run wasn't done. `scripts/cpu_bench.py` is ready. Note that `onnxslim` failed to install, so the exported graph is unsimplified — worth mentioning if the comparison is ever published, since it slightly disadvantages the CPU side.

**Accuracy.** Detections and labels looked correct on `sample_crowd.jpg`, but nothing was scored. Any claim about INT8 accuracy loss would need a validation set.

**Percentiles.** The `dx_app` profiler reports averages only. p50/p95/p99 would require per-iteration timings — either patch the app or drive the runtime through its API directly. Averages hide tail behaviour, which is what actually matters for a real-time budget.
