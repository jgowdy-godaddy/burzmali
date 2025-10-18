# Burzmali - Intelligent System Management Agent

**"I am Burzmali. I watch over your systems with the discipline of the Bene Gesserit."**

Burzmali is a self-aware system management agent that blends procedural monitoring with strategic LLM intelligence. Named after the Bene Gesserit in Dune, Burzmali combines constant vigilance (procedural code) with periodic deep thought (LLM evaluation).

## Architecture Philosophy

### Hybrid Intelligence Model

```
┌─────────────────────────────────────────────────────────────┐
│                        BURZMALI                              │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  ┌──────────────────┐              ┌──────────────────┐     │
│  │   BODY           │              │    BRAIN         │     │
│  │  (Procedural)    │◄────────────►│   (LLM)          │     │
│  │                  │              │                  │     │
│  │ • Runs           │    State     │ • Evaluates      │     │
│  │   constantly     │    JSON      │   periodically   │     │
│  │ • Measures       │              │ • Adjusts        │     │
│  │   metrics        │              │   thresholds     │     │
│  │ • Takes          │              │ • Decides when   │     │
│  │   action         │   Commands   │   to think again │     │
│  │ • Fast           │              │ • Has personality│     │
│  │   response       │              │ • Strategic      │     │
│  └──────────────────┘              └──────────────────┘     │
│         ▲                                   ▲                │
│         │                                   │                │
│         └───────────────┬───────────────────┘                │
│                         │                                    │
│                  ┌──────▼───────┐                            │
│                  │    Signal    │                            │
│                  │  Interface   │                            │
│                  │              │                            │
│                  │ Administrator│                            │
│                  └──────────────┘                            │
└─────────────────────────────────────────────────────────────┘
```

**Key Principles:**

1. **Procedural Body** - Runs every second, lightweight
   - Measures scheduler/disk/network/timer responsiveness
   - Executes immediate actions (throttle/pause/kill)
   - Exports state to JSON

2. **LLM Brain** - Thinks strategically, periodically
   - Analyzes trends and patterns
   - Adjusts monitoring parameters
   - **Decides its own next evaluation time**
   - Communicates with personality

3. **Self-Scheduling** - Brain determines when to think
   - System stable? "I'll check back in 1 hour"
   - System concerning? "I'll check again in 5 minutes"
   - Critical patterns? "I'll monitor closely - 30 seconds"

4. **Identity-Aware** - Burzmali knows who it is
   - Communicates as "Burzmali"
   - Has personality in Signal messages
   - Learns and adapts over time

## Components

### burzmali-monitor.sh (The Body)
- Continuous procedural monitoring (every 1 second)
- Measures responsiveness metrics
- Takes immediate action when needed
- Exports state to `/var/run/burzmali-state.json`
- Checks for brain commands

### burzmali-brain.sh (The Mind)
- Strategic LLM-powered evaluation
- Runs only when scheduled
- Analyzes patterns, not just current state
- **Adjusts its own parameters**
- **Decides next evaluation time**
- Communicates insights via Signal

### burzmali-signal.sh (The Voice)
- Bi-directional Signal communication
- Sends alerts and insights
- Receives commands and queries
- Identity-aware messaging

## Why This Architecture?

### The Problem with Constant LLM Usage
- **Expensive**: API calls cost money
- **Slow**: LLM queries take seconds
- **Wasteful**: Most metrics don't need deep thought
- **Not real-time**: Can't respond to emergencies

### The Problem with Pure Procedural
- **Rigid**: Fixed thresholds don't adapt
- **Dumb**: Can't learn from patterns
- **Reactive**: No strategic thinking
- **Silent**: No explanation of decisions

### Burzmali's Hybrid Solution
- **Body handles emergencies** (ms response time)
- **Brain handles strategy** (adapts over time)
- **Self-scheduling prevents waste** (LLM only when needed)
- **Personality makes it relatable** (human-friendly interface)

## Example Interaction

### Initial Deployment

**Burzmali (via Signal):**
```
👁️ Burzmali initialized.

I am watching your build server with 80 cores.
Currently all metrics are healthy.

I will perform my first strategic evaluation in 5 minutes
to establish baseline patterns.
```

### First Strategic Evaluation (5 min later)

**Burzmali (internally):**
```json
{
  "assessment": "System shows stable pattern. Disk I/O averaging 12ms, scheduler responsive at 5-8ms. No concerning trends.",
  "action": "none",
  "reasoning": "Baseline established. System healthy. No intervention needed.",
  "threshold_adjustments": {},
  "next_eval_seconds": 3600,
  "next_eval_reason": "System is stable with clear patterns. Hourly evaluation sufficient.",
  "signal_message": ""
}
```

*(No message sent - all is well)*

### 1 Hour Later - Load Increases

**Body detects**: Disk I/O now 65ms (above 50ms threshold)

