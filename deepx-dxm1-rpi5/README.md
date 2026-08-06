# DEEPX DX-M1 on Raspberry Pi 5

Notes from bringing up a DEEPX DX-M1 M.2 AI accelerator on a Raspberry Pi 5, plus YOLO inference benchmarks.

I couldn't find an existing write-up for this exact combination — the official Raspberry Pi M.2 HAT+ doesn't even fit the module — so this repo records what actually worked, what broke, and how to get from an empty board to running inference.

[한국어 문서](README.ko.md)

## Status

- [x] PCIe enumeration
- [x] Kernel driver loaded
- [x] Runtime (`dxrt-cli`) talking to the device
- [ ] YOLO benchmark — in progress
- [ ] Thermal behaviour under sustained load
- [ ] CPU (ONNX Runtime) vs NPU comparison

Numbers in `results/` are from a single unit. Treat them as a starting point, not a spec sheet.

## Hardware

<img width="4000" height="3000" alt="image" src="https://github.com/user-attachments/assets/71043e02-c59d-4198-8c6b-79353a8c2e46" />


| Part | What I used | Note |
|---|---|---|
| Host | Raspberry Pi 5 | Active Cooler attached |
| Accelerator | DEEPX DX-M1 M.2 Module, 2280 M-key | 25 TOPS INT8, 4 GB LPDDR5 |
| Carrier | MAKEROBO S457, PCIe to M.2 adapter (Type B) | Any M-key adapter that physically takes **2280** |
| PSU | Official 27 W USB-C | 15 W is not enough |

The official Raspberry Pi M.2 HAT+ only supports 2230/2242. The DX-M1 is 2280, so it does not fit. See [docs/01-hardware.md](docs/01-hardware.md) for the boards I looked at and why I picked this one.

## Three things that will cost you time

1. **`dtparam=pciex1_gen=3` is not just a speed setting.** On this setup it was the only PCIe line in `config.txt`, and commenting it out took the entire PCIe bus down — the bridge disappeared from `lspci`, not just the device.
2. **`sudo reboot` is not enough after changing PCIe settings.** You need a real power cycle: shut down, unplug, wait, plug back in. I lost time on a device that "wouldn't come back" and was fine after pulling the cord.
3. **Compilation is x86_64 only.** DX-COM (ONNX → `.dxnn`) does not run on aarch64. The Pi can only run the runtime. Build your models on an x86 machine and copy the `.dxnn` over.

## Environment this was tested on

```
Raspberry Pi 5
Debian GNU/Linux 13 (trixie), aarch64
kernel 6.18.34+rpt-rpi-2712
DXRT v3.4.0 / RT driver v2.6.0 / PCIe driver v2.5.0 / FW v2.7.4
PCIe Gen3 x1
```

Note that the DX-AllSuite README lists Debian 13 and aarch64 as supported for the runtime, even though the DX-M1 product brief only mentions Ubuntu. The brief is out of date on this point.

## Setup

Full walkthrough in [docs/02-bringup.md](docs/02-bringup.md). Short version:

```bash
# 1. enable PCIe (Gen3)
echo "dtparam=pciex1_gen=3" | sudo tee -a /boot/firmware/config.txt
sudo shutdown -h now        # then unplug, wait, plug back in

# 2. confirm the device is on the bus
lspci | grep -i deepx

# 3. build prerequisites
sudo apt install -y build-essential dkms git
sudo apt install -y linux-headers-$(uname -r)

# 4. SDK (submodules matter — plain clone leaves dx-runtime empty)
git clone https://github.com/DEEPX-AI/dx-all-suite
cd dx-all-suite
git submodule update --init --recursive

# 5. runtime + driver + firmware
./getting-started/runtime-0_install_dx-runtime.sh 2>&1 | tee ~/dxrt_install.log
sudo shutdown -h now        # power cycle again

# 6. verify
lspci -k -s <device-address>
dxrt-cli --status
```

Success looks like this:

```
0001:01:00.0 Processing accelerators: DEEPX Co., Ltd. DX_M1 (rev 01)
	Subsystem: DEEPX Co., Ltd. DX_M1
	Kernel driver in use: dx_dma_pcie
	Kernel modules: dx_dma
```

Before the driver is installed the same device shows `Mem-`, `BusMaster-` and `IRQ 255` with all BARs `[disabled]`. That is normal, not a fault.

## Link width

```
LnkSta: Speed 8GT/s, Width x1 (downgraded)
```

Gen3 negotiated, but only one lane. The DX-M1 is specified as Gen3 x4; the Pi 5 exposes a single lane, so roughly a quarter of the module's designed bandwidth. `downgraded` refers to the width, not a fault.

Whether that matters depends entirely on how much data you push per inference. For a 640×640×3 frame it's on the order of a millisecond of transfer — measurable inside a 20 ms budget, but not dominant. Small models don't notice at all. This is worth measuring rather than assuming, and it belongs in the conditions line of any number you publish.

## Repo layout

```
docs/       setup, troubleshooting, benchmark method
logs/       raw terminal output, unedited
results/    benchmark output and thermal logs
scripts/    environment capture and monitoring helpers
```

`logs/` is deliberately raw. Cleaned-up output is easy to get wrong and impossible to audit.

## Reproducing the measurements

Every number should carry its conditions. `scripts/collect-env.sh` dumps kernel, OS, `config.txt` PCIe lines, `lspci`, link status, `dxrt-cli` output and temperature into a timestamped file. Run it before each measurement session so the conditions are recorded automatically rather than from memory.

## License

Not decided yet. Terminal output and configuration snippets here are mine; DEEPX SDK contents are under their own license.
