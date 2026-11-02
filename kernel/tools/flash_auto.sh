#!/bin/bash

IMG="/media/dev/3A3E549FFDB4573D/m20lte-y2sios/kernel/out/m20lte-boot.img"
if [ ! -f "$IMG" ]; then
    echo "Error: $IMG does not exist"
    exit 1
fi

IMG_MD5=$(md5sum "$IMG" | awk '{print $1}')
IMG_SIZE=$(wc -c < "$IMG")
echo "Target image: $IMG ($IMG_SIZE bytes, md5: $IMG_MD5)"
echo "Waiting for phone connection (ADB, Fastboot, or Heimdall Download Mode)..."

while true; do
    # 1. Heimdall Download Mode
    if heimdall detect 2>/dev/null | grep -q "Device detected"; then
        echo ">>> Heimdall Download Mode detected!"
        echo "Flashing BOOT partition via Heimdall..."
        heimdall flash --BOOT "$IMG" --no-reboot || heimdall flash --BOOT "$IMG"
        echo "Flash complete via Heimdall!"
        exit 0
    fi

    # 2. Fastboot
    if fastboot devices 2>/dev/null | grep -q "fastboot"; then
        echo ">>> Fastboot device detected!"
        echo "Flashing BOOT partition via Fastboot..."
        fastboot flash boot "$IMG"
        fastboot reboot
        echo "Flash complete via Fastboot!"
        exit 0
    fi

    # 3. ADB
    DEV_LINE=$(adb devices 2>/dev/null | grep -E "device$|recovery$|unauthorized$")
    if [ -n "$DEV_LINE" ]; then
        if echo "$DEV_LINE" | grep -q "unauthorized"; then
            echo ">>> ADB device connected but UNAUTHORIZED. Please accept the prompt on phone screen!"
            sleep 2
            continue
        fi

        echo ">>> ADB device detected: $DEV_LINE"
        adb root 2>/dev/null || true
        sleep 1

        # Determine target push path
        DEST="/tmp/m20lte-boot.img"
        if ! adb shell "mkdir -p /tmp 2>/dev/null && touch /tmp/.t 2>/dev/null"; then
            DEST="/data/local/tmp/m20lte-boot.img"
        fi

        echo "Pushing $IMG to $DEST..."
        adb push "$IMG" "$DEST"

        echo "Writing to /dev/block/by-name/BOOT..."
        if adb shell "id" 2>/dev/null | grep -q "uid=0"; then
            adb shell "dd if=$DEST of=/dev/block/by-name/BOOT bs=4096 && sync"
            FLASHED_MD5=$(adb shell "head -c $IMG_SIZE /dev/block/by-name/BOOT | md5sum" | awk '{print $1}')
        else
            adb shell "su -c 'dd if=$DEST of=/dev/block/by-name/BOOT bs=4096 && sync'"
            FLASHED_MD5=$(adb shell "su -c 'head -c $IMG_SIZE /dev/block/by-name/BOOT | md5sum'" | awk '{print $1}')
        fi

        echo "Verification: Local=$IMG_MD5 Flashed=$FLASHED_MD5"
        if [ "$IMG_MD5" = "$FLASHED_MD5" ]; then
            echo "Flash verified successfully! Automatically rebooting now..."
            adb reboot
            exit 0
        else
            echo "MD5 mismatch! Flashing failed."
            exit 1
        fi
    fi

    sleep 1
done
