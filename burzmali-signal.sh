#!/bin/bash
# Signal Notification Module for XSC System Monitor
# Sends notifications and accepts commands via Signal

set -e

# Configuration
SIGNAL_CLI="/usr/local/bin/signal-cli"
SIGNAL_ACCOUNT=""  # Your Signal phone number (e.g., +15555551234)
SIGNAL_RECIPIENT=""  # Your Signal phone number to receive notifications
CONFIG_FILE="/etc/xsc-monitor/signal.conf"

# Load config if exists
if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
fi

# Check if signal-cli is installed
check_signal_cli() {
    if [ ! -x "$SIGNAL_CLI" ]; then
        echo "ERROR: signal-cli not found at $SIGNAL_CLI"
        echo "Install with: brew install signal-cli  (or apt install signal-cli)"
        return 1
    fi
    return 0
}

# Send notification via Signal
send_notification() {
    local message="$1"
    local urgent="${2:-false}"

    if ! check_signal_cli; then
        echo "Signal notification failed: signal-cli not installed"
        return 1
    fi

    if [ -z "$SIGNAL_RECIPIENT" ]; then
        echo "Signal notification failed: SIGNAL_RECIPIENT not configured"
        return 1
    fi

    # Add urgency marker
    if [ "$urgent" = "true" ]; then
        message="🚨 URGENT: $message"
    fi

    # Send via signal-cli
    "$SIGNAL_CLI" -a "$SIGNAL_ACCOUNT" send -m "$message" "$SIGNAL_RECIPIENT" 2>&1

    return $?
}

# Send formatted system status
send_status() {
    local sched_ms="$1"
    local disk_ms="$2"
    local net_ms="$3"
    local timer_var="$4"
    local mem_pct="$5"
    local load="$6"
    local state="$7"

    local message="📊 System Status: $state

⏱️ Scheduler: ${sched_ms}ms
💾 Disk I/O: ${disk_ms}ms
🌐 Network: ${net_ms}ms
⏲️ Timer Variance: ${timer_var}ms
🧠 Memory: ${mem_pct}%
📈 Load: $load

$(date '+%Y-%m-%d %H:%M:%S')"

    send_notification "$message"
}

# Send alert
send_alert() {
    local level="$1"  # WARNING, CRITICAL, EMERGENCY
    local message="$2"
    local urgent="false"

    case "$level" in
        CRITICAL|EMERGENCY)
            urgent="true"
            ;;
    esac

    local alert="🔔 System Alert [$level]

$message

$(date '+%Y-%m-%d %H:%M:%S')"

    send_notification "$alert" "$urgent"
}

# Receive and process commands
receive_commands() {
    if ! check_signal_cli; then
        return 1
    fi

    # Receive messages
    "$SIGNAL_CLI" -a "$SIGNAL_ACCOUNT" receive --json 2>/dev/null | \
    jq -r '.[] | select(.dataMessage.message != null) | .dataMessage.message' | \
    while read -r cmd; do
        process_command "$cmd"
    done
}

# Process incoming command
process_command() {
    local cmd="$1"

    case "$cmd" in
        status|STATUS)
            # Trigger status report (implemented by caller)
            echo "STATUS_REQUEST" > /var/run/xsc-monitor-command.txt
            ;;
        pause|PAUSE)
            echo "PAUSE_REQUEST" > /var/run/xsc-monitor-command.txt
            send_notification "⏸️ Pausing all builds per your request"
            ;;
        resume|RESUME)
            echo "RESUME_REQUEST" > /var/run/xsc-monitor-command.txt
            send_notification "▶️ Resuming all builds per your request"
            ;;
        kill|KILL)
            echo "EMERGENCY_STOP" > /var/run/xsc-monitor-command.txt
            send_notification "💀 Emergency stop triggered per your request"
            ;;
        help|HELP)
            send_notification "🤖 Available Commands:

status - Get current system status
pause - Pause all builds
resume - Resume all builds
kill - Emergency stop (kill all builds)
help - This message

Send commands as plain text messages."
            ;;
        *)
            # Unknown command - could pass to LLM for interpretation
            echo "LLM_QUERY:$cmd" > /var/run/xsc-monitor-llm-queue.txt
            ;;
    esac
}

# Main execution
case "${1:-}" in
    send)
        send_notification "$2" "${3:-false}"
        ;;
    status)
        send_status "$2" "$3" "$4" "$5" "$6" "$7" "$8"
        ;;
    alert)
        send_alert "$2" "$3"
        ;;
    receive)
        receive_commands
        ;;
    check)
        check_signal_cli && echo "Signal CLI ready" || echo "Signal CLI not ready"
        ;;
    *)
        echo "Usage: $0 {send|status|alert|receive|check}"
        exit 1
        ;;
esac
