#!/bin/sh
# tmux-power.sh — show system power draw in watts in the tmux status bar.
# Called by tmux status-right every status-interval seconds.
#
# Sources, tried in order:
#   1. macOS "SystemPower"  (older Intel Macs, e.g. 2017 MacBook Pro)
#   2. macOS "SystemLoad"   (newer Macs; inside PowerTelemetryData)
#   3. Linux power_supply sysfs power_now (µW)

# Print the first value (mW) of the given ioreg key as watts; fail if absent.
ioreg_watts() {
    printf '%s\n' "$IOREG" | grep -o "\"$1\"=[0-9][0-9]*" | head -1 |
        awk -F= '{printf "%.1fW", $2/1000; found=1} END{exit !found}'
}

if command -v ioreg >/dev/null 2>&1; then
    IOREG=$(ioreg -rn AppleSmartBattery)
    ioreg_watts SystemPower && exit 0
    ioreg_watts SystemLoad && exit 0
fi

for bat in BAT0 BAT1; do
    f="/sys/class/power_supply/$bat/power_now"
    if [ -f "$f" ]; then
        awk '{printf "%.1fW", $1/1000000}' "$f"
        exit 0
    fi
done

echo "N/A"
