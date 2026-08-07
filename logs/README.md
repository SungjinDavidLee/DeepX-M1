# logs

Raw terminal output, unedited. Reformatted output is easy to get wrong and
impossible to audit, so nothing here is cleaned up beyond removing hostnames,
IP addresses and MAC addresses.

What belongs here:

- `lspci-before-driver.txt` - device present, `Mem-`, `BusMaster-`, IRQ 255
- `lspci-after-driver.txt` - `dx_dma_pcie` bound, bus master set, IRQ 183
- `dxrt-cli-status.txt`
- `dxrt-install.log` - full output of runtime-0_install_dx-runtime.sh
- `env_*.txt` from scripts/collect-env.sh (gitignored by default - sanitise first)
