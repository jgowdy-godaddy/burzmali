#!/bin/bash
# Run this in your working SSH window on bx.ee
# Or pipe it: ssh bx.ee < deploy-burzmali-now.sh

set -e

echo "=== Burzmali Autonomous Deployment ==="
echo "Creating burzmali user..."

# Create burzmali user
if ! id burzmali &>/dev/null; then
    doas useradd -r -m -d /var/lib/burzmali -s /bin/bash -c "Burzmali System Monitor" burzmali
    echo "✓ User created"
else
    echo "✓ User exists"
fi

# Create directory structure
echo "Creating directory structure..."
doas mkdir -p /var/lib/burzmali/{state,logs,history,params}
doas chown -R burzmali:burzmali /var/lib/burzmali
doas mkdir -p /etc/burzmali
echo "✓ Directories created"

# Create config file
echo "Creating config file..."
cat <<'CONFIGEOF' | doas tee /etc/burzmali/config.conf > /dev/null
# Burzmali Configuration
ENABLE_SIGNAL="false"
SIGNAL_NUMBER="+16198803000"
SIGNAL_ADMIN="+16197721062"
CHECK_INTERVAL=1
SCHEDULER_THRESHOLD_MS=100
DISK_THRESHOLD_MS=50
NETWORK_THRESHOLD_MS=20
TIMER_VARIANCE_THRESHOLD_MS=50
CONFIGEOF
echo "✓ Config created"

# Set up sudo permissions
echo "Setting up sudo permissions..."
cat <<'SUDOEOF' | doas tee /etc/sudoers.d/burzmali > /dev/null
burzmali ALL=(ALL) NOPASSWD: /usr/bin/renice
burzmali ALL=(ALL) NOPASSWD: /usr/bin/ionice
burzmali ALL=(ALL) NOPASSWD: /usr/bin/kill
burzmali ALL=(ALL) NOPASSWD: /usr/bin/systemctl
burzmali ALL=(ALL) NOPASSWD: /usr/local/bin/signal-cli
burzmali ALL=(ALL) NOPASSWD: /usr/bin/docker
SUDOEOF
doas chmod 440 /etc/sudoers.d/burzmali
echo "✓ Sudo permissions configured"

# Create monitor script
echo "Creating monitor script..."
cat <<'SCRIPTEOF' | doas tee /usr/local/bin/burzmali-monitor.sh > /dev/null
#!/bin/bash
set -e

# Burzmali - Intelligent System Monitor
# Identity: Burzmali is a protective agent watching over bx.ee
# Role: Prevent system overload from builds while maintaining productivity

BURZMALI_HOME="/var/lib/burzmali"
CONFIG_FILE="/etc/burzmali/config.conf"
STATE_FILE="$BURZMALI_HOME/state/state.json"
LOG_FILE="$BURZMALI_HOME/logs/monitor.log"
THROTTLED_PIDS_FILE="$BURZMALI_HOME/state/throttled-pids.txt"
BUILD_DIR="/storage/icloud-backup/build"
TEST_DIR="$BUILD_DIR/tmp"

# Load config
[ -f "$CONFIG_FILE" ] && source "$CONFIG_FILE"

# Defaults
CHECK_INTERVAL=${CHECK_INTERVAL:-1}
SCHEDULER_THRESHOLD_MS=${SCHEDULER_THRESHOLD_MS:-100}
DISK_THRESHOLD_MS=${DISK_THRESHOLD_MS:-50}
NETWORK_THRESHOLD_MS=${NETWORK_THRESHOLD_MS:-20}
TIMER_VARIANCE_THRESHOLD_MS=${TIMER_VARIANCE_THRESHOLD_MS:-50}
ENABLE_SIGNAL=${ENABLE_SIGNAL:-false}

# State
STATE="MONITORING"
LAST_STATE=""

# Logging
log() {
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
    echo "[$(date +'%Y-%m-%d %H:%M:%S')] $*"
}

# Responsiveness tests
test_scheduler() {
    local start=$(date +%s%3N)
    /bin/true
    echo $(($(date +%s%3N) - start))
}

test_disk() {
    [ ! -d "$TEST_DIR" ] && mkdir -p "$TEST_DIR" 2>/dev/null
    local f="$TEST_DIR/test-$$"
    local start=$(date +%s%3N)
    dd if=/dev/zero of="$f" bs=4096 count=1 conv=fsync 2>/dev/null
    local ms=$(($(date +%s%3N) - start))
    rm -f "$f" 2>/dev/null
    echo $ms
}

test_network() {
    local start=$(date +%s%3N)
    ping -c 1 -W 1 127.0.0.1 > /dev/null 2>&1
    echo $(($(date +%s%3N) - start))
}

test_timer_variance() {
    local measurements=()
    for i in {1..10}; do
        local start=$(date +%s%3N)
        :
        local end=$(date +%s%3N)
        measurements+=($((end - start)))
    done
    local min=${measurements[0]} max=${measurements[0]}
    for val in "${measurements[@]}"; do
        [ "$val" -lt "$min" ] && min=$val
        [ "$val" -gt "$max" ] && max=$val
    done
    echo $((max - min))
}

# State management
update_state() {
    cat > "$STATE_FILE" <<JSONEOF
{
  "timestamp": "$(date -Iseconds)",
  "state": "$STATE",
  "metrics": {
    "scheduler_ms": $scheduler_ms,
    "disk_ms": $disk_ms,
    "network_ms": $network_ms,
    "timer_variance_ms": $timer_variance_ms
  },
  "thresholds": {
    "scheduler": $SCHEDULER_THRESHOLD_MS,
    "disk": $DISK_THRESHOLD_MS,
    "network": $NETWORK_THRESHOLD_MS,
    "timer_variance": $TIMER_VARIANCE_THRESHOLD_MS
  }
}
JSONEOF
}

