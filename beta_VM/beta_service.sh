#!/bin/bash
# beta_service.sh
# Creates, installs, and manages a custom systemd service
# that runs the monitoring collection loop as a background daemon.

SETTINGS_FILE=~/config/settings.json
INTERVAL=$(jq -r '.collect_interval_sec' "$SETTINGS_FILE")
SERVICE_NAME="vm-monitor"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
SCRIPT_PATH="$HOME/beta_collect.sh"
USER_NAME=$(whoami)

# Input argument: action
ACTION=$1

if [ -z "$ACTION" ]; then
    echo "Usage: $0 {install|start|stop|status|logs}"
    exit 1
fi

case "$ACTION" in

    install)
        echo "Installing $SERVICE_NAME service..."

        # Generate systemd unit file
        sudo bash -c "cat > $SERVICE_FILE" << SERVICEEOF
[Unit]
Description=VM Monitoring Service - Beta
After=network.target

[Service]
Type=simple
User=$USER_NAME
WorkingDirectory=$HOME
Environment=HOME=$HOME
ExecStart=/bin/bash -c 'while true; do $SCRIPT_PATH; sleep $INTERVAL; done'
Restart=on-failure
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICEEOF

        # Reload systemd and enable service
        sudo systemctl daemon-reload
        sudo systemctl enable "$SERVICE_NAME"
        echo "Service installed and enabled successfully"
        ;;

    start)
        sudo systemctl start "$SERVICE_NAME"
        sleep 1
        STATUS=$(systemctl is-active "$SERVICE_NAME")
        echo "Service $SERVICE_NAME started: $STATUS"
        ;;

    stop)
        sudo systemctl stop "$SERVICE_NAME"
        sleep 1
        STATUS=$(systemctl is-active "$SERVICE_NAME")
        echo "Service $SERVICE_NAME stopped: $STATUS"
        ;;

    status)
        # Parse systemctl status output
        ACTIVE=$(systemctl is-active "$SERVICE_NAME")
        PID=$(systemctl show "$SERVICE_NAME" --property=MainPID | cut -d= -f2)
        MEMORY=$(systemctl show "$SERVICE_NAME" --property=MemoryCurrent | cut -d= -f2)

        # Convert memory to MB
        if [ "$MEMORY" != "[not set]" ] && [ -n "$MEMORY" ] && [ "$MEMORY" -gt 0 ] 2>/dev/null; then
            MEMORY_MB=$(echo "scale=1; $MEMORY/1048576" | bc)
        else
            MEMORY_MB="N/A"
        fi

        # Get uptime
        UPTIME=$(systemctl show "$SERVICE_NAME" --property=ActiveEnterTimestamp \
            | cut -d= -f2)

        echo "SERVICE $SERVICE_NAME"
        echo "  state=$ACTIVE"
        echo "  pid=$PID"
        echo "  started=$UPTIME"
        echo "  memory=${MEMORY_MB}MB"
        ;;

    logs)
        # Show last 20 log entries
        echo "Last 20 log entries for $SERVICE_NAME:"
        sudo journalctl -u "$SERVICE_NAME" --no-pager -n 20
        ;;

    *)
        echo "Invalid action: $ACTION"
        echo "Usage: $0 {install|start|stop|status|logs}"
        exit 1
        ;;
esac
