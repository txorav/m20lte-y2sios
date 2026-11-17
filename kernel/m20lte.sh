#!/bin/bash
# m20lte.sh: build, pack, flash, and manage HackiOS on Samsung Galaxy M20 (m20lte / Exynos 7904).
#
# Usage:
#   ./m20lte.sh loader              build xnuloader/loader.efi (GICv2)
#   ./m20lte.sh payload [cmdline]   build usb-payload.bin and embed it
#   ./m20lte.sh pack                package out/m20lte-boot.img and Odin tar.md5
#   ./m20lte.sh flash [slot]        flash out/m20lte-boot.img via heimdall (--BOOT or --RECOVERY)
#   ./m20lte.sh ulog                pull boot/kernel log over USB from loader menu
#   ./m20lte.sh kernel              build XNU Mach-O kernel (mach.m20lte)
#   ./m20lte.sh userland            build root.apfs and system.apfs userland images
#   ./m20lte.sh ship [cmdline]      loader + payload + pack + flash
#   ./m20lte.sh status              display current artifact sizes and layout
#
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$HERE"

# Ensure local toolchain is in PATH
export PATH="$HERE/xnu-deps/host/bin:/media/dev/3A3E549FFDB4573D/pox-begoker/kerdevdep/clang/bin:$PATH"

DEVICE="m20lte"
EMBED="out/m20lte-boot.img"
PAYLOAD="out/usb-payload.bin"
UEFI_FD="out/SILICIUM_UEFI.fd"
FASTBOOT="${FASTBOOT:-fastboot}"
DEFAULT_CMDLINE="cpus=8 bootcpu=auto soc=2 fb_soc=2 keys=1"

die() { echo "m20lte.sh: $*" >&2; exit 1; }

cmd_loader() {
	echo "==> Building xnuloader for $DEVICE (GICv2)..."
	GIC_V2=1 xnuloader/build.sh
	cp -f xnuloader/loader.efi out/loader.efi 2>/dev/null || true
	echo "==> Loader built: xnuloader/loader.efi ($(wc -c < xnuloader/loader.efi) bytes)"
}

cmd_payload() {
	local cmdline="${1:-$DEFAULT_CMDLINE}"
	echo "==> Packaging XNUP payload with cmdline: '$cmdline'..."
	mkdir -p out
	[ -f xnuloader/loader.efi ] || cmd_loader

	# Configure payload options
	local args=(
		-o "$PAYLOAD"
		loader.efi=xnuloader/loader.efi
	)
	[ -n "${M20_USB:-}" ] && args+=(--usb)

	# If kernel exists in out/mach.m20lte, note partition/size
	if [ -f "out/mach.$DEVICE" ]; then
		local ksize
		ksize=$(printf '%x' "$(wc -c < "out/mach.$DEVICE")")
		args+=(--kpart system --koff 0 --ksize "$ksize")
	fi

	# If root.apfs exists, configure root
	if [ -f "../userland/root.apfs" ]; then
		local rsize
		rsize=$(printf '%x' "$(wc -c < "../userland/root.apfs")")
		args+=(--rpart system --roff 2000000 --rsize "$rsize")
	fi

	[ -n "$cmdline" ] && args+=(--cmdline "$cmdline")

	python3 xnuloader/mkpayload.py "${args[@]}"
	echo "==> Payload created: $PAYLOAD ($(wc -c < "$PAYLOAD") bytes)"
}

cmd_pack() {
	echo "==> Packaging Samsung Galaxy M20 boot image..."
	mkdir -p out
	[ -f "$PAYLOAD" ] || cmd_payload "$DEFAULT_CMDLINE"
	[ -f "$UEFI_FD" ] || cp -f "../uefi/SILICIUM_UEFI.fd" "$UEFI_FD"

	python3 tools/pack_m20lte.py \
		--shim "../uefi/BootShim.bin" \
		--fd "$UEFI_FD" \
		--payload "$PAYLOAD" \
		--dt "../device/samsung/m20lte/prebuilt/dt.img" \
		-o "$EMBED"

	echo "==> Pack completed: $EMBED"
}

fb_wait() {
	local i
	echo "==> Waiting for device in Log access (USB) mode..."
	for i in $(seq 1 30); do
		"$FASTBOOT" devices 2>/dev/null | grep -q fastboot && return 0
		sleep 1
	done
	die "no fastboot device: on the phone choose 'Log access (USB)' in the HackiOS menu and connect USB"
}

