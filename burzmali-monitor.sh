#!/bin/bash
# Burzmali Monitor - Procedural Body
# Runs as burzmali user, tests responsiveness every 1 second

set -e

# Burzmali's home
BURZMALI_HOME="/var/lib/burzmali"
CONFIG_FILE="/etc/burzmali/config.conf"
STATE_FILE="$BURZMALI_HOME/state/burzmali-state.json"
LOG_FILE="$BURZMALI_HOME/logs/monitor.log"
PAUSED_PIDS_FILE="$BURZMALI_HOME/state/paused-pids.txt"
THROTTLED_PIDS_FILE="$BURZMALI_HOME/state/throttled-pids.txt"
COMMAND_FILE="$BURZMALI_HOME/state/command.txt"

# Load configuration
[ -f "$CONFIG_FILE" ] && source "$CONFIG_FILE"

# Defaults
SCHEDULER_WARN_MS="${SCHEDULER_WARN_MS:-100}"
SCHEDULER_CRITICAL_MS="${SCHEDULER_CRITICAL_MS:-500}"
DISK_WARN_MS="${DISK_WARN_MS:-50}"
DISK_CRITICAL_MS="${DISK_CRITICAL_MS:-200}"
NETWORK_WARN_MS="${NETWORK_WARN_MS:-5}"
NETWORK_CRITICAL_MS="${NETWORK_CRITICAL_MS:-20}"
TIMER_VARIANCE_WARN="${TIMER_VARIANCE_WARN:-5}"
TIMER_VARIANCE_CRITICAL="${TIMER_VARIANCE_CRITICAL:-20}"
MEM_CRITICAL="${MEM_CRITICAL:-95}"
CHECK_INTERVAL="${CHECK_INTERVAL:-1}"
BUILD_DISK="${BUILD_DISK:-/storage/icloud-backup/build}"

TEST_DIR="$BUILD_DISK/.burzmali-test"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

# Responsiveness tests
test_scheduler() {
    local start=$(date +%s%3N)
    /bin/true
    local end=$(date +%s%3N)
    echo $((end - start))
}

test_disk() {
    [ ! -d "$TEST_DIR" ] && mkdir -p "$TEST_DIR" 2>/dev/null || { echo "999"; return; }
    local testfile="$TEST_DIR/test-$$"
    local start=$(date +%s%3N)
    dd if=/dev/zero of="$testfile" bs=4096 count=1 conv=fsync 2>/dev/null
    local end=$(date +%s%3N)
    rm -f "$testfile" 2>/dev/null
    echo $((end - start))
}

test_network() {
    local result=$(ping -c 1 -W 1 127.0.0.1 2>/dev/null | grep 'time=' | sed 's/.*time=\([0-9.]*\).*/\1/')
    [ -n "$result" ] && printf "%.0f" "$result" || echo "999"
}

test_timer_variance() {
    local measurements=()
    for i in {1..10}; do
        local start=$(date +%s%3N)
        : # No-op
        local end=$(date +%s%3N)
        measurements+=($((end - start)))
    done
    local min=${measurements[0]}
    local max=${measurements[0]}
    for val in "${measurements[@]}"; do
        [ "$val" -lt "$min" ] && min=$val
        [ "$val" -gt "$max" ] && max=$val
    done
    echo $((max - min))
}

get_load() {
    awk '{print $1}' /proc/loadavg | cut -d. -f1
}

get_mem_usage() {
    free | awk '/^Mem:/{printf "%.0f", $3/$2 * 100}'
}

get_build_processes() {
    ps aux | grep -E "${BUILD_PROCESS_PATTERNS:-docker|make|gcc}" | grep -v grep | grep -v "$0" | awk '{print $2}'
}

throttle_process() {
    local pid=$1
    kill -0 "$pid" 2>/dev/null || return 1
    sudo renice -n 19 -p "$pid" > /dev/null 2>&1
    sudo ionice -c 3 -p "$pid" > /dev/null 2>&1
    echo "$pid" >> "$THROTTLED_PIDS_FILE"
    log "  Throttled process $pid"
    return 0
}

unthrottle_process() {
    local pid=$1
    kill -0 "$pid" 2>/dev/null || return 1
    sudo renice -n 0 -p "$pid" > /dev/null 2>&1
    sudo ionice -c 2 -n 4 -p "$pid" > /dev/null 2>&1
    log "  Unthrottled process $pid"
    return 0
}

pause_process() {
    local pid=$1
    kill -0 "$pid" 2>/dev/null && sudo kill -STOP "$pid" 2>/dev/null && {
        log "  Paused process $pid"
        return 0
    }
    return 1
}

resume_process() {
    local pid=$1
    kill -0 "$pid" 2>/dev/null && sudo kill -CONT "$pid" 2>/dev/null && {
        log "  Resumed process $pid"
        return 0
    }
    return 1
}

