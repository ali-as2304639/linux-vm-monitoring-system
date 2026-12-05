# Makefile for log_report C program
# Builds, cleans, and runs the log summarizer

CC = gcc
CFLAGS = -Wall -Wextra
TARGET = log_report

# Build target: compile the C source file
build: $(TARGET).c
	$(CC) $(CFLAGS) -o $(TARGET) $(TARGET).c

# Run target: build first then execute shell wrapper
run: build
	./beta_log_report.sh

# Clean target: remove compiled binary
clean:
	rm -f $(TARGET)

.PHONY: build run clean
