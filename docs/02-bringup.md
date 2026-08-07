# Bring-up

Each step has a check. Don't move past one until it passes, or you won't know which layer broke.

## 0. Assemble

Module into the M.2 slot, FFC cable between the adapter and the Pi's PCIe connector, 27 W supply. The FFC has a lock at both ends — open it, seat the cable fully, close it. A partly seated cable looks exactly like a dead device.

## 1. Enable PCIe

On a stock Pi 5 the external PCIe port is off:

```bash
sudo cp /boot/firmware/config.txt ~/config.txt.bak
echo "dtparam=pciex1_gen=3" | sudo tee -a /boot/firmware/config.txt
```

Gen3 isn't officially guaranteed by Raspberry Pi but worked here. `dtparam=pciex1` gives Gen2 with the port still enabled. The important thing is that **one of these lines exists** — removing it turns the bus off entirely.

Power cycle properly:

```bash
sudo shutdown -h now
# unplug the supply, wait ~30 s, plug back in
```

**Check:**

```bash
lspci
```

```
0001:00:00.0 PCI bridge: Broadcom Inc. and subsidiaries BCM2712 PCIe Bridge (rev 21)
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
0002:00:00.0 PCI bridge: Broadcom Inc. and subsidiaries BCM2712 PCIe Bridge (rev 21)
0002:01:00.0 Ethernet controller: Raspberry Pi Ltd RP1 PCIe 2.0 South Bridge
```

The `0002` bus is the Pi's own south bridge and is always present. You want `0001`.

If the `0001` bus is missing **including the bridge**, the port is off or the cable isn't seated. If the bridge is there but the device isn't, look at the module.

At this point `lspci -v` shows `Mem-`, `BusMaster-`, `IRQ 255` and every BAR `[disabled]`. Nothing is wrong — no driver has claimed it yet.

## 2. Build prerequisites

```bash
sudo apt update
sudo apt install -y build-essential dkms git
sudo apt install -y linux-headers-$(uname -r)
```

Headers must match `uname -r` exactly. The Raspberry Pi repository tracks the shipped kernel closely, so this generally just works — on this machine `linux-headers-6.18.34+rpt-rpi-2712` was already installed.

Do **not** run `apt upgrade`. A kernel bump mid-bring-up invalidates the module you're about to build, and on a shared machine it isn't yours to do.

## 3. SDK

```bash
cd ~
git clone https://github.com/DEEPX-AI/dx-all-suite
cd dx-all-suite
git submodule update --init --recursive
```

The second command isn't optional. A plain clone leaves `dx-runtime`, `dx-compiler` and `dx-modelzoo` as empty directories, and the driver source lives in `dx-runtime/dx_rt_npu_linux_driver`.

**Check:** `ls dx-runtime` lists `dx_app  dx_fw  dx_rt  dx_rt_npu_linux_driver  dx_stream` plus `install.sh`.

## 4. Runtime, driver, firmware

```bash
./getting-started/runtime-0_install_dx-runtime.sh 2>&1 | tee ~/dxrt_install.log
```

Keep the log. If something fails it's the only evidence you have.

This wraps `dx-runtime/install.sh --all`: builds the kernel module, installs firmware, builds the runtime libraries. It takes a while on four A76 cores. From another terminal, `top` showing `cc1plus`/`make` burning CPU means it's alive rather than hung.

Flags if needed: `--exclude-fw`, `--exclude-driver`, `--force`.

Power cycle again afterwards.

## 5. Verify

```bash
lspci -k -s 0001:01:00.0
```

```
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
	Subsystem: DEEPX Co., Ltd. DX_M1
	Kernel driver in use: dx_dma_pcie
	Kernel modules: dx_dma
```

```bash
lspci -s 0001:01:00.0 -v | head -5
```

```
Flags: bus master, fast devsel, latency 0, IRQ 183
Memory at 1800000000 (64-bit, prefetchable) [size=8M]
Memory at 1b80000000 (32-bit, non-prefetchable) [size=1M]
```

Three things changed since step 1: a driver is bound, `bus master` is set so DMA is enabled, and a real IRQ replaced 255. BAR0 was also remapped as prefetchable.

```bash
ls /dev/dx*        # /dev/dxrt0
dxrt-cli --status
```

```
DXRT v3.4.0+fad14d6
 * Device 0: M1, Accelerator type
 * RT Driver version   : v2.6.0
 * PCIe Driver version : v2.5.0
 * FW version          : v2.7.4
 * Memory : LPDDR5 5600 Mbps, 3.92GiB
 * Board  : M.2, Rev 1.0
 * PCIe   : Gen3 X1 [01:00:00]
NPU 0: voltage 750 mV, clock 1000 MHz, temperature 39'C
NPU 1: voltage 750 mV, clock 1000 MHz, temperature 39'C
NPU 2: voltage 750 mV, clock 1000 MHz, temperature 39'C
```

Three NPU cores, matching the three Genesis NPU blocks in the product brief's block diagram. The 3.92 GiB is the two 2 GB LPDDR5 channels.

Link status:

```bash
sudo lspci -vv -s 0001:01:00.0 | grep LnkSta
# LnkSta: Speed 8GT/s, Width x1 (downgraded)
```

`sudo` is required — without it the capability block reads `<access denied>` and the grep matches nothing.

`/sys/bus/pci/devices/*/current_link_speed` does not exist on this system, on either the endpoint or the bridge. Use `lspci -vv` or `dxrt-cli --status`.

## 6. Run something

```bash
cd ~/dx-all-suite/dx-runtime/dx_app
./setup_sample_models.sh
./setup_sample_videos.sh

./bin/yolov11n_async -m assets/models/yolo11-s_640x640.dxnn \
    -i sample/img/sample_crowd.jpg -s
```

Two things to know before you start:

**Use models without the `_ppu` suffix** with these binaries. PPU variants do post-processing inside the NPU and return a different output shape. `yolov11n_sync` fails on them with `AnchorlessYOLOPostProcess - Aligned outputs are empty. Output shape [0]: (1, 1496)`. The error suggests recompiling; changing model is what actually fixes it.

**`--loop` defaults to `-1`** and runs forever. Pass `-l N`.

Sync runs the pipeline in series and is what you want for latency. Async overlaps stages across frames and uses all three cores — that's throughput. Measure both; they answer different questions, and the ratio between them is informative in itself.

`getting-started/runtime-3_run_example_using_dxrt.sh` expects specific `.dxnn` files under `getting-started/dxnn/` and will point you at the compiler if they're absent. That path needs an x86 host. The `dx_app` route above doesn't.