throttle_all_builds() {
    log "⚠️  THROTTLING all build processes"
    > "$THROTTLED_PIDS_FILE"
    local count=0
    while read -r pid; do
        throttle_process "$pid" && ((count++))
    done < <(get_build_processes)
    log "  Throttled $count processes"
}

unthrottle_all_builds() {
    log "✅ UNTHROTTLING build processes"
    [ ! -f "$THROTTLED_PIDS_FILE" ] && return
    local count=0
    while read -r pid; do
        [ -n "$pid" ] && unthrottle_process "$pid" && ((count++))
    done < "$THROTTLED_PIDS_FILE"
    > "$THROTTLED_PIDS_FILE"
    log "  Unthrottled $count processes"
}

emergency_stop() {
    log "🚨 EMERGENCY STOP"
    # Kill Docker
    docker ps -q 2>/dev/null | while read -r container; do
        timeout 5 docker stop "$container" 2>/dev/null || docker kill "$container" 2>/dev/null
    done
    # Pause all builds
    > "$PAUSED_PIDS_FILE"
    while read -r pid; do
        pause_process "$pid"
    done < <(get_build_processes)
}

check_system() {
    local sched_ms=$(test_scheduler)
    local disk_ms=$(test_disk)
    local net_ms=$(test_network)
    local timer_var=$(test_timer_variance)
    local mem=$(get_mem_usage)
    local load=$(get_load)
    local state="${CURRENT_STATE:-MONITORING}"

    # Export state as JSON for brain
    cat > "$STATE_FILE" <<EOF
{
  "timestamp": "$(date -Iseconds)",
  "scheduler_ms": $sched_ms,
  "disk_ms": $disk_ms,
  "network_ms": $net_ms,
  "timer_variance_ms": $timer_var,
  "memory_pct": $mem,
  "load": $load,
  "state": "$state",
  "thresholds": {
    "scheduler_warn": $SCHEDULER_WARN_MS,
    "scheduler_crit": $SCHEDULER_CRITICAL_MS,
    "disk_warn": $DISK_WARN_MS,
    "disk_crit": $DISK_CRITICAL_MS
  }
}
EOF

    # Determine action
    local is_critical=0
    local is_warning=0

    if [ "$sched_ms" -ge "$SCHEDULER_CRITICAL_MS" ] || \
       [ "$disk_ms" -ge "$DISK_CRITICAL_MS" ] || \
       [ "$timer_var" -ge "$TIMER_VARIANCE_CRITICAL" ] || \
       [ "$mem" -ge "$MEM_CRITICAL" ]; then
        is_critical=1
    fi

    if [ "$sched_ms" -ge "$SCHEDULER_WARN_MS" ] || \
       [ "$disk_ms" -ge "$DISK_WARN_MS" ] || \
       [ "$timer_var" -ge "$TIMER_VARIANCE_WARN" ]; then
        is_warning=1
    fi

    if [ "$is_critical" -eq 1 ]; then
        log "🔴 CRITICAL: sched=${sched_ms}ms, disk=${disk_ms}ms, timer_var=${timer_var}ms"
        emergency_stop
        CURRENT_STATE="EMERGENCY"
        return
    fi

    if [ "$is_warning" -eq 1 ] && [ "$state" = "MONITORING" ]; then
        log "🟡 WARNING: sched=${sched_ms}ms, disk=${disk_ms}ms, timer_var=${timer_var}ms"
        throttle_all_builds
        CURRENT_STATE="THROTTLED"
        return
    fi

    if [ "$state" = "THROTTLED" ] && [ "$is_warning" -eq 0 ]; then
        log "🟢 RESPONSIVE: sched=${sched_ms}ms, disk=${disk_ms}ms"
        unthrottle_all_builds
        CURRENT_STATE="MONITORING"
    fi
}

cleanup() {
    log "Burzmali monitor stopping"
    [ -f "$THROTTLED_PIDS_FILE" ] && while read -r pid; do
        [ -n "$pid" ] && unthrottle_process "$pid"
    done < "$THROTTLED_PIDS_FILE"
    [ -f "$PAUSED_PIDS_FILE" ] && while read -r pid; do
        [ -n "$pid" ] && resume_process "$pid"
    done < "$PAUSED_PIDS_FILE"
    rm -rf "$TEST_DIR" 2>/dev/null
}

trap cleanup EXIT INT TERM

log "═══════════════════════════════════════════"
log "Burzmali Monitor Started"
log "User: $(whoami), Home: $BURZMALI_HOME"
log "Config: $CONFIG_FILE"
log "═══════════════════════════════════════════"

mkdir -p "$TEST_DIR" 2>/dev/null
> "$PAUSED_PIDS_FILE"
> "$THROTTLED_PIDS_FILE"
CURRENT_STATE="MONITORING"

while true; do
    check_system
    sleep "$CHECK_INTERVAL"
done
