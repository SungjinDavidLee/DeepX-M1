# Troubleshooting

Everything here is something I actually hit, not a list of things that could theoretically go wrong.

## The whole `0001` bus vanished from lspci

Symptom — `lspci` shows only:

```
0002:00:00.0 PCI bridge: Broadcom Inc. and subsidiaries BCM2712 PCIe Bridge (rev 21)
0002:01:00.0 Ethernet controller: Raspberry Pi Ltd RP1 PCIe 2.0 South Bridge
```

The bridge is gone, not just the device. That's the tell: if the accelerator alone had failed to enumerate, `0001:00:00.0` would still be listed.

Cause — the external PCIe port is disabled. In my case there was exactly one PCIe line in `config.txt`:

```
52:#dtparam=pciex1_gen=3
```

I had commented it out thinking it only selected the link speed. It's also the switch that enables the port. Commenting it out turned PCIe off.

Fix — uncomment it (or use `dtparam=pciex1` if you want Gen2), then power cycle.

```bash
grep -n pcie /boot/firmware/config.txt
```

Confirm there's no `#` before you reboot.

## Device didn't come back after uncommenting

`sudo reboot` was not enough. The device only reappeared after a full power cycle:

```bash
sudo shutdown -h now
# unplug the supply, wait, plug back in
```

A warm reboot doesn't fully reset the PCIe controller. Whenever you change a PCIe-related setting, cut the power. This one cost the most time of anything in the process.

## `git clone` says the directory already exists

```
fatal: destination path 'dx-all-suite' already exists and is not an empty directory.
```

Not an error. You already cloned it. Move on — but check the submodules:

```bash
ls -la ~/dx-all-suite
```

If `dx-runtime`, `dx-compiler` and `dx-modelzoo` show a link count of `2`, they're empty directories and you still need:

```bash
git submodule update --init --recursive
```

## Device shows `Mem-`, `BusMaster-`, `IRQ 255`, BARs `[disabled]`

Normal before the driver is installed. The BIOS/firmware assigned addresses but nothing has claimed the device, so memory decoding is off. After `dx_dma_pcie` binds, these flip to `bus master`, a real IRQ, and enabled BARs.

## `sudo lspci -vv` returns nothing for LnkSta

Without `sudo` the capability block reads `Capabilities: <access denied>`, so there's no `LnkSta` line to match. Add `sudo`.

Also: `/sys/bus/pci/devices/<addr>/current_link_speed` does not exist on this system, on either the endpoint or the bridge. Don't waste time on that path — use `lspci -vv` or `dxrt-cli --status`.

## `Width x1 (downgraded)`

Expected. The DX-M1 is a Gen3 x4 device and the Pi 5 provides one lane. The word refers to link width, not a fault. Speed still negotiates at 8 GT/s.

## runtime-3 script: "YOLOV5S_Face-1.dxnn does not exist"

```
[ERROR] .../getting-started/dxnn/YOLOV5S_Face-1.dxnn does not exist.
[INFO] (HINT) In the dx-compiler environment, use 'getting-started/compiler-4_model_compile.sh' ...
```

That script expects compiled models you don't have yet, and compilation needs an x86_64 host. Either set up a compile machine, or use `dx-runtime/dx_app` instead — it ships prebuilt binaries and its own asset setup scripts.

There are also several `.dxnn` files already present in the checkout:

```bash
find ~/dx-all-suite -name "*.dxnn"
```

## Pasted commands fail with `syntax error near unexpected token ')'`

The command is fine; the paste is broken. Characters get dropped in some terminal/clipboard combinations — `$(uname -r)` arrives as `(uname -r)`, and newlines between commands disappear so two lines merge into one.

Type commands with `$`, `_`, `\` or `|` by hand, or write them into a file first:

```bash
nano run.sh     # type the commands in
bash run.sh
```

Paste one line at a time when in doubt.

## Install script seems hung

It probably isn't. Building the kernel module and the C++ runtime on four A76 cores takes a while. From another terminal:

```bash
top                         # cc1plus / make / ld burning CPU means it's alive
tail -20 ~/dxrt_install.log # log still growing?
vcgencmd measure_temp       # throttling above ~80 C slows it further
```

Real hangs look like 0% CPU with no log movement, or a prompt waiting for input. Don't `Ctrl+C` unless you're sure — a half-installed kernel module makes the next diagnosis harder.

## Before you reboot a shared machine

```bash
who
uptime
ps aux --sort=-%cpu | head
tmux ls; screen -ls
```

Rebooting is non-destructive, but it kills whatever someone else has running. Worth thirty seconds.
