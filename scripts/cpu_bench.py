"""
CPU baseline for comparison against the NPU inference figure.

ONNX Runtime, FP32, CPU execution provider. Times the inference call only,
so the number lines up with the "Inference" row of the dx_app profiler.

    yolo export model=yolo11s.pt format=onnx imgsz=640
    python3 cpu_bench.py

Run from dx_app so the sample image path resolves. Start with N small -
FP32 on four A76 cores is slow.

Note: if onnxslim was not installed, the exported graph is unsimplified,
which disadvantages the CPU side slightly. Say so if you publish the result.
"""

import time
import cv2
import numpy as np
import onnxruntime as ort

MODEL = "yolo11s.onnx"
IMG = "sample/img/sample_crowd.jpg"
N = 100
WARM = 10

sess = ort.InferenceSession(MODEL, providers=["CPUExecutionProvider"])
name = sess.get_inputs()[0].name

img = cv2.imread(IMG)
if img is None:
    raise SystemExit("could not read " + IMG)

x = cv2.resize(img, (640, 640))
x = cv2.cvtColor(x, cv2.COLOR_BGR2RGB).transpose(2, 0, 1)
x = (x.astype(np.float32) / 255.0)[None]

for i in range(WARM):
    sess.run(None, {name: x})

t = []
for i in range(N):
    st = time.perf_counter()
    sess.run(None, {name: x})
    t.append((time.perf_counter() - st) * 1000)

t = np.array(t)
print("model :", MODEL)
print("N     :", N, "(warmup %d)" % WARM)
print("mean  : %.2f ms" % t.mean())
print("p50   : %.2f ms" % np.percentile(t, 50))
print("p95   : %.2f ms" % np.percentile(t, 95))
print("p99   : %.2f ms" % np.percentile(t, 99))
print("FPS   : %.2f" % (1000.0 / t.mean()))
