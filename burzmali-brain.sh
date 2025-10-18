#!/bin/bash
# Burzmali Brain - LLM-Powered Meta-Controller
# Periodically evaluates system state, adjusts parameters, decides next evaluation time

set -e

AGENT_NAME="Burzmali"
CONFIG_FILE="/etc/burzmali/config.conf"
STATE_FILE="/var/run/burzmali-state.json"
NEXT_EVAL_FILE="/var/run/burzmali-next-eval.txt"
PARAM_FILE="/etc/burzmali/params.conf"

# Load config
[ -f "$CONFIG_FILE" ] && source "$CONFIG_FILE"

# LLM configuration
LLM_MODE="${LLM_MODE:-local}"
LLM_ENDPOINT="${LLM_ENDPOINT:-http://localhost:11434/api/generate}"
LLM_MODEL="${LLM_MODEL:-llama3.2:latest}"
LLM_API_KEY="${LLM_API_KEY:-}"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [BRAIN] $*"
}

# Query LLM with identity awareness
query_llm() {
    local prompt="$1"
    local context="$2"

    local system_prompt="You are Burzmali, an intelligent system management agent.

Your identity: You are Burzmali (named after the Bene Gesserit in Dune). You monitor and manage system resources, make intelligent decisions about load management, and communicate with your administrator via Signal.

Your capabilities:
- Monitor system responsiveness metrics
- Adjust monitoring thresholds dynamically
- Control build process priorities
- Communicate via Signal with personality
- Decide when you need to think again

Current mode: Strategic evaluation (you are not running constantly - only when needed)

$context"

    case "$LLM_MODE" in
        local)
            query_ollama "$prompt" "$system_prompt"
            ;;
        api)
            query_api "$prompt" "$system_prompt"
            ;;
        *)
            echo "ERROR: Unknown LLM mode: $LLM_MODE"
            return 1
            ;;
    esac
}

query_ollama() {
    local prompt="$1"
    local system="$2"

    curl -s "$LLM_ENDPOINT" \
        -H "Content-Type: application/json" \
        -d "$(jq -n \
            --arg model "$LLM_MODEL" \
            --arg prompt "$prompt" \
            --arg system "$system" \
            '{model: $model, prompt: $prompt, system: $system, stream: false, options: {temperature: 0.3}}')" | \
    jq -r '.response'
}

query_api() {
    local prompt="$1"
    local system="$2"

    # Anthropic Claude
    curl -s "$LLM_ENDPOINT" \
        -H "Content-Type: application/json" \
        -H "x-api-key: $LLM_API_KEY" \
        -H "anthropic-version: 2023-06-01" \
        -d "$(jq -n \
            --arg model "claude-3-5-sonnet-20241022" \
            --arg system "$system" \
            --arg prompt "$prompt" \
            '{model: $model, max_tokens: 2048, temperature: 0.3, system: $system, messages: [{role: "user", content: $prompt}]}')" | \
    jq -r '.content[0].text'
}

# Strategic evaluation - LLM decides everything
strategic_evaluation() {
    log "Performing strategic evaluation..."

    # Get current state
    local state=$(cat "$STATE_FILE" 2>/dev/null || echo '{}')

    # Extract metrics
    local sched_ms=$(echo "$state" | jq -r '.scheduler_ms // 0')
    local disk_ms=$(echo "$state" | jq -r '.disk_ms // 0')
    local net_ms=$(echo "$state" | jq -r '.network_ms // 0')
    local timer_var=$(echo "$state" | jq -r '.timer_variance_ms // 0')
    local mem_pct=$(echo "$state" | jq -r '.memory_pct // 0')
    local load=$(echo "$state" | jq -r '.load // 0')
    local current_state=$(echo "$state" | jq -r '.state // "UNKNOWN"')

    # Get recent history (last 10 evaluations)
    local history=$(tail -10 /var/log/burzmali-brain.log 2>/dev/null || echo "No history")

    local context="Current System State ($(date)):
Scheduler latency: ${sched_ms}ms
Disk I/O latency: ${disk_ms}ms
Network latency: ${net_ms}ms
Timer variance: ${timer_var}ms
Memory usage: ${mem_pct}%
Load: $load
State: $current_state

Recent History:
$history

Current Thresholds (you can adjust these):
$(cat "$PARAM_FILE" 2>/dev/null || echo "Default parameters")
"

    local prompt="Burzmali, analyze the current situation and provide strategic guidance.

Respond in JSON format:
{
  \"assessment\": \"Brief analysis of current state\",
  \"action\": \"none|adjust_thresholds|throttle|emergency|notify_admin\",
  \"reasoning\": \"Why you chose this action\",
  \"threshold_adjustments\": {
    \"scheduler_warn_ms\": 100,
    \"disk_warn_ms\": 50,
    \"comment\": \"Why these changes\"
  },
  \"next_eval_seconds\": 300,
  \"next_eval_reason\": \"Why you chose this interval\",
  \"signal_message\": \"Message to send to admin (if any)\"
}

