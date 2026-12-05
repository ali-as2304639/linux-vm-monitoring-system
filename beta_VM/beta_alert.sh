#!/bin/bash
# beta_alert.sh
# Subscribes to Redis vm-alerts channel on Alpha VM.
# Logs incoming alerts and performs local threshold analysis.
# Implements exponential backoff retry on connection failure.

SETTINGS_FILE=~/config/settings.json
THRESHOLD_FILE=~/config/thresholds.json
REDIS_HOST=$(jq -r '.redis_host' "$SETTINGS_FILE")
REDIS_PORT=$(jq -r '.redis_port' "$SETTINGS_FILE")
LOG_DIR=$(jq -r '.log_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')
DATA_DIR=$(jq -r '.data_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')

PEER_ALERTS_LOG="$LOG_DIR/peer_alerts.log"
ALERT_LOG="$LOG_DIR/alerts.log"

# Read thresholds
CPU_WARN=$(jq -r '.cpu_warn' "$THRESHOLD_FILE")
CPU_CRIT=$(jq -r '.cpu_crit' "$THRESHOLD_FILE")
MEM_WARN=$(jq -r '.mem_warn' "$THRESHOLD_FILE")
MEM_CRIT=$(jq -r '.mem_crit' "$THRESHOLD_FILE")
DISK_WARN=$(jq -r '.disk_warn' "$THRESHOLD_FILE")
DISK_CRIT=$(jq -r '.disk_crit' "$THRESHOLD_FILE")

ALERT_COUNTER=1

# Function to perform local threshold analysis
do_local_analysis() {
    HOSTNAMES=$(jq -r '[.[].hostname] | unique[]' "$DATA_DIR/metrics.json" 2>/dev/null)
    for HOST in $HOSTNAMES; do
        LATEST=$(jq -r --arg h "$HOST" \
            '[.[] | select(.hostname == $h)] | last' \
            "$DATA_DIR/metrics.json")

        CPU=$(echo "$LATEST" | jq -r '.cpu_pct')
        MEM=$(echo "$LATEST" | jq -r '.mem_pct')
        DISK=$(echo "$LATEST" | jq -r '.disk_pct')

        for METRIC_INFO in "cpu_pct:$CPU:$CPU_WARN:$CPU_CRIT" \
                           "mem_pct:$MEM:$MEM_WARN:$MEM_CRIT" \
                           "disk_pct:$DISK:$DISK_WARN:$DISK_CRIT"; do
            METRIC=$(echo "$METRIC_INFO" | cut -d: -f1)
            VALUE=$(echo "$METRIC_INFO" | cut -d: -f2)
            WARN=$(echo "$METRIC_INFO" | cut -d: -f3)
            CRIT=$(echo "$METRIC_INFO" | cut -d: -f4)

            SEVERITY=""
            THRESHOLD=""

            if (( $(echo "$VALUE >= $CRIT" | bc -l) )); then
                SEVERITY="CRITICAL"
                THRESHOLD=$CRIT
            elif (( $(echo "$VALUE >= $WARN" | bc -l) )); then
                SEVERITY="WARNING"
                THRESHOLD=$WARN
            else
                continue
            fi

            ALERT_ID="ALT_$(date -u +"%Y%m%d_%H%M%S")_$(printf '%04d' $ALERT_COUNTER)"
            ALERT_COUNTER=$((ALERT_COUNTER + 1))
            TS=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

            ALERT=$(jq -n \
                --arg id "$ALERT_ID" \
                --arg host "$HOST" \
                --arg metric "$METRIC" \
                --argjson value "$VALUE" \
                --argjson threshold "$THRESHOLD" \
                --arg severity "$SEVERITY" \
                --arg ts "$TS" \
                '{alert_id: $id, hostname: $host, metric: $metric, value: $value, threshold: $threshold, severity: $severity, timestamp: $ts}')

            echo "$ALERT" >> "$ALERT_LOG"
            redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" PUBLISH vm-alerts "$ALERT" > /dev/null

            PREFIX="[WARN]"
            [ "$SEVERITY" = "CRITICAL" ] && PREFIX="[CRIT]"
            echo "$PREFIX $TS $HOST ${METRIC}=${VALUE} (threshold=${THRESHOLD})"
        done
    done
}

# Exponential backoff retry loop
RETRY_DELAY=2
MAX_DELAY=60

echo "Starting Redis alert subscriber..."

while true; do
    if ! redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" PING > /dev/null 2>&1; then
        echo "Cannot connect to Redis at $REDIS_HOST:$REDIS_PORT. Retrying in ${RETRY_DELAY}s..."
        echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") RETRY delay=${RETRY_DELAY}s" >> "$PEER_ALERTS_LOG"
        sleep "$RETRY_DELAY"
        RETRY_DELAY=$(( RETRY_DELAY * 2 ))
        [ "$RETRY_DELAY" -gt "$MAX_DELAY" ] && RETRY_DELAY=$MAX_DELAY
        continue
    fi

    RETRY_DELAY=2
    echo "Connected to Redis at $REDIS_HOST:$REDIS_PORT"

    # Run local analysis once
    do_local_analysis

    # Subscribe and process only lines starting with {
    redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" SUBSCRIBE vm-alerts | \
    while read -r LINE; do
        if echo "$LINE" | grep -q '^{'; then
            ALERT_JSON="$LINE"
            SEVERITY=$(echo "$ALERT_JSON" | jq -r '.severity // "INFO"')
            HOSTNAME=$(echo "$ALERT_JSON" | jq -r '.hostname // "unknown"')
            METRIC=$(echo "$ALERT_JSON" | jq -r '.metric // "unknown"')
            VALUE=$(echo "$ALERT_JSON" | jq -r '.value // "0"')
            THRESHOLD=$(echo "$ALERT_JSON" | jq -r '.threshold // "0"')
            TS=$(echo "$ALERT_JSON" | jq -r '.timestamp // "unknown"')

            echo "$ALERT_JSON" >> "$PEER_ALERTS_LOG"

            PREFIX="[WARN]"
            [ "$SEVERITY" = "CRITICAL" ] && PREFIX="[CRIT]"
            echo "$PREFIX $TS $HOSTNAME ${METRIC}=${VALUE} (threshold=${THRESHOLD})"
        fi
    done
done