cmd_ulog() {
	fb_wait
	echo "==> Pulling last log via Fastboot protocol..."
	"$FASTBOOT" oem lastlog > /dev/null 2>&1 || die "oem lastlog failed"
	"$FASTBOOT" get_staged ../xnulog.bin > /dev/null 2>&1 || die "get_staged failed"
	python3 -c "
d = open('../xnulog.bin', 'rb').read().replace(b'\0', b'').decode('utf-8', 'replace')
open('../xnulog.txt', 'w').write(d)
print(d)"
	echo "==> Saved log to ../xnulog.txt"
}

cmd_flash() {
	local slot="${1:-BOOT}"
	[ -f "$EMBED" ] || cmd_pack

	echo "==> Checking for Samsung Download Mode via Heimdall..."
	if ! heimdall detect > /dev/null 2>&1; then
		echo "Device not detected in Download Mode. Trying ADB reboot download..."
		adb reboot download 2>/dev/null || true
		sleep 3
	fi

	echo "==> Flashing $EMBED to $slot..."
	if [ "${slot^^}" = "BOOT" ]; then
		heimdall flash --BOOT "$EMBED" --no-reboot
	elif [ "${slot^^}" = "RECOVERY" ]; then
		heimdall flash --RECOVERY "$EMBED" --no-reboot
	else
		die "Unknown slot $slot. Use BOOT or RECOVERY."
	fi

	echo "==> Rebooting device..."
	heimdall close-pc-screen --resume 2>/dev/null || true
	echo "==> Flash complete! Phone rebooted."
}

cmd_userland() {
	echo "==> Building APFS userland for $DEVICE..."
	cd ../userland
	M20_BRINGUP=1 ./build.sh
	cd "$HERE"
	echo "==> Userland build complete."
}

cmd_kernel() {
	echo "==> Building XNU for $DEVICE (Exynos 7904 / GICv2)..."
	export GIC_V2=1
	if [ ! -d "xnu-src/xnu-8796.121.2" ]; then
		[ -f "xnu/apply.sh" ] && xnu/apply.sh
	fi
	./xnu-build.sh -j"$(nproc)" -k || true
	local k="xnu-src/xnu-8796.121.2/BUILD/obj/DEVELOPMENT_ARM64_BCM2837/mach.development.bcm2837"
	if [ -f "$k" ]; then
		cp -f "$k" "out/mach.$DEVICE"
		echo "==> Kernel built: out/mach.$DEVICE ($(wc -c < "out/mach.$DEVICE") bytes)"
	else
		die "Kernel build failed: binary not found at $k"
	fi
}

cmd_status() {
	echo "=========================================================="
	echo " HackiOS Platform Status: Samsung Galaxy M20 ($DEVICE)"
	echo "=========================================================="
	echo "UEFI Firmware:    $(ls -lh "$UEFI_FD" 2>/dev/null || echo 'Missing')"
	echo "Loader binary:    $(ls -lh xnuloader/loader.efi 2>/dev/null || echo 'Missing')"
	echo "Payload binary:   $(ls -lh "$PAYLOAD" 2>/dev/null || echo 'Missing')"
	echo "Boot Image:       $(ls -lh "$EMBED" 2>/dev/null || echo 'Missing')"
	echo "Kernel Image:     $(ls -lh "out/mach.$DEVICE" 2>/dev/null || echo 'Missing (check out/mach.m20lte)')"
	echo "Root APFS:        $(ls -lh ../userland/root.apfs 2>/dev/null || echo 'Missing')"
	echo "=========================================================="
}

cmd_ship() {
	cmd_loader
	cmd_payload "${1:-$DEFAULT_CMDLINE}"
	cmd_pack
	cmd_flash "BOOT"
}

case "${1:-status}" in
	loader)   cmd_loader ;;
	payload)  cmd_payload "${2:-$DEFAULT_CMDLINE}" ;;
	pack)     cmd_pack ;;
	flash)    cmd_flash "${2:-BOOT}" ;;
	ulog|log) cmd_ulog ;;
	kernel)   cmd_kernel ;;
	userland) cmd_userland ;;
	ship)     cmd_ship "${2:-$DEFAULT_CMDLINE}" ;;
	status)   cmd_status ;;
	*)
		echo "Usage: $0 {loader|payload|pack|flash|ulog|kernel|userland|ship|status}"
		exit 1
		;;
esac
