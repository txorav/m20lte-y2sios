# m20lte-hackios

XNU 8796.121.2 and the iOS 16 user space on the **Samsung Galaxy M20** (Exynos 7904, SM-M205F/FN/G, codename `m20lte`).

---

## Overview

This repository is the dedicated research port bringing Apple's XNU operating system kernel and iOS 16 userland to the Samsung Galaxy M20 (`m20lte`). 

The current boot flow starts from Samsung's stock `sboot` bootloader on the `BOOT` partition, executes `BootShim`, brings up **Project Mu Silicium UEFI**, executes the `xnuloader` freestanding EFI application, configures the ARM GICv2 interrupt controller and device tree, and jumps to Apple's 64-bit XNU kernel (`mach.m20lte`).

---

## Status

| Subsystem | State | Details |
|---|---|---|
| **UEFI Firmware** | ✅ Working | Mu-Silicium Project Mu EDK2 (`0x8F000000`), standalone development |
| **Boot Shim** | ✅ Working | Relocates UEFI FD and hands control to SEC core |
| **Display / Framebuffer** | ✅ Working | 1080x2340 @ 60 Hz FHD+ PLS TFT LCD, Framebuffer base `0xEC000000` |
| **USB Device Mode** | ✅ Working | Synopsys DWC3 (`0x13600000`) device gadget, Fastboot staging & log access protocol |
| **Loader Menu** | ✅ Working | `xnuloader` GUI menu with interactive buttons, live diagnostic counter, and USB Log access |
| **Interrupt Controller** | ✅ Working | ARM GIC-400 (GICv2) with Distributor at `0x12301000`, CPU Interface at `0x12302000` |
| **CPU Architecture** | ✅ Working | ARMv8-A 8 cores (2x Cortex-A73 + 6x Cortex-A53) via PSCI CPU_ON |
| **Packaging & Flashing** | ✅ Working | Automated via `m20lte.sh` and `tools/pack_m20lte.py` for Heimdall and Odin |
| **Kernel Build** | 🔨 In Bringup | XNU 8796.121.2 with `GIC_V2=1` patchset targeting Exynos 7904 |
| **Userland (APFS)** | 🔨 In Bringup | `M20_BRINGUP=1` monolithic APFS root and iOS 16.5 extracted userland |

---

## Target Hardware Specifications

| Component | Specification |
|---|---|
| **Device Model** | Samsung Galaxy M20 (`SM-M205F`, `SM-M205FN`, `SM-M205G`) |
| **Codename** | `m20lte` |
| **SoC** | Samsung Exynos 7904 (`S5E7904` / `universal7904`) |
| **CPU Clusters** | 2x Cortex-A73 @ 1.8 GHz (`big`) + 6x Cortex-A53 @ 1.6 GHz (`LITTLE`) |
| **Core MPIDRs** | `0x100`, `0x101`, `0x102`, `0x103`, `0x200`, `0x201`, `0x0`, `0x1` |
| **GPU** | ARM Mali-G71 MP2 (Bifrost) |
| **RAM** | 3 GB / 4 GB LPDDR4x SDRAM |
| **Internal Storage** | eMMC 5.1 (`13500000.dwmmc0`) |
| **Display Panel** | 6.3-inch Infinity-V PLS TFT LCD, 1080 x 2340 pixels |
| **Framebuffer Base** | `0xEC000000` |
| **Interrupt Controller** | ARM GIC-400 (GICv2), GICD `0x12301000`, GICC `0x12302000` |
| **USB Controller** | Synopsys DesignWare Core 3 (DWC3) at `0x13600000` |
| **Bootloader** | Samsung `sboot`, unlocked |

Detailed register mappings and pin configurations are documented in [docs/hardware.md](docs/hardware.md).

---

## System Architecture

```
sboot (Samsung stock bootloader)
  └── BOOT partition (/dev/block/by-name/BOOT, 32 MiB)
        └── Android boot image (m20lte-boot.img)
              ├── BootShim (relocates UEFI FD to 0x8F000000)
              ├── Mu-Silicium UEFI (Project Mu EDK2)
              └── XnuLoader (loader.efi embedded at 0x8F100000)
                    ├── Graphical Boot Menu & Diagnostics
                    ├── USB Log Access & Staging (Fastboot protocol)
                    ├── GICv2 / Timer / PSCI SMP initialization
                    └── Jumps to Apple XNU Kernel at EL1
                          ├── Apple XNU 8796.121.2 (mach.m20lte)
                          └── APFS Root (root.apfs / system.apfs)
```

