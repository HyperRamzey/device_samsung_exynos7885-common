#!/system/bin/sh
# Publish SystemUI's pid when it is not in the top-app schedtune group. init
# performs the move from the trigger in sysui_stune.rc: this process runs in
# the shell domain and cannot write cgroup files itself. Rollout and
# measurements: sysui_stune.rc, docs/projects/QS-STUTTER.md (Derp repo).
TARGET=/dev/stune/top-app/cgroup.procs
while true; do
    for pid in $(pidof com.android.systemui); do
        grep -qx "$pid" "$TARGET" || setprop debug.sysui_stune.pid "$pid"
    done
    sleep 30
done