# Intervention actions
throttle_all() {
    log "⚠️  THROTTLING builds (scheduler: ${scheduler_ms}ms, disk: ${disk_ms}ms)"
    > "$THROTTLED_PIDS_FILE"
    ps aux | grep -E "docker|make|gcc|g\+\+|rustc|cargo" | grep -v grep | awk '{print $2}' | while read pid; do
        sudo renice -n 19 -p "$pid" > /dev/null 2>&1 && echo "$pid" >> "$THROTTLED_PIDS_FILE"
        sudo ionice -c 3 -p "$pid" > /dev/null 2>&1
    done
    local count=$(wc -l < "$THROTTLED_PIDS_FILE" 2>/dev/null || echo 0)
    log "  Throttled $count processes"
}

emergency_kill() {
    log "🚨 EMERGENCY: Killing resource hogs"
    ps aux | grep -E "docker|make|gcc|g\+\+" | grep -v grep | sort -k3 -rn | head -5 | awk '{print $2}' | while read pid; do
        log "  Killing $pid"
        sudo kill -9 "$pid" 2>/dev/null || true
    done
}

restore_all() {
    log "✅ RESTORED: System responsive, restoring priorities"
    [ ! -f "$THROTTLED_PIDS_FILE" ] && return
    while read pid; do
        kill -0 "$pid" 2>/dev/null && sudo renice -n 0 -p "$pid" > /dev/null 2>&1
        kill -0 "$pid" 2>/dev/null && sudo ionice -c 2 -n 4 -p "$pid" > /dev/null 2>&1
    done < "$THROTTLED_PIDS_FILE"
    rm -f "$THROTTLED_PIDS_FILE"
}

send_signal() {
    [ "$ENABLE_SIGNAL" != "true" ] && return
    local msg="$1"
    sudo /usr/local/bin/signal-cli -a "$SIGNAL_NUMBER" send -m "$msg" "$SIGNAL_ADMIN" 2>/dev/null || true
}

# Main loop
log "Burzmali starting (PID: $$)"
log "Monitoring every ${CHECK_INTERVAL}s"

while true; do
    # Measure responsiveness
    scheduler_ms=$(test_scheduler)
    disk_ms=$(test_disk)
    network_ms=$(test_network)
    timer_variance_ms=$(test_timer_variance)

    # Determine state
    LAST_STATE="$STATE"

    if [ "$scheduler_ms" -gt "$((SCHEDULER_THRESHOLD_MS * 3))" ] || [ "$disk_ms" -gt "$((DISK_THRESHOLD_MS * 3))" ]; then
        STATE="EMERGENCY"
    elif [ "$scheduler_ms" -gt "$SCHEDULER_THRESHOLD_MS" ] || [ "$disk_ms" -gt "$DISK_THRESHOLD_MS" ] || [ "$timer_variance_ms" -gt "$TIMER_VARIANCE_THRESHOLD_MS" ]; then
        STATE="THROTTLED"
    else
        STATE="MONITORING"
    fi

    # State transitions
    if [ "$STATE" != "$LAST_STATE" ]; then
        log "State change: $LAST_STATE -> $STATE"
        case "$STATE" in
            THROTTLED)
                throttle_all
                send_signal "⚠️ Burzmali: Server throttled (scheduler: ${scheduler_ms}ms, disk: ${disk_ms}ms)"
                ;;
            EMERGENCY)
                emergency_kill
                send_signal "🚨 Burzmali: EMERGENCY - killed resource hogs"
                ;;
            MONITORING)
                restore_all
                send_signal "✅ Burzmali: Server recovered"
                ;;
        esac
    fi

    # Update state file
    update_state

    sleep "$CHECK_INTERVAL"
done
SCRIPTEOF

doas chmod +x /usr/local/bin/burzmali-monitor.sh
echo "✓ Monitor script created"

# Create systemd service
echo "Creating systemd service..."
cat <<'SERVICEEOF' | doas tee /etc/systemd/system/burzmali.service > /dev/null
[Unit]
Description=Burzmali System Monitor
After=network.target

[Service]
Type=simple
User=burzmali
ExecStart=/usr/local/bin/burzmali-monitor.sh
Restart=always
RestartSec=5
StandardOutput=append:/var/lib/burzmali/logs/monitor.log
StandardError=append:/var/lib/burzmali/logs/monitor.log

# Resource limits
CPUQuota=5%
MemoryLimit=256M

[Install]
WantedBy=multi-user.target
SERVICEEOF

doas systemctl daemon-reload
echo "✓ Service created"

# Start service
echo "Starting Burzmali..."
doas systemctl enable burzmali
doas systemctl restart burzmali
sleep 2

# Verify
if doas systemctl is-active --quiet burzmali; then
    echo "✅ Burzmali is ACTIVE"
    doas systemctl status burzmali --no-pager -l
    echo ""
    echo "Monitor logs:"
    doas tail -10 /var/lib/burzmali/logs/monitor.log 2>/dev/null || echo "(no logs yet)"
    echo ""
    echo "State file:"
    doas cat /var/lib/burzmali/state/state.json 2>/dev/null || echo "(no state yet)"
else
    echo "❌ Burzmali FAILED to start"
    doas journalctl -u burzmali -n 20 --no-pager
    exit 1
fi

echo ""
echo "=== Deployment Complete ==="
echo "To register Signal: Get captcha from https://signalcaptchas.org/registration/generate.html"
echo "Then run: doas /usr/local/bin/signal-cli -a +16198803000 register --captcha 'URL'"
