#!/usr/bin/env bash
set -euo pipefail

# Default: LineageOS Aperture CaptureActivity
# Alternative: com.motorola.camera3/com.motorola.camera.Camera
COMPONENT="${1:-org.lineageos.aperture/.CaptureActivity}"
PACKAGE="${COMPONENT%%/*}"

# Optional ADB device serial if multiple devices are attached (e.g. ADB_SERIAL=...)
ADB=(adb)
if [[ -n "${ADB_SERIAL:-}" ]]; then
    ADB=(adb -s "$ADB_SERIAL")
fi

# Writable via file:// URI without MediaStore SecurityException
REMOTE_FILE="/sdcard/Pictures/.adb_capture_$(date +%s)_$$.jpg"
CLEANED=0

cleanup() {
    if [[ "$CLEANED" -eq 0 ]]; then
        "${ADB[@]}" shell "rm -f '$REMOTE_FILE'" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

# 1. Single adb shell session: wake, launch intent, wait for activity close, verify file
if ! "${ADB[@]}" shell "
    input keyevent KEYCODE_WAKEUP
    rm -f '$REMOTE_FILE'
    am start -W -n '$COMPONENT' \
        -a android.media.action.IMAGE_CAPTURE \
        --eu output 'file://$REMOTE_FILE' || exit 1

    while dumpsys activity activities | grep -E 'topResumedActivity|ResumedActivity' | grep -Fq '$PACKAGE'; do
        sleep 0.15
    done

    if [ ! -s '$REMOTE_FILE' ]; then
        sleep 0.2
    fi
    [ -s '$REMOTE_FILE' ] || exit 2
" >&2; then
    echo "Error: Camera closed without writing an image (canceled or launch failed)." >&2
    exit 1
fi

# 2. Stream raw JPEG bytes directly to PC stdout and delete remote temp file in one call
"${ADB[@]}" exec-out "cat '$REMOTE_FILE' && rm -f '$REMOTE_FILE'"
CLEANED=1
