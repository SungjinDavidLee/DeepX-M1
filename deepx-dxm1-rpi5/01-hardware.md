# Hardware

## The constraint that decides everything

The DX-M1 M.2 module is **2280, M-key** (22 × 80 mm, 4.1 mm thick). Host interface is PCIe Gen3 x4, and the datasheet states it also negotiates Gen1/2/3 and x1/x2/x4, so a single Pi 5 lane is within spec.

The Raspberry Pi 5 exposes exactly one PCIe lane on the FFC connector. That is a hard limit — no adapter creates lanes that don't exist.

## Carrier boards considered

| Board | 2280 | Link achieved | Verdict |
|---|---|---|---|
| Raspberry Pi M.2 HAT+ (official) | No | — | Rejected. Supports 2230/2242 only. |
| MAKEROBO S457 (Type B) | Yes | Gen3 x1 (measured) | Used this. |
| Pimoroni NVMe Base (PIM699) | Yes | Gen3 | Alternative, widely available outside CN. |
| 52Pi N07 (EP-0211) | Yes | Gen3 | Alternative. |
| Seeed Dual M.2 HAT | Yes | Gen2 only | Two slots, but an ASM1182E switch caps it at Gen2. |

Some retailer listings claim the official HAT+ supports 2260/2280. It does not — check the silkscreen on the board itself, which is printed with the sizes it actually takes.

### Why not the dual-slot board

It's a reasonable board and the second slot is genuinely useful (NVMe SSD alongside the accelerator). Two reasons I went the other way:

- Gen2 fixed. Half the bandwidth of a Gen3 x1 link.
- A PCIe switch sits between the host and the device. If you're measuring latency, an extra hop in the path is something you then have to caveat forever.

If storage matters more to you than a clean measurement path, the trade goes the other way.

## Power

Official 27 W USB-C supply. The DX-M1 is 5 W typical (the product brief also states a 1–5 W range). A 15 W supply is not enough once the accelerator is drawing.

## Thermal

The module ships without a heatsink — the datasheet lists "Heatsink (Option)". Operating temperature is 0–70 °C for the commercial grade part; some distributor listings give a non-throttling ceiling of 65 °C.

Bottom-mounting puts the module in a closed gap under the Pi with The module ships without a heatsink — the datasheet lists "Heatsink (Option)".
Operating temperature is 0-70 °C for the commercial grade part.

Clearance between the adapter and the Pi depends on the standoffs your board
ships with. The module itself is 4.1 mm thick, so measure the actual gap
before ordering a heatsink.

Idle readings from `dxrt-cli --status` with no heatsink were 43-44 °C on all
three NPU cores. Sustained load is the number that matters and is not
measured yet. if you need to open the gap up.

Idle readings from `dxrt-cli --status` with no heatsink were 43–44 °C on all three NPU cores. Sustained load is the number that matters and is not measured yet.

## Compile host

DX-COM runs on x86_64 only. Runtime supports x86_64 and aarch64. So a second machine is required if you want to compile your own models:

```
x86_64 host    ONNX --DX-COM--> .dxnn
                        |
                       scp
                        v
Raspberry Pi 5     DX-RT executes .dxnn
```

