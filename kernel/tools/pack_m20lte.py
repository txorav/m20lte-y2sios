#!/usr/bin/env python3
"""
Package Samsung Galaxy M20 (m20lte) boot/recovery image.

Samsung Exynos 7904 / 7885 sboot bootloader requirements:
  - Header version 0 (NOT version 1/2)
  - Uncompressed ARM64 kernel (starting with BootShim Linux ARM64 header)
  - dt_size at header offset 40 (0x28) matching dt.img
  - dt.img placed in the DT slot after the ramdisk
  - SEANDROIDENFORCE trailer appended to the end of the image
"""
import argparse
import hashlib
import os
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
KERNEL_DIR = os.path.dirname(HERE)

PAGE_SIZE = 2048
FD_BASE = 0x8F000000
FD_SIZE = 0x200000
PAYLOAD_BASE = 0x8F100000
PAYLOAD_MAX = 0x80000

def pad(data, page_size=PAGE_SIZE):
    rem = len(data) % page_size
    return data + (b'\0' * (page_size - rem) if rem else b'')

def build_boot_image(shim_path, fd_path, payload_path, dt_path, out_path, cmdline=b'buildvariant=userdebug'):
    shim = open(shim_path, 'rb').read()
    fd = bytearray(open(fd_path, 'rb').read())
    assert len(fd) == FD_SIZE, f"FD size must be {FD_SIZE:#x}, got {len(fd):#x}"

    if payload_path and os.path.exists(payload_path) and os.path.getsize(payload_path) > 0:
        payload = open(payload_path, 'rb').read()
        assert payload[:4] == b'XNUP', "Invalid XNUP payload magic"
        assert len(payload) <= PAYLOAD_MAX, f"Payload too large ({len(payload)} > {PAYLOAD_MAX})"
        fd[0x100000:0x100000 + len(payload)] = payload
        print(f"Spliced XNUP payload ({len(payload)} bytes) at offset 0x100000 inside FD")

    dt = open(dt_path, 'rb').read()
    assert dt[:4] == b'DTBH', f"Invalid DT magic (expected DTBH, got {dt[:4]})"

    # Kernel is uncompressed: BootShim + FD (with embedded payload)
    kernel = shim + bytes(fd)
    ksize = len(kernel)

    # Dummy ramdisk for sboot ATAG setup
    ramdisk = b'dummy\n'
    rsize = len(ramdisk)
    dtsize = len(dt)

    # Android Boot Header Version 0 with Samsung DT
    # struct boot_img_hdr_v0 {
    #     uint8_t magic[8];           // 'ANDROID!'
    #     uint32_t kernel_size;       // bytes
    #     uint32_t kernel_addr;       // 0x10008000
    #     uint32_t ramdisk_size;      // bytes
    #     uint32_t ramdisk_addr;      // 0x11000000
    #     uint32_t second_size;       // 0
    #     uint32_t second_addr;       // 0
    #     uint32_t tags_addr;         // 0x10000100
    #     uint32_t page_size;         // 2048
    #     uint32_t dt_size;           // bytes of dtb.img
    #     uint32_t os_version;        // 0x16000159
    #     uint8_t name[16];
    #     uint8_t cmdline[512];
    #     uint8_t id[32];
    #     uint8_t extra_cmdline[1024];
    # };
    hdr = struct.pack(
        '<8s10I16s512s32s1024s',
        b'ANDROID!',
        ksize, 0x10008000,
        rsize, 0x11000000,
        0, 0,
        0x10000100,
        PAGE_SIZE,
        dtsize,
        0x16000159,
        b'\0' * 16,
        cmdline.ljust(512, b'\0'),
        b'\0' * 32,
        b'\0' * 1024
    )

    image_bytes = pad(hdr) + pad(kernel) + pad(ramdisk) + pad(dt) + b'SEANDROIDENFORCE'
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, 'wb') as f:
        f.write(image_bytes)

    print(f"Created boot image: {out_path} ({len(image_bytes)} bytes)")
    print(f"  Kernel: {ksize} bytes (uncompressed)")
    print(f"  Ramdisk: {rsize} bytes")
    print(f"  DT: {dtsize} bytes")
    print(f"  Trailer: SEANDROIDENFORCE")

    # Generate Odin-flashable .tar.md5
    out_dir = os.path.dirname(os.path.abspath(out_path))
    out_base = os.path.basename(out_path)
    tar_path = os.path.join(out_dir, out_base.replace('.img', '-recovery.tar.md5'))
    temp_tar = os.path.join(out_dir, out_base + '.tar')
    temp_recovery = os.path.join(out_dir, 'recovery.img')
    with open(temp_recovery, 'wb') as f:
        f.write(image_bytes)
    
    subprocess.check_call(['tar', '-H', 'ustar', '-cf', os.path.basename(temp_tar), 'recovery.img'],
                          cwd=out_dir)
    md5 = subprocess.check_output(['md5sum', '-t', os.path.basename(temp_tar)],
                                  cwd=out_dir)
    with open(temp_tar, 'ab') as f:
        f.write(md5)
    os.rename(temp_tar, tar_path)
    print(f"Created Odin tar package: {tar_path}")

def main():
    repo_root = os.path.dirname(KERNEL_DIR)
    default_shim = os.path.join(repo_root, 'uefi', 'BootShim.bin')
    default_fd = os.path.join(repo_root, 'uefi', 'SILICIUM_UEFI.fd')
    default_dt = os.path.join(repo_root, 'device', 'samsung', 'm20lte', 'prebuilt', 'dt.img')
    default_payload = os.path.join(KERNEL_DIR, 'out', 'usb-payload.bin')
    default_output = os.path.join(KERNEL_DIR, 'out', 'm20lte-boot.img')

    ap = argparse.ArgumentParser()
    ap.add_argument('--shim', default=default_shim)
    ap.add_argument('--fd', default=default_fd)
    ap.add_argument('--payload', default=default_payload)
    ap.add_argument('--dt', default=default_dt)
    ap.add_argument('-o', '--output', default=default_output)
    args = ap.parse_args()

    build_boot_image(args.shim, args.fd, args.payload, args.dt, args.output)

if __name__ == '__main__':
    main()
