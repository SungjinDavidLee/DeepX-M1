# Notes for trying SAM on this setup

Written after finishing the YOLO work, for whoever picks up segmentation next. The hardware and driver stack carry over unchanged; the model side does not.

## What's already done and doesn't need repeating

- DX-M1 enumerates at `0001:01:00.0`, driver `dx_dma_pcie` bound, `/dev/dxrt0` present
- DX-AllSuite cloned at `~/dx-all-suite` with submodules initialised
- `dx_app` built for aarch64, prebuilt binaries in `bin/`
- `setup_sample_models.sh` and `setup_sample_videos.sh` already run — roughly 170 `.dxnn` files in `assets/models/`
- `onnxruntime`, `onnx`, `opencv-python`, `ultralytics` installed under `~/.local`

Check state with:

```bash
dxrt-cli --status
ls ~/dx-all-suite/dx-runtime/dx_app/assets/models/ | wc -l
```

If `dxrt-cli` doesn't find the device, power cycle rather than reboot.

## The main open question

**Does a SAM-family `.dxnn` exist in what's already downloaded?** Nothing in `bin/` is named for SAM, and nothing obviously SAM-shaped turned up in `assets/models/` during the YOLO work — but it wasn't searched for specifically.

```bash
ls ~/dx-all-suite/dx-runtime/dx_app/assets/models/ | grep -iE "sam|mobile|edge|efficient"
ls ~/dx-all-suite/dx-runtime/dx_app/bin/ | grep -iE "sam|seg|zero"
grep -riE "\bsam\b|zero-shot" ~/dx-all-suite/dx-modelzoo/ --include="*.yaml" --include="*.md" | head
```

The DX-AllSuite README lists **Zero-Shot Instance Segmentation** under supported advanced vision tasks, so something in that family is probably supported. Whether a compiled model ships with the SDK is the thing to establish first, because the answer decides how much work this is.

## Three constraints that make SAM different from YOLO

**1. Memory.** `dxrt-cli` reports 3.92 GiB usable. Original SAM (ViT-H) will not fit. Realistic candidates are MobileSAM, EdgeSAM, EfficientSAM, or SAM2-tiny. Check parameter count and input resolution before spending time on a conversion.

**2. Two-stage pipeline.** SAM is an image encoder plus a prompt decoder. The encoder runs once per image and is expensive; the decoder runs per prompt and is cheap. That breaks the single-graph assumption the `dx_app` YOLO templates are built on. Expect to either find a dedicated template or drive the runtime through the API directly.

It also changes what "FPS" means. Encoder throughput and decoder latency are separate numbers, and reporting one figure would be misleading.

**3. Compilation is x86_64 only.** If no prebuilt `.dxnn` exists, you need an x86 Linux host for DX-COM. The compiler workflow is in `getting-started/compiler-*.sh`:

```
compiler-0_install_dx-compiler.sh
compiler-1_download_onnx.sh
compiler-2_setup_calibration_dataset.sh   <-- INT8 calibration
compiler-3_setup_output_path.sh
compiler-4_model_compile.sh
```

Step 2 is the one that matters for quality. Calibration data has to represent the deployment distribution, and for a promptable segmentation model that's a less obvious question than for a detector.

## Method that carried over well

Worth reusing rather than reinventing:

- **Sync isolates per-model latency; async measures throughput.** Running both and comparing the ratio is what revealed the three-core behaviour in the YOLO results. It should work the same way for a segmentation encoder.
- **Sweep models in a loop, change one variable at a time.** `scripts/bench-sweep.sh` takes a model list.
- **Record conditions with every number.** `scripts/collect-env.sh` dumps them.
- **Check `vcgencmd get_throttled` after each run.** One line, and it rules out thermal effects on the numbers.
- **Watch the host stages.** On this hardware, Read and Render alone eat ~30 ms per frame and cap the pipeline near 33 FPS regardless of the model. If a segmentation result lands suspiciously close to 33 FPS, suspect the host before believing the accelerator hit a limit.

## Gotchas that will bite again

| Symptom | Cause |
|---|---|
| `AnchorlessYOLOPostProcess - Aligned outputs are empty` | `_ppu` model with a host-post-processing binary. Use the non-`_ppu` variant, or the matching `*_ppu_*` binary. |
| Runs forever, no exit | `--loop` defaults to `-1`. Always pass `-l N`. |
| `syntax error near unexpected token ')'`, or `for  in range(...)` | Paste corruption — `$`, `_`, backslashes and newlines get dropped. Write scripts with a heredoc instead of pasting. |
| Device gone from `lspci` after a config change | Power cycle, not reboot. |
| `git clone` leaves empty directories | `git submodule update --init --recursive` |

## Sanity check before starting

```bash
cd ~/dx-all-suite/dx-runtime/dx_app
./bin/yolov11n_async -m assets/models/yolo11-s_640x640.dxnn \
    -i sample/img/sample_crowd.jpg --no-display -l 100
```

Should give roughly 32 FPS. If it doesn't, something changed in the environment and that's worth understanding before adding a new model on top.

## Segmentation models already present

Not SAM, but useful as a warm-up or as a comparison point — these were in `assets/models/` and there are matching binaries in `bin/`:

```
yolov8-n-seg / yolov8-m-seg / yolov8-x-seg  (640x640)
yolo11-l-seg (640x640)
yolov5-n-seg / yolov5-l-seg / yolov5-x-seg
deeplabv3plus-drn, deeplabv3_mobilenetv2
segformer_mit-b0, unet_mobilenetv2, yolact
```

Running `yolov8n_seg_sync` first would confirm the segmentation path works end to end before introducing anything that needs compiling.
