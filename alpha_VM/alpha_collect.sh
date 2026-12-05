#!/bin/bash
# alpha_collect.sh
# Collects system metrics from Alpha VM and stores them as a JSON snapshot.
# Reads peer config from settings.json, appends to metrics.json, and writes
# a snapshot file to the outbox for sending to the peer VM.

# Read configuration values from settings.json using jq
DATA_DIR=$(jq -r '.data_dir' ~/config/settings.json | sed 's|~|'"$HOME"'|')
LOG_DIR=$(jq -r '.log_dir' ~/config/settings.json | sed 's|~|'"$HOME"'|')
HOSTNAME_LOCAL=$(hostname)

# Generate UTC timestamp for this snapshot
TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
TIMESTAMP_FILE=$(date -u +"%Y%m%d_%H%M%S")

# Collect CPU usage percentage (average across all cores)
CPU_PCT=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | cut -d'%' -f1)

# Collect memory usage percentage
MEM_PCT=$(free | awk '/Mem:/ {printf "%.1f", $3/$2 * 100}')

# Collect disk usage percentage for root partition
DISK_PCT=$(df -h / | awk 'NR==2 {print $5}' | tr -d '%')

# Collect 1-minute load average
LOAD_AVG=$(uptime | awk -F'load average:' '{print $2}' | awk -F',' '{print $1}' | tr -d ' ')

# Collect network stats (bytes received and transmitted on main interface)
NET_RX=$(cat /proc/net/dev | grep ens33 | awk '{print $2}')
NET_TX=$(cat /proc/net/dev | grep ens33 | awk '{print $10}')

# Collect top 5 processes by CPU usage
TOP_PROCS=$(ps aux --sort=-%cpu | awk 'NR>1 {print $11}' | head -5 | xargs -I{} basename {} | jq -R . | jq -s .)

# Generate unique ID based on current count of entries in metrics.json
ID=$(jq 'length' "$DATA_DIR/metrics.json")
ID=$((ID + 1))

# Build the JSON snapshot object
SNAPSHOT=$(jq -n \
  --argjson id "$ID" \
  --arg timestamp "$TIMESTAMP" \
  --arg hostname "$HOSTNAME_LOCAL" \
  --argjson cpu "$CPU_PCT" \
  --argjson mem "$MEM_PCT" \
  --argjson disk "$DISK_PCT" \
  --arg load "$LOAD_AVG" \
  --argjson procs "$TOP_PROCS" \
  --arg net_rx "$NET_RX" \
  --arg net_tx "$NET_TX" \
  '{id: $id, timestamp: $timestamp, hostname: $hostname, cpu_pct: $cpu, mem_pct: $mem, disk_pct: $disk, load_avg: $load, top_procs: $procs, net_rx_bytes: $net_rx, net_tx_bytes: $net_tx}')

# Append snapshot to metrics.json array
jq ". += [$SNAPSHOT]" "$DATA_DIR/metrics.json" > /tmp/metrics_tmp.json && mv /tmp/metrics_tmp.json "$DATA_DIR/metrics.json"

# Write snapshot to outbox for sending to peer
OUTBOX_FILE="$HOME/exchange/outbox/snapshot_${TIMESTAMP_FILE}.json"
echo "$SNAPSHOT" > "$OUTBOX_FILE"

# Print confirmation to stdout
echo "COLLECTED snapshot_${TIMESTAMP_FILE}.json (cpu=${CPU_PCT}% mem=${MEM_PCT}% disk=${DISK_PCT}%)"
