# Hardware Reference: Samsung Galaxy M20 (m20lte)

Hardware addresses, peripheral mappings, and pin assignments for the **Samsung Galaxy M20** (`SM-M205F`, `SM-M205FN`, `SM-M205G`, codename `m20lte`, SoC `S5E7904` / `universal7904`).

---

## SoC and CPU

| Parameter | Specification |
|---|---|
| **SoC** | Samsung Exynos 7904 (`S5E7904` / `universal7904`) |
| **CPU Architecture** | ARMv8-A (AArch64) |
| **CPU Clusters** | 2x Cortex-A73 (`big`) + 6x Cortex-A53 (`LITTLE`) |
| **MPIDRs** | `0x100`, `0x101`, `0x102`, `0x103`, `0x200`, `0x201`, `0x0`, `0x1` |
| **Boot Core** | `0x100` (Cortex-A53) |
| **Architecture Timer** | 26 MHz ARM Generic Timer |
| **PSCI** | `arm,psci-0.2` / `arm,psci-1.0` via SMC (`method = "smc"`) |

---

## Interrupt Controller (GIC)

The Exynos 7904 uses an ARM GIC-400 (GICv2 architecture).

| Block | Base Address | Size | Description |
|---|---|---|---|
| **GICD** | `0x12301000` | `0x1000` | GICv2 Distributor registers |
| **GICC** | `0x12302000` | `0x1000` | GICv2 CPU Interface registers |
| **GICH** | `0x12304000` | `0x2000` | Hypervisor control interface |
| **GICV** | `0x12306000` | `0x2000` | Virtual CPU interface |

The XNU kernel driver is `osfmk/arm64/gic_v2_irq.c` compiled with `GENERIC_GIC_V2_IRQ=1`.

---

## Display and Framebuffer

| Parameter | Specification |
|---|---|
| **Panel** | 6.3-inch Infinity-V PLS TFT LCD |
| **Resolution** | 1080 x 2340 @ 60 Hz |
| **Color Format** | 32-bit ARGB/XRGB (4 bytes per pixel) |
| **Framebuffer Base** | `0xEC000000` |
| **Display Controller** | Exynos DECON (Display Enhancement Controller) |
| **DECON Base** | `0x14830000` |
| **MIPI DSI Base** | `0x14840000` |

---

## USB Subsystem

| Parameter | Specification |
|---|---|
| **Controller** | Synopsys DesignWare USB 3.0 (DWC3) |
| **DWC3 Base** | `0x13600000` |
| **USB PHY** | Samsung Exynos USB 2.0 / USB 3.0 combo PHY at `0x13610000` |
| **Operating Mode** | High-Speed / Super-Speed Peripheral (Device) Mode |
| **Fastboot Gadget** | Implemented in `xnuloader/loader.c` for USB Log access & staging |

---

## Storage and I/O

| Controller | Base Address | Description |
|---|---|---|
| **eMMC (dwmmc0)** | `0x13500000` | Main internal storage (`13500000.dwmmc0`) |
| **SD Card (dwmmc2)** | `0x13520000` | External MicroSD slot |
| **UART Console** | `0x13820000` | Exynos UART2 (debug serial) |
| **GPIO / Pinmux** | `0x139B0000` | Exynos Alive/Top GPIO controllers |

---

## Memory Map

| Region | Physical Range | Size | Usage |
|---|---|---|---|
| **DRAM Base** | `0x80000000` | 3 GB / 4 GB | System RAM |
| **S-Boot Base** | `0x80000000 - 0x88000000` | 128 MiB | Reserved by S-Boot firmware |
| **UEFI FD Window** | `0x8F000000 - 0x8F200000` | 2 MiB | Mu-Silicium firmware volume |
| **XNUP Payload** | `0x8F100000 - 0x8F180000` | 512 KiB | Embedded `loader.efi` payload |
| **Kernel Entry** | `0x90000000+` | Up to 16 MiB | XNU Mach-O kernel execution window |
| **Framebuffer** | `0xEC000000 - 0xED000000` | ~10 MiB | S-Boot initialized display memory |
