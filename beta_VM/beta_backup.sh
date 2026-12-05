#!/bin/bash
# beta_backup.sh
# Creates encrypted backups of monitoring data, rotates old logs,
# and cleans up stale exchange files.

SETTINGS_FILE=~/config/settings.json
DATA_DIR=$(jq -r '.data_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')
LOG_DIR=$(jq -r '.log_dir' "$SETTINGS_FILE" | sed 's|~|'"$HOME"'|')
BACKUP_DIR="$HOME/backup"
BACKUP_LOGS_DIR="$HOME/backup/logs"
PASSPHRASE_ENV=$(jq -r '.backup_passphrase_env' "$SETTINGS_FILE")

# Get passphrase from environment variable
PASSPHRASE="${!PASSPHRASE_ENV}"
if [ -z "$PASSPHRASE" ]; then
    # Refuse to run without a passphrase rather than falling back to a hardcoded key
    echo "Error: set the $PASSPHRASE_ENV environment variable before running backups." >&2
    exit 1
fi

DATE=$(date -u +"%Y%m%d")
BACKUP_FILE="$BACKUP_DIR/backup_${DATE}.tar.gz.gpg"
TEMP_ARCHIVE="/tmp/backup_${DATE}.tar.gz"

ROTATED=0
CLEANED=0
DELETED=0

# Create compressed archive of data and logs
echo "Creating backup archive..."
tar -czf "$TEMP_ARCHIVE" \
    "$DATA_DIR/metrics.json" \
    "$LOG_DIR"/*.log \
    "$HOME/exchange/inbox/"* \
    2>/dev/null

# Encrypt the archive using GPG symmetric encryption
gpg --batch --yes \
    --symmetric \
    --cipher-algo AES256 \
    --passphrase "$PASSPHRASE" \
    --output "$BACKUP_FILE" \
    "$TEMP_ARCHIVE"

# Remove temporary unencrypted archive
rm -f "$TEMP_ARCHIVE"

# Get backup file size
BACKUP_SIZE=$(du -sh "$BACKUP_FILE" 2>/dev/null | cut -f1)
echo "BACKUP created $BACKUP_FILE (size=${BACKUP_SIZE})"

# Rotate logs: compress log files older than 7 days
for LOGFILE in "$LOG_DIR"/*.log; do
    [ -e "$LOGFILE" ] || continue
    if [ $(find "$LOGFILE" -mtime +7 2>/dev/null | wc -l) -gt 0 ]; then
        gzip "$LOGFILE"
        mv "${LOGFILE}.gz" "$BACKUP_LOGS_DIR/"
        ROTATED=$((ROTATED + 1))
    fi
done
echo "ROTATED $ROTATED log files to $BACKUP_LOGS_DIR/"

# Clean up stale exchange files older than 3 days
for DIR in "$HOME/exchange/inbox" "$HOME/exchange/outbox"; do
    OLD_FILES=$(find "$DIR" -type f -mtime +3 2>/dev/null)
    if [ -n "$OLD_FILES" ]; then
        COUNT=$(echo "$OLD_FILES" | wc -l)
        echo "$OLD_FILES" | xargs rm -f
        CLEANED=$((CLEANED + COUNT))
    fi
done
echo "CLEANED $CLEANED stale exchange files"

# Delete backup files older than 30 days
OLD_BACKUPS=$(find "$BACKUP_DIR" -maxdepth 1 -name "*.tar.gz.gpg" -mtime +30 2>/dev/null)
if [ -n "$OLD_BACKUPS" ]; then
    COUNT=$(echo "$OLD_BACKUPS" | wc -l)
    echo "$OLD_BACKUPS" | xargs rm -f
    DELETED=$((DELETED + COUNT))
fi
echo "DELETED $DELETED backup older than 30 days"
