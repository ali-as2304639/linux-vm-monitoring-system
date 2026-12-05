#!/bin/bash
# docs/setup.sh (Beta VM)
# Automates the full setup of Beta VM:
# Installs packages, creates directories, generates GPG keys,
# configures Redis client, creates systemd service, initializes configs.

echo "=== Beta VM Setup Script ==="

# Update package list
echo "[1/7] Updating packages..."
sudo apt update -y

# Install required packages (redis-tools only, not redis-server)
echo "[2/7] Installing packages..."
sudo apt install -y openssh-server redis-tools jq gnupg gcc make

# Create required directory structure
echo "[3/7] Creating directories..."
mkdir -p ~/data ~/exchange/inbox ~/exchange/outbox
mkdir -p ~/logs/sent ~/logs/rejected
mkdir -p ~/backup ~/backup/logs
mkdir -p ~/config ~/docs ~/c_programs

# Initialize metrics.json as empty array
echo '[]' > ~/data/metrics.json
echo "Initialized ~/data/metrics.json"

# Create config files
echo "[4/7] Creating config files..."
cat > ~/config/settings.json << 'EOF'
{
  "peer_hostname": "alpha-vm",
  "peer_user": "qustudent",
  "ssh_key": "~/.ssh/id_rsa",
  "collect_interval_sec": 60,
  "exchange_interval_sec": 300,
  "data_dir": "~/data",
  "log_dir": "~/logs",
  "redis_host": "alpha-vm",
  "redis_port": 6379,
  "backup_passphrase_env": "VM_BACKUP_KEY"
}
EOF

cat > ~/config/thresholds.json << 'EOF'
{
  "cpu_warn": 70,
  "cpu_crit": 90,
  "mem_warn": 75,
  "mem_crit": 90,
  "disk_warn": 80,
  "disk_crit": 95
}
EOF

# Generate GPG key pair if one does not exist
echo "[5/7] Setting up GPG keys..."
if ! gpg --list-keys beta@vm.local > /dev/null 2>&1; then
    gpg --batch --gen-key <<GPGEOF
%no-protection
Key-Type: RSA
Key-Length: 4096
Name-Real: beta-vm
Name-Email: beta@vm.local
Expire-Date: 0
GPGEOF
    echo "GPG key generated"
else
    echo "GPG key already exists, skipping"
fi

# Export public key for peer exchange
gpg --export --armor beta@vm.local > ~/beta_public.gpg
echo "Public key exported to ~/beta_public.gpg"

# Create systemd service unit file for monitoring daemon
echo "[6/7] Creating systemd service..."
sudo bash -c "cat > /etc/systemd/system/vm-monitor.service" << 'SERVICEEOF'
[Unit]
Description=VM Monitoring Service - Beta
After=network.target

[Service]
Type=simple
User=qustudent
WorkingDirectory=/home/qustudent
Environment=HOME=/home/qustudent
ExecStart=/bin/bash -c 'while true; do /home/qustudent/beta_collect.sh; sleep 60; done'
Restart=on-failure
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICEEOF

sudo systemctl daemon-reload
echo "Systemd service created"

# Make all scripts executable
echo "[7/7] Setting permissions..."
chmod +x ~/beta_collect.sh 2>/dev/null
chmod +x ~/beta_send.sh 2>/dev/null
chmod +x ~/beta_alert.sh 2>/dev/null
chmod +x ~/beta_service.sh 2>/dev/null
chmod +x ~/beta_backup.sh 2>/dev/null
chmod +x ~/c_programs/beta_log_report.sh 2>/dev/null
chmod +x ~/docs/setup.sh 2>/dev/null

echo ""
echo "=== Setup Complete ==="
echo "Redis connection test:"
redis-cli -h alpha-vm ping
echo "GPG keys:"
gpg --list-keys
echo ""
echo "Next steps:"
echo "  1. Import Alpha's public key: gpg --import ~/alpha_public.gpg"
echo "  2. Run beta_collect.sh to start collecting metrics"
echo "  3. Run beta_service.sh install to install monitoring service"
