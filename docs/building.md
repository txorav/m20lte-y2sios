# Building: Samsung Galaxy M20 (m20lte)

Instructions for building each component of the HackiOS port for the **Samsung Galaxy M20** (`SM-M205F`, `SM-M205FN`, `SM-M205G`, codename `m20lte`, SoC `S5E7904` / `universal7904`).

---

## Toolchain & Host Requirements

The build environment requires:
- **LLVM / Clang Toolchain**: Clang, `llvm-objcopy`, `ld.lld`, and `aarch64-linux-gnu-*` binutils.
- **Python 3**: With standard packages (`struct`, `argparse`, `hashlib`).
- **Heimdall / Odin**: For flashing the resulting boot images to the device.
- **Git**: For source management.

---

## 1. Building the UEFI Firmware (Mu-Silicium)

The UEFI firmware is built independently from the **[Mu-Silicium](https://github.com/txorav/mu-silicium-m20lte)** repository (`Platforms/Samsung/m20ltePkg`):

```bash
git clone https://github.com/txorav/mu-silicium-m20lte.git Mu-Silicium
cd Mu-Silicium

# Configure environment if not already set up
./setup_env.sh

# Compile UEFI firmware for Samsung Galaxy M20
python3 build_uefi.py -d m20lte
```

Output:
```
Build/m20ltePkg/RELEASE_CLANGPDB/FV/SILICIUM_UEFI.fd
```
This firmware volume is exactly 2 MiB (2,097,152 bytes) and is synced to `uefi/SILICIUM_UEFI.fd` in this repository.

### BootShim Rebuild

If modifying the initial assembly trampoline (`BootShim.S`), compile it with:
```bash
make -C BootShim \
  CC=clang \
  OBJCOPY=llvm-objcopy \
  REQUIRES_KERNEL_HEADER=1 \
  FD_BASE=0x8F000000 \
  FD_SIZE=0x200000
```
This creates `BootShim.bin` with the required CPU cache maintenance sequence (`dc civac` and `ic iallu`) for AArch64 cache coherency.

---

## 2. Building the Freestanding Loader (xnuloader)

The EFI loader application (`loader.efi`) runs under UEFI, providing the on-screen graphical debug console, partition discovery, Fastboot USB staging, and transition to XNU:

```bash
cd kernel
./m20lte.sh loader
```

Output:
```
kernel/xnuloader/loader.efi
```

---

## 3. Creating the XNUP Container Payload

Package `loader.efi` and boot arguments into an XNUP container:

```bash
cd kernel
./m20lte.sh payload "cpus=8 bootcpu=auto soc=2 fb_soc=2 keys=1"
```

Output:
```
kernel/out/usb-payload.bin
```

---

## 4. Packaging the Boot Image (m20lte-boot.img)

Generate the Samsung Android header version 0 boot image and Odin tarball:

```bash
cd kernel
./m20lte.sh pack
```

This combines:
1. `BootShim.bin` (ARM64 header + cache-coherent copy routine)
2. `SILICIUM_UEFI.fd` (with `usb-payload.bin` spliced at offset `0x100000`)
3. Dummy ATAG ramdisk
4. Samsung device tree (`device/samsung/m20lte/prebuilt/dt.img`)
5. Samsung `SEANDROIDENFORCE` trailer

Output:
- `kernel/out/m20lte-boot.img` (Heimdall raw flash image)
- `kernel/out/m20lte-boot-recovery.tar.md5` (Odin tarball)

---

## 5. Kernel & APFS Ramdisk Staging

On the Samsung Galaxy M20, the Mach-O kernel (`mach.m20lte`) and minimal APFS root filesystem (`root.apfs`) are read from the internal eMMC `SYSTEM` partition:

```bash
# Staging to the phone (e.g. from OrangeFox Recovery via ADB):
adb push out/mach.m20lte /dev/block/by-name/SYSTEM
adb shell "dd if=/sdcard/root.apfs of=/dev/block/by-name/SYSTEM bs=1M seek=32"
```

- Kernel entry header: offset `0` of `SYSTEM`
- Root APFS image: offset `32 MiB` (`0x02000000`) of `SYSTEM`

---

## 6. Flashing via Heimdall or Odin

Place device in Samsung Download Mode (`Vol Up` + `Vol Down` while connecting USB cable):

### Heimdall
```bash
heimdall flash --BOOT kernel/out/m20lte-boot.img
```

### Odin (Windows)
Load `m20lte-boot-recovery.tar.md5` into the **AP** or **BL** slot and start flashing.
