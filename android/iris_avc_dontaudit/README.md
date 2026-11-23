# Iris AVC dontaudit (APatch)

1. `adb push iris_avc_dontaudit.zip /data/local/tmp/`
2. APatch Manager -> Modules -> Install -> select the zip, then reboot.
3. Manual: `adb shell su -c 'mkdir -p /data/adb/modules/iris_avc_dontaudit'`
4. `adb push module.prop sepolicy.rule /data/local/tmp/`
5. `adb shell su -c 'cp /data/local/tmp/module.prop /data/local/tmp/sepolicy.rule /data/adb/modules/iris_avc_dontaudit/'`
6. `adb shell su -c 'chmod 644 /data/adb/modules/iris_avc_dontaudit/*'`
7. Apply live: `adb shell su -c '/data/adb/ap/bin/magiskpolicy --live --apply /data/adb/modules/iris_avc_dontaudit/sepolicy.rule'`
8. Verify: `adb shell su -c 'magiskpolicy --print-rules | grep "dontaudit untrusted_app_34 magisk"'`
9. Remove: `adb shell su -c 'rm -rf /data/adb/modules/iris_avc_dontaudit'` then reboot.
10. APatch only; do not combine with `selinux_hide` if that setting has rebooted your device.
