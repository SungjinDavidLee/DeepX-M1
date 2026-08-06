# Bring-up

Order matters here. Each step has a check; don't move on until it passes, or you won't know which layer broke.

## 0. Assemble

Module into the M.2 slot, FFC cable between the carrier and the Pi's PCIe connector, 27 W supply. The FFC has a lock on both ends — open it, seat the cable fully, close it. A partly seated cable produces exactly the same symptom as a dead device.

## 1. Enable PCIe

On a stock Pi 5 the external PCIe port is off. Turn it on:

```bash
sudo cp /boot/firmware/config.txt ~/config.txt.bak
echo "dtparam=pciex1_gen=3" | sudo tee -a /boot/firmware/config.txt
```

Gen3 is not officially guaranteed by Raspberry Pi, but it worked here. If you hit instability, `dtparam=pciex1` gives you Gen2 with PCIe still enabled — the important thing is that *one of these lines is present*. Removing the line entirely turns the whole bus off.

Then power cycle properly:

```bash
sudo shutdown -h now
# unplug the supply, wait ~30 s, plug back in
```

**Check:**

```bash
lspci
```

You should see two bridges and the accelerator:

```
0001:00:00.0 PCI bridge: Broadcom Inc. and subsidiaries BCM2712 PCIe Bridge (rev 21)
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
0002:00:00.0 PCI bridge: Broadcom Inc. and subsidiaries BCM2712 PCIe Bridge (rev 21)
0002:01:00.0 Ethernet controller: Raspberry Pi Ltd RP1 PCIe 2.0 South Bridge
```

The `0002` bus is the Pi's own south bridge and is always there. The one you care about is `0001`.

If the `0001` bus is missing **entirely** — bridge included — the port is off or the cable isn't seated. If the bridge is there but the device isn't, look at the module and the M.2 seating.

At this stage `lspci -v` will show the device with `Mem-`, `BusMaster-`, `IRQ 255` and every BAR `[disabled]`. Nothing is wrong. No driver has claimed it yet.

## 2. Build prerequisites

```bash
sudo apt update
sudo apt install -y build-essential dkms git
sudo apt install -y linux-headers-$(uname -r)
```

The headers package must match `uname -r` exactly. On Raspberry Pi OS the repository tracks the shipped kernel closely, so this generally just works.

Do **not** run `apt upgrade` here. A kernel bump mid-bring-up invalidates the module you're about to build, and on a shared machine it's not yours to do.

**Check:** `dpkg -l | grep linux-headers` shows a version string identical to `uname -r`.

## 3. SDK

```bash
cd ~
git clone https://github.com/DEEPX-AI/dx-all-suite
cd dx-all-suite
git submodule update --init --recursive
```

The second command is not optional. A plain clone leaves `dx-runtime`, `dx-compiler` and `dx-modelzoo` as empty directories — the driver source lives in `dx-runtime/dx_rt_npu_linux_driver` and won't be there.

**Check:**

```bash
ls dx-runtime
```

should list `dx_app  dx_fw  dx_rt  dx_rt_npu_linux_driver  dx_stream` and an `install.sh`.

## 4. Runtime, driver, firmware

```bash
./getting-started/runtime-0_install_dx-runtime.sh 2>&1 | tee ~/dxrt_install.log
```

Keep the log. If anything fails it's the only evidence you'll have.

This wraps `dx-runtime/install.sh --all`, which builds the kernel module, installs firmware and builds the runtime libraries. On a Pi 5 the compile takes a while — the four A76 cores are doing work an x86 box would finish in a fraction of the time. Watch `top` in another terminal if you want to confirm it's alive rather than hung; `cc1plus`/`make` burning CPU means it's working.

Useful flags if you need them: `--exclude-fw`, `--exclude-driver`, `--force`.

Then power cycle again. The SDK documentation states a reboot is required for the driver to load correctly, and on this hardware a full power cycle is the reliable form of that.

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

Three things changed relative to step 1: a driver is bound, `bus master` is set (DMA enabled), and a real IRQ is allocated instead of 255. BAR0 has also been remapped as prefetchable. That's the driver doing its job.

Device node:

```bash
ls /dev/dx*      # /dev/dxrt0
```

Runtime:

```bash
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
NPU 0: voltage 750 mV, clock 1000 MHz, temperature 44'C
NPU 1: voltage 750 mV, clock 1000 MHz, temperature 43'C
NPU 2: voltage 750 mV, clock 1000 MHz, temperature 43'C
```

Three NPU cores, all online. That matches the block diagram in the product brief, which shows three Genesis NPU blocks and two LPDDR5 channels.

Link status:

```bash
sudo lspci -vv -s 0001:01:00.0 | grep LnkSta
# LnkSta: Speed 8GT/s, Width x1 (downgraded)
```

`sudo` is required — without it the capability block reads `<access denied>` and the grep returns nothing.

Note that `/sys/bus/pci/devices/*/current_link_speed` did not exist on this system. Use `lspci -vv` or `dxrt-cli --status`, which reports the link as `Gen3 X1`.

## 6. Run something

`dx-runtime/dx_app` ships prebuilt binaries — `yolov11n_sync`, `yolov7_sync`, `yolo26n_obb_sync`, `yolov8n_seg_sync`, `resnet50_sync` and async variants of each. Each template has a profiler built in and prints a performance summary with per-stage latency when it finishes.

```bash
cd ~/dx-all-suite/dx-runtime/dx_app
./setup_sample_models.sh
./setup_sample_videos.sh
./run_demo.sh
```

Sync runs the pipeline sequentially (pre → inference → post) and is what you want for latency. Async overlaps stages across frames and is what you want for throughput. Measure both; they answer different questions.

`getting-started/runtime-3_run_example_using_dxrt.sh` expects specific `.dxnn` files under `getting-started/dxnn/` and will tell you to compile them if they're absent. That path needs an x86 compile host. The `dx_app` route above doesn't.
