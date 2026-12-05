#!/bin/bash
# beta_log_report.sh
# Shell wrapper for log_report C program.
# Discovers all log files, passes them to the C program,
# and appends output to log_summary.log.

LOG_DIR="$HOME/logs"
C_PROGRAM_DIR="$HOME/c_programs"
SUMMARY_LOG="$LOG_DIR/log_summary.log"
BINARY="$C_PROGRAM_DIR/log_report"
SOURCE="$C_PROGRAM_DIR/log_report.c"

# Compile if binary doesn't exist or source is newer
if [ ! -f "$BINARY" ] || [ "$SOURCE" -nt "$BINARY" ]; then
    echo "Compiling log_report..."
    make -C "$C_PROGRAM_DIR" build
    if [ $? -ne 0 ]; then
        echo "Compilation failed"
        exit 1
    fi
fi

# Discover all .log files in logs directory
LOG_FILES=$(find "$LOG_DIR" -name "*.log" -type f | tr '\n' ' ')

if [ -z "$LOG_FILES" ]; then
    echo "No log files found in $LOG_DIR"
    exit 0
fi

echo "Found log files: $LOG_FILES"

# Run C program with all log files as arguments
TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
OUTPUT=$("$BINARY" $LOG_FILES)

# Append output with timestamp to summary log
echo "=== Log Report: $TIMESTAMP ===" >> "$SUMMARY_LOG"
echo "$OUTPUT" >> "$SUMMARY_LOG"

# Print to stdout
echo "$OUTPUT"
echo "Report appended to $SUMMARY_LOG"