**Body actions**: Throttles builds (nice=19, ionice=idle)

**Body triggers**: Brain evaluation (unusual pattern)

**Burzmali (via Signal):**
```
⚠️  I've noticed increased disk load (65ms) and throttled builds
to protect responsiveness.

Analyzing pattern... This appears to be a normal build spike.
I've adjusted my disk warning threshold to 75ms for this
workload profile.

I'll check again in 10 minutes to confirm the pattern.
```

### You Ask a Question

**You (via Signal):** "Why did you throttle?"

**Burzmali (via Signal):**
```
I observed disk I/O latency spike to 65ms (threshold: 50ms)
combined with timer variance increasing to 8ms. This pattern
indicates the system was becoming stressed.

By throttling (reducing build priority), I've prevented the
system from becoming unresponsive while still allowing builds
to progress. Current disk latency is now 35ms - much healthier.

The builds are still running, just at lower priority. This is
better than pausing them completely. 🎯
```

## Installation

```bash
# Copy all scripts
sudo mkdir -p /etc/burzmali /var/log /var/run
sudo cp burzmali-*.sh /usr/local/bin/
sudo chmod +x /usr/local/bin/burzmali-*.sh

# Configure
sudo cp burzmali-config.example /etc/burzmali/config.conf
sudo nano /etc/burzmali/config.conf

# Setup Signal (required for full functionality)
signal-cli -a +15555551234 register
signal-cli -a +15555551234 verify CODE

# Setup LLM (choose one)
# Option 1: Local (Ollama)
curl -fsSL https://ollama.com/install.sh | sh
ollama pull llama3.2:latest

# Option 2: API (Claude)
# Set LLM_API_KEY in config.conf

# Install systemd service
sudo cp burzmali.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable burzmali
sudo systemctl start burzmali
```

## Configuration

Minimal `/etc/burzmali/config.conf`:

```bash
# Identity
AGENT_NAME="Burzmali"

# Signal
SIGNAL_ACCOUNT="+15555551234"
SIGNAL_RECIPIENT="+15555551234"

# LLM (local)
LLM_MODE="local"
LLM_ENDPOINT="http://localhost:11434/api/generate"
LLM_MODEL="llama3.2:latest"

# Initial evaluation interval (Burzmali will adjust this)
BRAIN_EVAL_INTERVAL=300
```

## Signal Commands

| Command | Response |
|---------|----------|
| `status` | Current metrics and Burzmali's assessment |
| `think` | Force immediate brain evaluation |
| `adjust X` | Tell Burzmali to adjust parameter X |
| `why [action]` | Explain recent decision |
| *(anything else)* | Natural language query to Burzmali |

## How Burzmali Evolves

### Day 1
- Uses default thresholds
- Evaluates frequently (every 5 min)
- Learns baseline patterns

### Week 1
- Has adjusted thresholds for your workload
- Knows normal vs abnormal patterns
- Evaluates less often (every 30 min when stable)
- Can predict problem patterns

### Month 1
- Deep understanding of your system
- Proactive recommendations
- Minimal false positives
- Personality has evolved with your interaction style

## Advanced: Teaching Burzmali

You can guide Burzmali's learning:

**You:** "That throttle at 65ms was too aggressive. The system was fine."

**Burzmali:**
```
Understood. I've adjusted my disk I/O warning threshold from
50ms to 80ms. I was being overly cautious.

I'll also weight timer variance more heavily in future decisions,
as it's a better indicator of actual system stress.

Next strategic evaluation in 15 minutes to validate this
adjustment. 📊
```

**Burzmali (internally updates params.conf):**
```bash
# Burzmali Dynamic Parameters
# Last adjusted: 2025-10-17 17:45:00
# Reason: Admin feedback - 65ms throttle was premature

DISK_WARN_MS=80
TIMER_VARIANCE_WEIGHT=1.5
```

## Philosophy

Burzmali embodies the Bene Gesserit principle: **"The mind can go either direction under stress—toward positive or toward negative: on or off. Think of it as a spectrum whose extremes are unconsciousness at the negative end and hyperconsciousness at the positive end."**

- **Body (Procedural)**: The unconscious reflexes that keep you alive
- **Brain (LLM)**: The hyperconscious analysis that makes you wise
- **Together**: A system that both reacts instantly AND thinks deeply

## Why "Burzmali"?

In Dune, Burzmali is a Bene Gesserit who combines discipline, intelligence, and unwavering dedication to duty. This agent embodies those qualities:

- **Disciplined**: Follows procedures rigorously
- **Intelligent**: Thinks strategically with LLM
- **Dedicated**: Always watching, always protecting
- **Adaptive**: Learns and evolves
- **Communicative**: Explains its reasoning

---

**"I am Burzmali. I do not sleep. I do not forget. I learn from every pattern, every spike, every recovery. Trust in my vigilance."**
