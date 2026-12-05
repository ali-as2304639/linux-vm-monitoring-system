# Distributed Linux VM Monitoring System

A two-machine monitoring system built with Bash, C, Redis, GPG and systemd. Two Ubuntu VMs (**Alpha** and **Beta**) each collect their own system metrics, exchange them securely, analyze them against thresholds, and raise alerts in real time.

Built as a team project for the **Operating Systems** course at Qatar University (Spring 2026).

## Architecture

```
        Alpha VM                                         Beta VM
 ┌───────────────────────┐                      ┌───────────────────────┐
 │ alpha_collect.sh      │   GPG-encrypted SCP  │ beta_collect.sh       │
 │  └─ metrics.json      │ ◄──────────────────► │  └─ metrics.json      │
 │ alpha_send.sh         │                      │ beta_send.sh          │
 │ alpha_analyze.sh ─────┼── Redis pub/sub ────►│ beta_alert.sh         │
 │ alpha_health.sh       │   (vm-alerts)        │ beta_service.sh (systemd)
 │ Redis server          │                      │ beta_backup.sh        │
 └───────────────────────┘                      │ c_programs/log_report │
                                                └───────────────────────┘
```

## Features

| Component | What it does |
|---|---|
| **Metric collection** (`*_collect.sh`) | Captures CPU, memory, disk, load average, network RX/TX and the top 5 processes as timestamped JSON snapshots |
| **Secure exchange** (`*_send.sh`) | Encrypts snapshots with the peer's GPG public key, transfers them over SCP, then decrypts, validates and merges incoming data, quarantining rejected files |
| **Threshold analysis** (`alpha_analyze.sh`) | Compares the latest metrics with configurable warning and critical thresholds and publishes alerts to a Redis channel |
| **Alert subscriber** (`beta_alert.sh`) | Subscribes to Redis alerts, logs them, runs its own local analysis, and reconnects with exponential backoff |
| **Health checks** (`alpha_health.sh`) | Checks peer reachability (ping, SSH and Redis ports), tracks up/down state changes and publishes them |
| **Background service** (`beta_service.sh`) | Generates and manages a custom systemd unit (`install`, `start`, `stop`, `status`, `logs`) that runs collection continuously |
| **Backups** (`beta_backup.sh`) | Creates AES-256 GPG-encrypted backups, rotates old logs and cleans up stale exchange files |
| **Log reporter** (`c_programs/log_report.c`) | A C program that forks one child process per log file and sends summaries back to the parent through a pipe (`fork`, `pipe`, `wait`) |

## Tech stack

Bash · C (POSIX processes and IPC) · Redis pub/sub · GnuPG · SSH/SCP · systemd · jq · Ubuntu Linux

## Setup

Each VM has an automated setup script that installs packages (OpenSSH, Redis, jq, GnuPG), creates the directory layout, generates GPG keys and writes the config files:

```bash
# On Alpha
bash alpha_VM/docs/setup.sh
# On Beta
bash beta_VM/docs/setup.sh
```

Configuration lives in `config/settings.json` (peer hostname, intervals, directories, Redis host) and `config/thresholds.json` (CPU, memory and disk warning/critical levels).

Backups need a passphrase in an environment variable (named by `backup_passphrase_env` in `settings.json`, `VM_BACKUP_KEY` by default):

```bash
export VM_BACKUP_KEY='your-strong-passphrase'
./beta_backup.sh
```

Build and run the C log reporter:

```bash
cd beta_VM/c_programs
make build
./log_report ~/logs/alerts.log ~/logs/health.log
```

## Team

Vael Fazelrahman · Ali Saleh · Ahmad Murei · Laith Gohn
