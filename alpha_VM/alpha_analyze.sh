#!/bin/bash
# alpha_analyze.sh
# Continuously monitors metrics.json, compares latest metrics against
# thresholds, generates alert records, and publishes to Redis channel.

# Read configuration
THRESHOLD_FILE=~/config/thresholds.json
SETTINGS_FILE=~/config/settings.json
DATA_DIR=$(jq -r '.data_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')
LOG_DIR=$(jq -r '.log_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')
INTERVAL=$(jq -r '.collect_interval_sec' "$SETTINGS_FILE")
REDIS_HOST=$(jq -r '.redis_host' "$SETTINGS_FILE")
REDIS_PORT=$(jq -r '.redis_port' "$SETTINGS_FILE")

# Read thresholds from thresholds.json
CPU_WARN=$(jq -r '.cpu_warn' "$THRESHOLD_FILE")
CPU_CRIT=$(jq -r '.cpu_crit' "$THRESHOLD_FILE")
MEM_WARN=$(jq -r '.mem_warn' "$THRESHOLD_FILE")
MEM_CRIT=$(jq -r '.mem_crit' "$THRESHOLD_FILE")
DISK_WARN=$(jq -r '.disk_warn' "$THRESHOLD_FILE")
DISK_CRIT=$(jq -r '.disk_crit' "$THRESHOLD_FILE")

ALERT_LOG="$LOG_DIR/alerts.log"
ALERT_COUNTER=1

# Function to check a metric against warn/crit thresholds
# Arguments: hostname, metric_name, value, warn_threshold, crit_threshold
check_threshold() {
    local HOSTNAME=$1
    local METRIC=$2
    local VALUE=$3
    local WARN=$4
    local CRIT=$5

    local SEVERITY=""
    local THRESHOLD=""

    # Determine severity by comparing value to thresholds
    if (( $(echo "$VALUE >= $CRIT" | bc -l) )); then
        SEVERITY="CRITICAL"
        THRESHOLD=$CRIT
    elif (( $(echo "$VALUE >= $WARN" | bc -l) )); then
        SEVERITY="WARNING"
        THRESHOLD=$WARN
    else
        # Value is within normal range, no alert needed
        return
    fi

    # Generate unique alert ID
    local ALERT_ID="ALT_$(date -u +"%Y%m%d_%H%M%S")_$(printf '%04d' $ALERT_COUNTER)"
    ALERT_COUNTER=$((ALERT_COUNTER + 1))
    local TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

    # Build alert JSON object
    local ALERT=$(jq -n \
        --arg id "$ALERT_ID" \
        --arg host "$HOSTNAME" \
        --arg metric "$METRIC" \
        --argjson value "$VALUE" \
        --argjson threshold "$THRESHOLD" \
        --arg severity "$SEVERITY" \
        --arg ts "$TIMESTAMP" \
        '{alert_id: $id, hostname: $host, metric: $metric, value: $value, threshold: $threshold, severity: $severity, timestamp: $ts}' | jq -c .)

    # Append alert to alerts.log
    echo "$ALERT" >> "$ALERT_LOG"

    # Publish alert to Redis channel vm-alerts
    redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" PUBLISH vm-alerts "$ALERT" > /dev/null

    # Print alert to stdout
    echo "ALERT $SEVERITY $HOSTNAME ${METRIC}=${VALUE} (threshold=${THRESHOLD})"
}

echo "Starting threshold analyzer (interval=${INTERVAL}s)..."

# Main monitoring loop
while true; do
    # Get list of unique hostnames in metrics.json
    HOSTNAMES=$(jq -r '[.[].hostname] | unique[]' "$DATA_DIR/metrics.json")

    for HOST in $HOSTNAMES; do
        # Get the latest snapshot for this hostname
        LATEST=$(jq -r --arg h "$HOST" \
            '[.[] | select(.hostname == $h)] | last' \
            "$DATA_DIR/metrics.json")

        # Extract metric values
        CPU=$(echo "$LATEST" | jq -r '.cpu_pct')
        MEM=$(echo "$LATEST" | jq -r '.mem_pct')
        DISK=$(echo "$LATEST" | jq -r '.disk_pct')

        # Check each metric against thresholds
        check_threshold "$HOST" "cpu_pct" "$CPU" "$CPU_WARN" "$CPU_CRIT"
        check_threshold "$HOST" "mem_pct" "$MEM" "$MEM_WARN" "$MEM_CRIT"
        check_threshold "$HOST" "disk_pct" "$DISK" "$DISK_WARN" "$DISK_CRIT"
    done

    # Wait for next interval
    sleep "$INTERVAL"
done
