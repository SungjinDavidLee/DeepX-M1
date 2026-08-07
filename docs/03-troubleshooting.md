# Troubleshooting

Everything here happened, in this order, on this machine.

## The whole 0001 bus vanished from lspci

Symptom:

```
0002:00:00.0 PCI bridge: Broadcom Inc. and subsidiaries BCM2712 PCIe Bridge (rev 21)
0002:01:00.0 Ethernet controller: Raspberry Pi Ltd RP1 PCIe 2.0 South Bridge
```

The bridge is gone, not just the device. That's the tell — if the accelerator alone had failed to enumerate, `0001:00:00.0` would still be there.

Cause: the external PCIe port is disabled. There was exactly one PCIe line in `config.txt`:

```
52:#dtparam=pciex1_gen=3
```

I'd commented it out thinking it only set link speed. It's also the switch that enables the port.

Fix: uncomment it, or use `dtparam=pciex1` for Gen2. Then confirm before rebooting:

```bash
grep -n pcie /boot/firmware/config.txt
```

## Device still missing after uncommenting

`sudo reboot` was not enough. It came back only after a full power cycle:

```bash
sudo shutdown -h now
# unplug, wait, plug back in
```

A warm reboot doesn't fully reset the PCIe controller. This cost more time than anything else in the process. Whenever you touch a PCIe setting, cut the power.

## git clone says the directory already exists

```
fatal: destination path 'dx-all-suite' already exists and is not an empty directory.
```

Not an error — it's already cloned. But check the submodules:

```bash
ls -la ~/dx-all-suite
```

If `dx-runtime`, `dx-compiler` and `dx-modelzoo` show a link count of `2` they're empty:

```bash
git submodule update --init --recursive
```

## Device shows Mem-, BusMaster-, IRQ 255, BARs disabled

Normal before the driver is installed. Addresses are assigned but nothing has claimed the device, so memory decoding is off. After `dx_dma_pcie` binds these become `bus master`, a real IRQ, and enabled BARs.

## sudo lspci -vv returns nothing for LnkSta

Without `sudo` the capability block reads `Capabilities: <access denied>`, so there's no `LnkSta` line to match.

Also: `/sys/bus/pci/devices/<addr>/current_link_speed` doesn't exist here, on endpoint or bridge. Don't chase that path — use `lspci -vv` or `dxrt-cli --status`.

## Width x1 (downgraded)

Expected. The DX-M1 is a Gen3 x4 device and the Pi 5 provides one lane. The word refers to width, not a fault. Speed still negotiates at 8 GT/s.

For what it's worth, PCIe was nowhere near saturated in any of the benchmarks — around 40 MB/s of a roughly 985 MB/s link.

## AnchorlessYOLOPostProcess - Aligned outputs are empty

```
[DXAPP] [ERROR] Postprocessing error: AnchorlessYOLOPostProcess - Aligned outputs are empty.
  Unexpected shape
    Output shape [0]: (1, 1496)
Please re-compile the model with the correct output configuration.
```

A `_ppu` model with a host-post-processing binary. PPU variants do NMS and decoding inside the NPU and return a different shape.

Fix: use the non-`_ppu` model, e.g. `yolo11-s_640x640.dxnn` instead of `yolo11-n_640x640_ppu.dxnn`. Or use a matching `*_ppu_*` binary where one exists — `bin/` has `yolov7_ppu_sync` and `yolov7_ppu_async`, but nothing for yolo11.

The error suggests recompiling. Changing the model is what actually fixes it.

## Application never exits

`--loop` defaults to `-1`, which is unlimited. If an error occurs it repeats the message forever. `Ctrl+C` works; `pkill yolov11n_sync` from another terminal if it doesn't. Always pass `-l N`.

## runtime-3 script: "YOLOV5S_Face-1.dxnn does not exist"

That script expects compiled models under `getting-started/dxnn/`, and compilation needs x86_64. Use `dx-runtime/dx_app` instead — prebuilt binaries and its own asset setup.

There are also `.dxnn` files already in the checkout:

```bash
find ~/dx-all-suite -name "*.dxnn"
```

## Pasted commands fail with syntax error

```
bash: syntax error near unexpected token ')'
```

or a Python file that arrives as `for  in range(WARM):`.

The command is fine; the paste is broken. `$`, `_` and backslashes get dropped and newlines between commands disappear, merging two lines into one. `$(uname -r)` arrives as `(uname -r)`.

Type those characters by hand, paste one line at a time, or write the file with a heredoc:

```bash
python3 - <<'PYEOF'
s = '''...script text...'''
open('script.py','w').write(s)
PYEOF
```

## yolo: command not found after pip install

Scripts land in `~/.local/bin`, which isn't on PATH by default:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Or call it through Python:

```bash
python3 -c "from ultralytics import YOLO; YOLO('yolo11s.pt').export(format='onnx', imgsz=640)"
```

## ONNX export: No module named 'onnx'

`onnxruntime` is for inference; export needs `onnx` separately.

```bash
pip install onnx --break-system-packages
```

Two more things about that install. `pip install ultralytics` pulls in torch and the full CUDA stack — several GB of packages that are useless on a Pi. And `onnxslim` fails to install under PEP 668, so the export succeeds but the graph is unsimplified. Worth noting if you publish a CPU comparison, since it disadvantages the CPU side slightly.

## Install script seems hung

Probably isn't. From another terminal:

```bash
top                          # cc1plus / make / ld on CPU means it's working
tail -20 ~/dxrt_install.log  # log still growing?
vcgencmd measure_temp
```

A real hang is 0% CPU with no log movement, or a prompt waiting for input. Don't `Ctrl+C` unless sure — a half-installed kernel module makes the next diagnosis harder.

## Before rebooting a shared machine

```bash
who
uptime
ps aux --sort=-%cpu | head
tmux ls; screen -ls
```

Rebooting is non-destructive but kills whatever someone else has running.