### Partition Layout for Galaxy M20

| Partition | Size | Role in HackiOS Port |
|---|---|---|
| `BOOT` | 32 MiB | Contains `m20lte-boot.img` (BootShim + UEFI FD + XnuLoader payload) |
| `RECOVERY` | 38 MiB | Preserved for OrangeFox Recovery (used for ADB rescue and log inspection) |
| `SYSTEM` | 3.4 GiB | APFS system image (`system.apfs`, iOS 16 extracted from IPSW) |
| `USERDATA` | ~25 GiB | iOS writable user storage (`/private/var`) |

---

## Standalone Mu-Silicium UEFI

The UEFI firmware layer is maintained as an independent repository at [txorav/mu-silicium-m20lte](https://github.com/txorav/mu-silicium-m20lte) (`Platforms/Samsung/m20ltePkg`).

Mu-Silicium can be developed, built, and tested independently:
```bash
git clone https://github.com/txorav/mu-silicium-m20lte.git Mu-Silicium
cd Mu-Silicium
./setup_env.sh
python3 build_uefi.py -d m20lte
```
The resulting `SILICIUM_UEFI.fd` is copied into `uefi/SILICIUM_UEFI.fd` in this repository for packaging.

---

## Quick Start & CLI: `m20lte.sh`

The repository includes a dedicated management tool: `kernel/m20lte.sh`.

```bash
cd kernel

# Check status of built artifacts
./m20lte.sh status

# Build the loader (freestanding EFI application with GICv2)
./m20lte.sh loader

# Build the payload with custom or default cmdline
./m20lte.sh payload "cpus=8 bootcpu=auto soc=2 fb_soc=2 keys=1"

# Package the boot image and Odin tar.md5
./m20lte.sh pack

# Flash m20lte-boot.img to BOOT partition via Heimdall and reboot
./m20lte.sh flash BOOT

# Pull debug logs over USB while in "Log access (USB)" menu
./m20lte.sh ulog
```

---

## Building the Components

### 1. Requirements & Toolchain

The build uses LLVM/Clang and cross-compilation tools located in `/media/dev/3A3E549FFDB4573D/pox-begoker/kerdevdep/clang/bin` (or system `clang`, `lld-link`, `llvm-objcopy`).

### 2. Packaging the Boot Image

To pack BootShim, the newly built UEFI firmware, the XnuLoader payload, and the Samsung device tree into `out/m20lte-boot.img`:

```bash
cd kernel
./m20lte.sh pack
```
This produces:
- `out/m20lte-boot.img`: Heimdall-flashable raw boot image.
- `out/m20lte-boot-recovery.tar.md5`: Odin-flashable tar archive.

### 3. Flashing to Samsung Galaxy M20

Connect the phone in Samsung Download Mode (Hold `Vol Up` + `Vol Down` while plugging in USB):

```bash
heimdall flash --BOOT out/m20lte-boot.img
```
Once flashed, the phone reboots directly into the HackiOS Boot Menu.

---

## Userland & IPSW Extraction

1. Download Apple's iOS 16.5 or iOS 16.7.16 restore IPSW (e.g. `iPhone10,3,iPhone10,6_16.7.16_20H392_Restore.ipsw`).
2. Run userland build with bringup mode:
   ```bash
   cd userland
   M20_BRINGUP=1 ./build.sh
   ```
3. This creates `root.apfs` containing the minimal rootfs, `/bin/hello`, and `/etc/rc`.

---

## Credits & Upstream

- **Port Author:** txorav
- **HackiOS Upstream:** OOSEX GANG ([hackios-xnu-kernel](https://github.com/oosexgang/hackios-xnu-kernel), [hackios-web](https://hackios-web.vercel.app/en))
- **UEFI Base:** [Project Mu](https://microsoft.github.io/mu/) & [Project-Silicium](https://github.com/Project-Silicium/Mu-Silicium)
- **Apple Open Source:** XNU (`xnu-8796.121.2`), APSL 2.0