Think strategically:
- Adjust thresholds based on patterns you observe
- Decide when you need to think again (short interval if concerned, long if stable)
- Communicate with admin if something notable is happening
- Remember: You are Burzmali, use your personality in messages"

    local response=$(query_llm "$prompt" "$context")

    # Parse and execute LLM decisions
    execute_brain_decisions "$response"

    # Log evaluation
    echo "[$(date)] EVALUATION: $response" >> /var/log/burzmali-brain.log
}

# Execute decisions from LLM brain
execute_brain_decisions() {
    local json_response="$1"

    # Extract action
    local action=$(echo "$json_response" | jq -r '.action // "none"')
    local reasoning=$(echo "$json_response" | jq -r '.reasoning // "No reasoning provided"')
    local next_eval=$(echo "$json_response" | jq -r '.next_eval_seconds // 300')
    local signal_msg=$(echo "$json_response" | jq -r '.signal_message // ""')

    log "Decision: $action"
    log "Reasoning: $reasoning"
    log "Next evaluation in: ${next_eval}s"

    # Apply threshold adjustments if any
    if echo "$json_response" | jq -e '.threshold_adjustments' > /dev/null 2>&1; then
        log "Adjusting thresholds based on strategic analysis..."

        # Extract new thresholds
        local sched_warn=$(echo "$json_response" | jq -r '.threshold_adjustments.scheduler_warn_ms // empty')
        local disk_warn=$(echo "$json_response" | jq -r '.threshold_adjustments.disk_warn_ms // empty')
        local comment=$(echo "$json_response" | jq -r '.threshold_adjustments.comment // "Brain adjustment"')

        # Update parameter file
        if [ -n "$sched_warn" ] || [ -n "$disk_warn" ]; then
            cat > "$PARAM_FILE" <<EOF
# Burzmali Dynamic Parameters
# Last adjusted: $(date)
# Reason: $comment

${sched_warn:+SCHEDULER_WARN_MS=$sched_warn}
${disk_warn:+DISK_WARN_MS=$disk_warn}
EOF
            log "Parameters updated: $comment"
        fi
    fi

    # Execute action
    case "$action" in
        throttle)
            echo "THROTTLE_REQUEST" > /var/run/burzmali-command.txt
            ;;
        emergency)
            echo "EMERGENCY_STOP" > /var/run/burzmali-command.txt
            ;;
        notify_admin)
            if [ -n "$signal_msg" ]; then
                /usr/local/bin/burzmali-signal.sh send "$signal_msg"
            fi
            ;;
    esac

    # Schedule next evaluation
    local next_time=$(($(date +%s) + next_eval))
    echo "$next_time" > "$NEXT_EVAL_FILE"
    log "Next evaluation scheduled for: $(date -d @$next_time 2>/dev/null || date -r $next_time)"
}

# Check if it's time to think
should_evaluate() {
    if [ ! -f "$NEXT_EVAL_FILE" ]; then
        return 0  # First run
    fi

    local next_time=$(cat "$NEXT_EVAL_FILE")
    local now=$(date +%s)

    if [ "$now" -ge "$next_time" ]; then
        return 0
    fi

    return 1
}

# Process natural language query
process_query() {
    local query="$1"

    local context="The administrator has sent you a message via Signal.
Current system state: $(cat "$STATE_FILE" 2>/dev/null || echo '{}')"

    local prompt="Query from your administrator: \"$query\"

Respond as Burzmali with your personality. Be helpful, concise, and informative. You can use emojis when appropriate to convey meaning."

    local response=$(query_llm "$prompt" "$context")

    # Send response via Signal
    /usr/local/bin/burzmali-signal.sh send "$response"

    log "Processed query: $query → Response sent"
}

# Main execution
case "${1:-}" in
    evaluate)
        strategic_evaluation
        ;;
    query)
        shift
        process_query "$*"
        ;;
    should-run)
        should_evaluate && echo "YES" || echo "NO"
        ;;
    force)
        # Force evaluation regardless of schedule
        strategic_evaluation
        ;;
    test)
        echo "Testing Burzmali brain..."
        query_llm "Introduce yourself briefly as Burzmali." ""
        ;;
    *)
        echo "Usage: $0 {evaluate|query|should-run|force|test}"
        exit 1
        ;;
esac
