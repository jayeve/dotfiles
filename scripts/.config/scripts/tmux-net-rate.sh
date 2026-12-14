#!/bin/sh
# tmux-net-rate.sh — show network download/upload rate in the tmux status bar.
# Compares byte counts against a cache file written on the previous poll.
# Called by tmux status-right every status-interval seconds.

CACHE="/tmp/tmux-net-rate.cache"
NOW=$(date +%s)

# ---------------------------------------------------------------------------
# Collect current cumulative byte counts
# ---------------------------------------------------------------------------
OS=$(uname -s)

if [ "$OS" = "Darwin" ]; then
    # Sum all en* physical interfaces (Link# rows avoid duplicate address rows)
    read -r RX TX <<EOF
$(netstat -ib | awk '/^en[0-9]+[[:space:]].*Link#/ {rx+=$7; tx+=$10} END {print rx+0, tx+0}')
EOF
elif [ -f /proc/net/dev ]; then
    read -r RX TX <<EOF
$(awk '/^[[:space:]]*(eth[0-9]|wlan[0-9]|enp[0-9]|wlp[0-9])/ {rx+=$2; tx+=$10} END {print rx+0, tx+0}' /proc/net/dev)
EOF
else
    echo "N/A"
    exit 0
fi

# ---------------------------------------------------------------------------
# Compute rate from previous sample
# ---------------------------------------------------------------------------
fmt_rate() {
    awk -v b="$1" 'BEGIN {
        if      (b >= 1048576) printf "%.1fM/s", b/1048576
        else if (b >= 1024)    printf "%.0fK/s", b/1024
        else                   printf "%.0fB/s", b
    }'
}

if [ -f "$CACHE" ]; then
    read -r PREV_TIME PREV_RX PREV_TX < "$CACHE"
    ELAPSED=$(( NOW - PREV_TIME ))

    if [ "$ELAPSED" -gt 0 ] && [ -n "$PREV_RX" ] && [ -n "$PREV_TX" ]; then
        DRX=$(awk -v cur="$RX" -v prv="$PREV_RX" -v el="$ELAPSED" \
            'BEGIN { d=(cur-prv)/el; print (d<0)?0:int(d) }')
        DTX=$(awk -v cur="$TX" -v prv="$PREV_TX" -v el="$ELAPSED" \
            'BEGIN { d=(cur-prv)/el; print (d<0)?0:int(d) }')
        printf "↓%s ↑%s" "$(fmt_rate "$DRX")" "$(fmt_rate "$DTX")"
    else
        printf "↓--- ↑---"
    fi
else
    printf "↓--- ↑---"
fi

# ---------------------------------------------------------------------------
# Save current sample for next poll
# ---------------------------------------------------------------------------
printf "%s %s %s\n" "$NOW" "$RX" "$TX" > "$CACHE"
