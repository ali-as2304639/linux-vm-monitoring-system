#!/bin/bash
# alpha_send.sh
# Encrypts outgoing snapshots with peer's GPG key and sends via SCP.
# Receives and decrypts incoming encrypted snapshots from the peer.
# Appends valid received snapshots to local metrics.json.

# Read configuration from settings.json
PEER_HOST=$(jq -r '.peer_hostname' ~/config/settings.json)
PEER_USER=$(jq -r '.peer_user' ~/config/settings.json)
DATA_DIR=$(jq -r '.data_dir' ~/config/settings.json | sed 's|~|'"$HOME"'|')
LOG_DIR=$(jq -r '.log_dir' ~/config/settings.json | sed 's|~|'"$HOME"'|')

# Directories
OUTBOX="$HOME/exchange/outbox"
INBOX="$HOME/exchange/inbox"
SENT_DIR="$LOG_DIR/sent"
REJECTED_DIR="$LOG_DIR/rejected"

# GPG email of the peer (used to encrypt files for them)
PEER_GPG="beta@vm.local"

# Counters for summary
SENT_COUNT=0
RECEIVED_COUNT=0
VALID_COUNT=0
REJECTED_COUNT=0

# --- SEND: encrypt and SCP each .json file in outbox to peer ---
for FILE in "$OUTBOX"/*.json; do
    # Skip if no files found
    [ -e "$FILE" ] || continue

    BASENAME=$(basename "$FILE")
    ENCRYPTED="$OUTBOX/${BASENAME}.gpg"

    # Encrypt the file using the peer's GPG public key
    gpg --batch --yes --trust-model always \
        --recipient "$PEER_GPG" \
        --output "$ENCRYPTED" \
        --encrypt "$FILE"

    if [ $? -eq 0 ]; then
        # SCP the encrypted file to peer's inbox
        scp -i ~/.ssh/id_rsa "$ENCRYPTED" \
            "${PEER_USER}@${PEER_HOST}:~/exchange/inbox/"

        if [ $? -eq 0 ]; then
            SENT_COUNT=$((SENT_COUNT + 1))
            # Move original json to sent log with timestamp prefix
            TIMESTAMP=$(date -u +"%Y%m%d_%H%M%S")
            mv "$FILE" "$SENT_DIR/${TIMESTAMP}_${BASENAME}"
            # Remove the encrypted file from outbox
            rm -f "$ENCRYPTED"
        fi
    fi
done

# --- RECEIVE: decrypt each .gpg file in inbox ---
for FILE in "$INBOX"/*.gpg; do
    # Skip if no files found
    [ -e "$FILE" ] || continue

    BASENAME=$(basename "$FILE" .gpg)
    DECRYPTED="$INBOX/${BASENAME}"
    RECEIVED_COUNT=$((RECEIVED_COUNT + 1))

    # Decrypt using local private key
    gpg --batch --yes \
        --output "$DECRYPTED" \
        --decrypt "$FILE"

    if [ $? -eq 0 ]; then
        # Validate it's proper JSON
        if jq empty "$DECRYPTED" 2>/dev/null; then
            # Append received snapshot to local metrics.json
            jq ". += [$(cat $DECRYPTED)]" "$DATA_DIR/metrics.json" \
                > /tmp/metrics_tmp.json && \
                mv /tmp/metrics_tmp.json "$DATA_DIR/metrics.json"
            VALID_COUNT=$((VALID_COUNT + 1))
            # Remove processed files
            rm -f "$FILE" "$DECRYPTED"
        else
            # Invalid JSON — move to rejected
            mv "$FILE" "$REJECTED_DIR/"
            REJECTED_COUNT=$((REJECTED_COUNT + 1))
            echo "REJECTED invalid JSON: $BASENAME" >> "$LOG_DIR/exchange.log"
        fi
    else
        # Decryption failed — move to rejected
        mv "$FILE" "$REJECTED_DIR/"
        REJECTED_COUNT=$((REJECTED_COUNT + 1))
        echo "REJECTED decryption failed: $BASENAME" >> "$LOG_DIR/exchange.log"
    fi
done

# Print summary
echo "SENT $SENT_COUNT files to $PEER_HOST | RECEIVED $RECEIVED_COUNT files (valid=$VALID_COUNT rejected=$REJECTED_COUNT)"
