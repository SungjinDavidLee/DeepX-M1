# Measurement method

## What's being compared

There's no external reference for "is this fast enough", so the comparisons are internal:

| Baseline | Subject | Question |
|---|---|---|
| sync | async | Is the NPU being used fully? |
| yolov8-n | ... yolo11-x | Where does model size start to matter? |
| NPU INT8 | CPU FP32, same model | Why use the accelerator? |

The third one wasn't run. The first two were, and between them they answered the question anyway — see `results/summary.md`.

## Order matters

Run mode first, then model sweep. Doing it the other way means sweeping every model on a non-optimal setting and then repeating the whole thing.

## Protocol

1. `scripts/collect-env.sh` before the session; keep the output with the results.
2. Close other applications. A browser left open moved the numbers enough to notice.
3. Warm up, then measure. The sync sweep used N=300, async N=500, single-model runs N=1000.
4. Change one variable at a time.
5. `vcgencmd get_throttled` after each run. `0x0` means thermal effects can be ruled out.
6. Record ambient conditions and whether a heatsink is fitted.

## What the profiler gives you

`dx_app` templates print a performance summary with per-stage average latency and throughput. Sanity-check it: `Read + Preprocess + Inference + Postprocess` should equal `Total Time / Total Frames` in sync mode. For yolo11-s at N=1000 that was 14.32 + 1.56 + 46.89 + 1.98 = 64.75 ms against a reported 64.8 s / 1000 frames. Consistent.

In async mode the inference figure is turnaround time from submit to callback and includes queue wait, so it is not comparable to the sync figure. Little's law gives another check: 31.9 FPS x 0.1925 s = 6.14, against a reported inflight average of 6.2.

Averages only. No percentiles. That's a real limitation — p99 is what matters for a real-time budget, and it isn't available without patching the app or driving the runtime through its API.

## Caveats to keep attached to the numbers

**Read is inflated on file input.** The same JPEG is re-decoded every iteration, costing 14-18 ms. On a webcam it's 0.64 ms. Don't present it as a pipeline cost.

**The link is x1, not the spec x4.** Any statement about the accelerator itself is bounded by that. In practice PCIe stayed under 5% utilisation, so it didn't bind here — but that's a measured claim, not an assumption.

**Precision differs in any CPU comparison.** NPU INT8 against CPU FP32 is not apples to apples. It is, however, the comparison that matters in practice: those are the two options actually available on this hardware.

**Post-processing may dominate on small models.** NMS and box decoding run on the host. If the stage breakdown shows post-process above inference, that's the finding.

**Thermal state changes the answer.** A cold first run and one twenty minutes in are different measurements. Say which.
