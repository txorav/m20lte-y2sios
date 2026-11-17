# Architecture: Samsung Galaxy M20 (m20lte)

This document describes the architectural design and system components of the HackiOS / XNU port for the **Samsung Galaxy M20** (`SM-M205F`, `SM-M205FN`, `SM-M205G`, codename `m20lte`, SoC `S5E7904` / `universal7904`).

---

## The Four Layers

```
+-----------------------------------------------------------------------+
| iOS 16 User Space                                                     |
| launchd, testing utilities, injected dynamic libraries, APFS rootfs   |
+-----------------------------------------------------------------------+
| XNU Operating System Kernel (8796.121.2)                              |
| ARM GICv2, 26 MHz Generic Timer, PSCI SMP, APFS, MiniFB               |
+-----------------------------------------------------------------------+
| Exynos 7904 Platform & Peripherals                                   |
| DECON display, Mali-G71, eMMC dwmmc0, Synopsys DWC3 USB, GPIO keys    |
+-----------------------------------------------------------------------+
| UEFI & Freestanding Bootloader                                        |
| Mu-Silicium m20ltePkg, BootShim with cache flush, xnuloader EFI app   |
+-----------------------------------------------------------------------+
| Samsung Stock sboot Bootloader                                        |
+-----------------------------------------------------------------------+
```

XNU runs at EL1 on the phone's CPU, owns the MMU, handles interrupts through ARM GIC-400 (GICv2), and interfaces directly with Exynos 7904 hardware blocks.

---

## The Boot Flow in Detail

1. **Samsung sboot**: Reads the `BOOT` partition (`/dev/block/by-name/BOOT`, 32 MiB) on the internal eMMC.
2. **Android Boot Image (`m20lte-boot.img`)**: A header version 0 image containing:
   - `BootShim`: Relocates the UEFI firmware volume to `0x8F000000`, performs full cache line maintenance (`dc civac` and `ic iallu`) for CPU cache coherency, and branches to the SEC entry point.
   - `SILICIUM_UEFI.fd`: 2 MiB Project Mu EDK2 firmware volume built from `Mu-Silicium` (`m20ltePkg`).
   - `XNUP Payload`: Embedded at offset `0x100000` (`0x8F100000`) inside the firmware volume containing `loader.efi` and boot arguments.
3. **Mu-Silicium UEFI**: Initialises the Exynos 7904 core platform, GICv2, memory map, timer, SimpleFB display GOP, and DWC3 USB. In BDS, `PlatformBootManagerPriorityBoot()` branches to `XnuLoaderMain()`.
4. **XnuLoader (`loader.efi`)**: A freestanding AArch64 EFI application providing:
   - Live on-screen color-coded boot debug console (`boot_dbg_*`) displaying step-by-step progress `[1/7]` to `[7/7]`.
   - Graphical interactive menu with USB Fastboot staging and diagnostic log access.
   - Staging of the XNU kernel (`mach.m20lte`) and root ramdisk (`root.apfs`) from the eMMC `SYSTEM` partition.
   - Building of the flattened device tree (FDT) and `boot_args` structure.
   - Transition from UEFI boot services, disabling MMU, and jumping to XNU at EL1.
5. **Apple XNU Kernel**: Bootstraps the CPU architecture, discovers secondary cores via PSCI, initialises GICv2 interrupts, mounts the APFS root volume, and executes the iOS userland.

---

## Memory Map

Physical memory allocations for the Samsung Galaxy M20 (Exynos 7904 with 3 GB or 4 GB LPDDR4x RAM):

| Region | Physical Range | Size | Description |
|---|---|---|---|
| **DRAM Base** | `0x80000000` | 3 GB / 4 GB | Physical system RAM |
| **S-Boot Reserved** | `0x80000000 - 0x88000000` | 128 MiB | Reserved by Samsung secure bootloader |
| **UEFI Firmware Volume** | `0x8F000000 - 0x8F200000` | 2 MiB | Mu-Silicium `SILICIUM_UEFI.fd` |
| **XNUP Payload Slot** | `0x8F100000 - 0x8F180000` | 512 KiB | Embedded `loader.efi` payload |
| **Kernel Staging Window** | `0x90000000 - 0x92000000` | 32 MiB | Mach-O execution space (`mach.m20lte`) |
| **Ramdisk Window** | `0x92000000+` | 16-32 MiB | APFS root filesystem (`root.apfs`) |
| **Display Framebuffer** | `0xEC000000 - 0xED000000` | ~10 MiB | SimpleFB / GOP framebuffer (1080x2340) |

---

## Peripheral Register Map (Exynos 7904)

| Peripheral | Base Address | Details |
|---|---|---|
| **GICv2 Distributor (GICD)** | `0x12301000` | GIC-400 distributor registers |
| **GICv2 CPU Interface (GICC)** | `0x12302000` | GIC-400 CPU interface registers |
| **eMMC Controller (MSHC0)** | `0x13500000` | DesignWare MMC internal storage |
| **SD Card Controller (MSHC2)** | `0x13520000` | External MicroSD slot |
| **Synopsys DWC3 USB** | `0x13600000` | USB 3.0 / 2.0 dual-role controller |
| **Exynos USB PHY** | `0x13610000` | Analog PHY tuning & clock controls |
| **UART Serial (UART2)** | `0x13820000` | Debug console serial interface |
| **GPIO Alive / Top** | `0x139B0000` | Power and Volume key interrupts |
| **DECON Display** | `0x14830000` | Display Enhancement Controller |

---

## Management and Diagnostics

All operations on the port are managed through `kernel/m20lte.sh`:
- `./m20lte.sh status`: Display current status of build artifacts.
- `./m20lte.sh loader`: Compile `xnuloader/loader.efi` with on-screen graphical debug console.
- `./m20lte.sh payload`: Generate the XNUP container with embedded `loader.efi`.
- `./m20lte.sh pack`: Create `m20lte-boot.img` and Odin-compatible `.tar.md5`.
- `./m20lte.sh flash BOOT`: Flash the boot image using Heimdall.
- `./m20lte.sh ulog`: Stream diagnostic logs over USB.
