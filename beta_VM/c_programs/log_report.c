#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/wait.h>

#define MAX_LINE 1024
#define MAX_FILENAME 256
#define PIPE_BUF_SIZE 4096

/*
 * log_report.c
 * Fork-per-file log summarizer using IPC.
 * Each child process reads one log file and sends a summary
 * back to the parent through a shared pipe.
 * 
 * Demonstrates: fork(), pipe(), wait(), fopen(), read(), write()
 */

int main(int argc, char *argv[]) {
    /* Validate arguments - need at least one log file */
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <logfile1> [logfile2] ...\n", argv[0]);
        return 1;
    }

    int num_files = argc - 1;

    /* Create a single pipe shared by all children to write summaries */
    int pipefd[2];
    if (pipe(pipefd) == -1) {
        perror("pipe failed");
        return 1;
    }

    /* Fork one child process per log file */
    for (int i = 0; i < num_files; i++) {
        pid_t pid = fork();

        if (pid < 0) {
            /* Fork failed */
            perror("fork failed");
            return 1;

        } else if (pid == 0) {
            /* === CHILD PROCESS === */
            /* Close read end - child only writes to pipe */
            close(pipefd[0]);

            char *filepath = argv[i + 1];
            char filename[MAX_FILENAME];
            char line[MAX_LINE];
            int total_lines = 0;
            int warning_count = 0;
            int critical_count = 0;
            char last_timestamp[64] = "N/A";

            /* Open the assigned log file */
            FILE *fp = fopen(filepath, "r");
            if (fp == NULL) {
                /* Cannot open file - report error and exit with status 1 */
                char error_msg[PIPE_BUF_SIZE];
                snprintf(error_msg, sizeof(error_msg),
                    "%s|0|0|0|ERROR\n", filepath);
                write(pipefd[1], error_msg, strlen(error_msg));
                close(pipefd[1]);
                exit(1);
            }

            /* Extract just the filename from full path */
            char *slash = strrchr(filepath, '/');
            strncpy(filename, slash ? slash + 1 : filepath, MAX_FILENAME - 1);

            /* Read file line by line and count metrics */
            while (fgets(line, sizeof(line), fp)) {
                total_lines++;

                /* Count lines containing WARNING using strstr */
                if (strstr(line, "WARNING") != NULL) {
                    warning_count++;
                }

                /* Count lines containing CRITICAL using strstr */
                if (strstr(line, "CRITICAL") != NULL) {
                    critical_count++;
                }

                /* Extract timestamp from first field of last line */
                char temp[64];
                if (sscanf(line, "%63s", temp) == 1) {
                    strncpy(last_timestamp, temp, sizeof(last_timestamp) - 1);
                }
            }

            fclose(fp);

            /* Write pipe-delimited summary to parent via pipe */
            char summary[PIPE_BUF_SIZE];
            snprintf(summary, sizeof(summary),
                "%s|%d|%d|%d|%s\n",
                filename, total_lines, warning_count,
                critical_count, last_timestamp);

            write(pipefd[1], summary, strlen(summary));

            /* Close write end and exit successfully */
            close(pipefd[1]);
            exit(0);
        }
        /* Parent continues forking - does not wait here */
    }

    /* === PARENT PROCESS === */
    /* Close write end - parent only reads from pipe */
    close(pipefd[1]);

    /* Read all child summaries from pipe */
    char buffer[PIPE_BUF_SIZE * 10];
    memset(buffer, 0, sizeof(buffer));
    int total_read = 0;
    int bytes_read;

    while ((bytes_read = read(pipefd[0], buffer + total_read,
            sizeof(buffer) - total_read - 1)) > 0) {
        total_read += bytes_read;
    }
    close(pipefd[0]);

    /* Wait for all child processes and track exit statuses */
    int exited_ok = 0;
    int exited_err = 0;
    int status;

    for (int i = 0; i < num_files; i++) {
        wait(&status);
        /* WIFEXITED checks if child exited normally */
        if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
            exited_ok++;
        } else {
            exited_err++;
        }
    }

    /* Parse summaries and print formatted report */
    int total_lines = 0;
    int total_warnings = 0;
    int total_criticals = 0;

    printf("\nLOG SUMMARY REPORT\n");
    printf("============================================================\n");
    printf("%-20s %8s %10s %10s %s\n",
        "File", "Lines", "Warnings", "Criticals", "Last Entry");
    printf("------------------------------------------------------------\n");

    /* Parse each line of the buffer (one summary per line) */
    char *line_ptr = strtok(buffer, "\n");
    while (line_ptr != NULL) {
        char fname[MAX_FILENAME];
        int lines, warnings, criticals;
        char last_ts[64];

        /* Parse pipe-delimited summary from child */
        if (sscanf(line_ptr, "%[^|]|%d|%d|%d|%s",
                fname, &lines, &warnings, &criticals, last_ts) == 5) {
            printf("%-20s %8d %10d %10d %s\n",
                fname, lines, warnings, criticals, last_ts);
            total_lines += lines;
            total_warnings += warnings;
            total_criticals += criticals;
        }
        line_ptr = strtok(NULL, "\n");
    }

    /* Print totals row */
    printf("------------------------------------------------------------\n");
    printf("%-20s %8d %10d %10d\n",
        "TOTAL", total_lines, total_warnings, total_criticals);
    printf("============================================================\n");
    printf("CHILDREN: forked=%d exited_ok=%d exited_err=%d\n\n",
        num_files, exited_ok, exited_err);

    return 0;
}
