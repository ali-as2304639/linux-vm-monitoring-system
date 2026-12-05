#!/bin/bash
# docs/setup.sh
# Automates the full setup of Alpha VM:
# Installs packages, creates directories, generates GPG keys,
# configures Redis, and initializes all config files.

echo "=== Alpha VM Setup Script ==="

# Update package list
echo "[1/7] Updating packages..."
sudo apt update -y

# Install required packages
echo "[2/7] Installing packages..."
sudo apt install -y openssh-server redis-server jq gnupg

# Configure Redis to bind on all interfaces and start on boot
echo "[3/7] Configuring Redis..."
sudo sed -i 's/^bind 127.0.0.1 ::1/bind 0.0.0.0/' /etc/redis/redis.conf
sudo systemctl enable redis-server
sudo systemctl restart redis-server
redis-cli ping && echo "Redis is running" || echo "Redis failed to start"

# Create required directory structure
echo "[4/7] Creating directories..."
mkdir -p ~/data ~/exchange/inbox ~/exchange/outbox
mkdir -p ~/logs/sent ~/logs/rejected
mkdir -p ~/backup ~/backup/logs
mkdir -p ~/config ~/docs

# Initialize metrics.json as empty array
echo '[]' > ~/data/metrics.json
echo "Initialized ~/data/metrics.json"

# Create config files
echo "[5/7] Creating config files..."
cat > ~/config/settings.json << 'EOF'
{
  "peer_hostname": "beta-vm",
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
echo "[6/7] Setting up GPG keys..."
if ! gpg --list-keys alpha@vm.local > /dev/null 2>&1; then
    gpg --batch --gen-key <<GPGEOF
%no-protection
Key-Type: RSA
Key-Length: 4096
Name-Real: alpha-vm
Name-Email: alpha@vm.local
Expire-Date: 0
GPGEOF
    echo "GPG key generated"
else
    echo "GPG key already exists, skipping"
fi

# Export public key for peer exchange
gpg --export --armor alpha@vm.local > ~/alpha_public.gpg
echo "Public key exported to ~/alpha_public.gpg"
echo "Share this with Beta VM using: scp ~/alpha_public.gpg qustudent@beta-vm:~/"

# Make all scripts executable
echo "[7/7] Setting permissions..."
chmod +x ~/alpha_collect.sh 2>/dev/null
chmod +x ~/alpha_send.sh 2>/dev/null
chmod +x ~/alpha_analyze.sh 2>/dev/null
chmod +x ~/alpha_health.sh 2>/dev/null
chmod +x ~/docs/setup.sh 2>/dev/null

echo ""
echo "=== Setup Complete ==="
echo "Redis status: $(redis-cli ping)"
echo "GPG keys:"
gpg --list-keys
echo ""
echo "Next steps:"
echo "  1. SCP alpha_public.gpg to Beta VM"
echo "  2. Import Beta's public key: gpg --import ~/beta_public.gpg"
echo "  3. Run alpha_collect.sh to start collecting metrics"
