# Hardware

## The constraint that decides everything

The DX-M1 M.2 module is **2280, M-key** — 22 x 80 mm, 4.1 mm thick. Host interface is PCIe Gen3 x4, and the datasheet states it negotiates Gen1/2/3 and x1/x2/x4, so a single Pi 5 lane is within spec.

The Raspberry Pi 5 exposes exactly one PCIe lane on its FFC connector. That's a hard limit; no adapter creates lanes that don't exist.

## Carrier boards

| Board | 2280 | Link | Note |
|---|---|---|---|
| Raspberry Pi M.2 HAT+ (official) | No | — | 2230/2242 only. Does not fit. |
| MAKEROBO S457 (Type B) | Yes | Gen3 x1, measured | Used here. |
| Pimoroni NVMe Base (PIM699) | Yes | Gen3 | Alternative, easy to get outside CN. |
| 52Pi N07 (EP-0211) | Yes | Gen3 | Alternative. 3 A on the 3.3 V rail. |
| Seeed Dual M.2 HAT | Yes | Gen2 only | Two slots, but an ASM1182E switch caps it and adds a hop. |

Some retailer listings claim the official HAT+ takes 2260/2280. It doesn't — the board silkscreen is printed with the sizes it actually supports, and that's the thing to check.

I picked a plain passive adapter over the dual-slot board for two reasons: Gen3 rather than Gen2, and no PCIe switch in the path. If you're going to measure latency, an extra hop is something you then have to caveat in every result. The dual-slot board's second M.2 for an SSD is a real advantage if storage matters more to you than that.

Note that "Gen3 x1, measured" above means exactly that — `dxrt-cli --status` reported `Gen3 X1` and `lspci -vv` showed `LnkSta: Speed 8GT/s`. There's no vendor spec sheet for the S457 claiming Gen3; the link just came up that way.

## Power

Official 27 W USB-C. The DX-M1 is 5 W typical, and the product brief also gives a 1-5 W range. A 15 W supply is not enough once the accelerator draws.

## Thermal

The module ships without a heatsink — the datasheet lists "Heatsink (Option)". Operating temperature is 0-70 C for the commercial grade part; distributor listings give a non-throttling ceiling of 65 C.

Measured here: 39 C idle, 46 C after a sustained async run, `throttled=0x0` throughout. No heatsink fitted, none needed at this workload. A much longer run would be needed to find the steady state.

The module is 4.1 mm thick, so clearance depends on the standoffs your adapter ships with. Measure the actual gap before ordering a heatsink rather than guessing from the board spec.

## Compile host

DX-COM runs on x86_64 only. The runtime supports x86_64 and aarch64. A second machine is required if you want to compile your own models:

```
x86_64 host      ONNX --DX-COM--> .dxnn
                          |
                         scp
                          v
Raspberry Pi 5      DX-RT executes .dxnn
```

For YOLO this can be skipped entirely — `dx_app/setup_sample_models.sh` downloads around 170 already-compiled models.
