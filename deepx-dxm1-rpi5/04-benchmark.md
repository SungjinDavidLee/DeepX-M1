# Benchmark

Results are not in yet. This file records the method first, so the numbers can't be shaped to fit a conclusion afterwards.

## What is being compared

There is no external reference for "is this good", so the comparison is internal:

| Baseline | Subject | Question |
|---|---|---|
| Same model, ONNX Runtime on the Pi 5 CPU (FP32) | `.dxnn` on the NPU (INT8) | What does the accelerator buy, and at what accuracy cost? |
| Sync template | Async template | Latency vs throughput on the same model |
| Vendor-published figures | This unit | How much does the Gen3 x1 host constraint cost? |

The CPU baseline is the important one. Same input, same model, same machine — the only variable is where inference runs and at what precision.

## Metrics

- **Latency**: p50 / p95 / p99. Not the mean. Tail latency is what breaks a real-time budget.
- **Stage breakdown**: pre-process / transfer / inference / post-process. The `dx_app` templates print this on exit.
- **Throughput**: FPS, batch size 1.
- **Accuracy**: detections and confidence scores on identical images, FP32 CPU vs INT8 NPU.
- **Thermal**: NPU core temperature under sustained load, sampled with `dxrt-cli -m 1`.
- **Power**: wall measurement if a meter is available. Idle and loaded.

## Protocol

1. Run `scripts/collect-env.sh` and keep the output alongside the results.
2. Fix the CPU governor and record it.
3. Warm up 100 iterations, discard.
4. Measure N = 1000.
5. Log the raw per-iteration array, not just the summary. Percentiles can be recomputed from raw samples; summaries can't be un-summarised.
6. Record ambient temperature and whether a heatsink is fitted.
7. Repeat at least three times. Report spread.

p99 is unstable at low sample counts — a handful of points determine it. If N is small, say so rather than quoting a number that isn't reproducible.

## Conditions block

Every result table carries this. A number without its conditions is not a measurement.

```
Host        : Raspberry Pi 5
Carrier     : MAKEROBO S457 (PCIe to M.2, Type B)
PCIe        : Gen3 x1
PSU         : official 27 W
Cooling     : Pi active cooler; DX-M1 heatsink <yes/no>
OS          : Debian 13 (trixie), kernel 6.18.34+rpt-rpi-2712, aarch64
DXRT        : v3.4.0 / RT v2.6.0 / PCIe v2.5.0 / FW v2.7.4
Governor    : <value>
Ambient     : <°C>
Warm-up / N : 100 / 1000
```

## Result template

| Model | Backend | Precision | Mode | p50 (ms) | p95 | p99 | FPS | NPU temp (max) |
|---|---|---|---|---|---|---|---|---|
| yolov11n | CPU (ORT) | FP32 | sync | | | | | — |
| yolov11n | DX-M1 | INT8 | sync | | | | | |
| yolov11n | DX-M1 | INT8 | async | | | | | |

## Things to be careful about

- **Precision is not matched.** CPU FP32 against NPU INT8 is not an apples-to-apples latency comparison, and the table must say so. It is, however, the comparison that matters in practice.
- **The link is x1, not x4.** Any conclusion about the accelerator itself is bounded by that. Running the same module in an x86 host with a full x4 slot would separate "the NPU is the bottleneck" from "the link is the bottleneck" — that difference is itself a measurement worth making.
- **Post-processing may dominate.** NMS and box decoding run on the host CPU. If the stage breakdown shows post-process larger than inference, that's the finding, and it's a common one on small models.
- **Small models may not benefit at all.** Quantisation and transfer overhead can exceed the compute saved. That's a result, not a failure.
- **Thermal state changes the answer.** A cold first run and a run twenty minutes in are different measurements. Report which one it is.
