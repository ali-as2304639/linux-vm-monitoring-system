#!/bin/bash
# alpha_health.sh
# Checks peer VM reachability, verifies remote services,
# and tracks uptime/downtime history. Publishes state changes to Redis.

# Read configuration
SETTINGS_FILE=~/config/settings.json
REDIS_HOST=$(jq -r '.redis_host' "$SETTINGS_FILE")
REDIS_PORT=$(jq -r '.redis_port' "$SETTINGS_FILE")
LOG_DIR=$(jq -r '.log_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')
PEER_USER=$(jq -r '.peer_user' "$SETTINGS_FILE")

HEALTH_LOG="$LOG_DIR/health.log"
STATE_FILE="/tmp/peer_state.txt"

# Input argument: peer hostname
PEER=$1

# Validate input argument
if [ -z "$PEER" ]; then
    echo "Usage: $0 <peer-hostname>"
    echo "Example: $0 beta-vm"
    exit 1
fi

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

# Check 1: Ping the peer (1 probe, 2 second timeout)
if ping -c 1 -W 2 "$PEER" > /dev/null 2>&1; then
    PING_STATUS="OK"
else
    PING_STATUS="FAIL"
fi

# Check 2: Check TCP port 22 (SSH)
if nc -z -w 2 "$PEER" 22 > /dev/null 2>&1; then
    SSH_STATUS="OPEN"
else
    SSH_STATUS="CLOSED"
fi

# Check 3: Check TCP port 6379 (Redis)
if nc -z -w 2 "$PEER" 6379 > /dev/null 2>&1; then
    REDIS_STATUS="OPEN"
else
    REDIS_STATUS="CLOSED"
fi

# Check 4: SSH into peer and check if redis service is active
SVC_REDIS=$(ssh -i ~/.ssh/id_rsa -o ConnectTimeout=5 -o BatchMode=yes \
    "${PEER_USER}@${PEER}" \
    "systemctl is-active redis-server 2>/dev/null || echo inactive" 2>/dev/null)

# If SSH failed entirely, mark as unknown
if [ -z "$SVC_REDIS" ]; then
    SVC_REDIS="unknown"
fi
SVC_REDIS=$(echo "$SVC_REDIS" | head -1 | tr -d '\n\r')

# Determine overall peer state
if [ "$PING_STATUS" = "OK" ] && [ "$SSH_STATUS" = "OPEN" ]; then
    CURRENT_STATE="UP"
else
    CURRENT_STATE="DOWN"
fi

# Check previous state for state-change detection
PREVIOUS_STATE="UNKNOWN"
if [ -f "$STATE_FILE" ]; then
    PREVIOUS_STATE=$(cat "$STATE_FILE")
fi

# If state changed publish alert to Redis
if [ "$PREVIOUS_STATE" != "UNKNOWN" ] && [ "$PREVIOUS_STATE" != "$CURRENT_STATE" ]; then
    ALERT=$(jq -n \
        --arg peer "$PEER" \
        --arg state "$CURRENT_STATE" \
        --arg prev "$PREVIOUS_STATE" \
        --arg ts "$TIMESTAMP" \
        '{type: "state_change", hostname: $peer, previous: $prev, current: $state, timestamp: $ts}')
    redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" PUBLISH vm-alerts "$ALERT" > /dev/null
    echo "STATE CHANGE $PEER: $PREVIOUS_STATE -> $CURRENT_STATE"
fi

# Save current state for next run
echo "$CURRENT_STATE" > "$STATE_FILE"

# Append structured health log entry
LOG_ENTRY="$TIMESTAMP target=$PEER ping=$PING_STATUS ssh=$SSH_STATUS redis=$REDIS_STATUS svc_redis=$SVC_REDIS"
echo "$LOG_ENTRY" >> "$HEALTH_LOG"

# Print to stdout
echo "$LOG_ENTRY"
