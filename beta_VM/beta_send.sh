#!/bin/bash
# beta_send.sh
# Encrypts outgoing snapshots with peer's GPG key and sends via SCP.
# Receives and decrypts incoming encrypted snapshots from Alpha.
# Logs all transactions to exchange.log.

# Read configuration
PEER_HOST=$(jq -r '.peer_hostname' ~/config/settings.json)
PEER_USER=$(jq -r '.peer_user' ~/config/settings.json)
DATA_DIR=$(jq -r '.data_dir' ~/config/settings.json | sed 's|~|'"$HOME"'|')
LOG_DIR=$(jq -r '.log_dir' ~/config/settings.json | sed 's|~|'"$HOME"'|')

OUTBOX="$HOME/exchange/outbox"
INBOX="$HOME/exchange/inbox"
SENT_DIR="$LOG_DIR/sent"
REJECTED_DIR="$LOG_DIR/rejected"
EXCHANGE_LOG="$LOG_DIR/exchange.log"

# GPG email of the peer used to encrypt outgoing files
PEER_GPG="alpha@vm.local"

SENT_COUNT=0
RECEIVED_COUNT=0
VALID_COUNT=0
REJECTED_COUNT=0

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

# --- SEND: encrypt and SCP each .json file in outbox to peer ---
for FILE in "$OUTBOX"/*.json; do
    [ -e "$FILE" ] || continue

    BASENAME=$(basename "$FILE")
    ENCRYPTED="$OUTBOX/${BASENAME}.gpg"

    # Encrypt using peer's GPG public key
    gpg --batch --yes --trust-model always \
        --recipient "$PEER_GPG" \
        --output "$ENCRYPTED" \
        --encrypt "$FILE"

    if [ $? -eq 0 ]; then
        # SCP encrypted file to peer's inbox
        scp -i ~/.ssh/id_rsa "$ENCRYPTED" \
            "${PEER_USER}@${PEER_HOST}:~/exchange/inbox/"

        if [ $? -eq 0 ]; then
            SENT_COUNT=$((SENT_COUNT + 1))
            TS=$(date -u +"%Y%m%d_%H%M%S")
            mv "$FILE" "$SENT_DIR/${TS}_${BASENAME}"
            rm -f "$ENCRYPTED"
            echo "$TIMESTAMP SENT $BASENAME to $PEER_HOST" >> "$EXCHANGE_LOG"
        fi
    fi
done

# --- RECEIVE: decrypt each .gpg file in inbox ---
for FILE in "$INBOX"/*.gpg; do
    [ -e "$FILE" ] || continue

    BASENAME=$(basename "$FILE" .gpg)
    DECRYPTED="$INBOX/${BASENAME}"
    RECEIVED_COUNT=$((RECEIVED_COUNT + 1))

    # Decrypt using local private key
    gpg --batch --yes \
        --output "$DECRYPTED" \
        --decrypt "$FILE"

    if [ $? -eq 0 ]; then
        # Validate JSON
        if jq empty "$DECRYPTED" 2>/dev/null; then
            jq ". += [$(cat $DECRYPTED)]" "$DATA_DIR/metrics.json" \
                > /tmp/metrics_tmp.json && \
                mv /tmp/metrics_tmp.json "$DATA_DIR/metrics.json"
            VALID_COUNT=$((VALID_COUNT + 1))
            echo "$TIMESTAMP RECEIVED $BASENAME from $PEER_HOST" >> "$EXCHANGE_LOG"
            rm -f "$FILE" "$DECRYPTED"
        else
            mv "$FILE" "$REJECTED_DIR/"
            REJECTED_COUNT=$((REJECTED_COUNT + 1))
            echo "$TIMESTAMP REJECTED invalid JSON: $BASENAME" >> "$EXCHANGE_LOG"
        fi
    else
        mv "$FILE" "$REJECTED_DIR/"
        REJECTED_COUNT=$((REJECTED_COUNT + 1))
        echo "$TIMESTAMP REJECTED decryption failed: $BASENAME" >> "$EXCHANGE_LOG"
    fi
done

# Print summary
echo "SENT $SENT_COUNT files to $PEER_HOST | RECEIVED $RECEIVED_COUNT files (valid=$VALID_COUNT rejected=$REJECTED_COUNT)"
