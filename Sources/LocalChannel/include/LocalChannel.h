#pragma once
#include <sys/types.h>
#include <stddef.h>
#include <stdint.h>

// A fresh, private local channel for one native login and one tunnel process.
int cv_listen(char *path, size_t capacity);
void cv_dispose(int listener, const char *path);
int cv_dial(const char *path, uid_t owner, pid_t pid);
int cv_accept(int listener, uid_t expected, const char *executable, int timeout_ms);
int cv_send_frame(int fd, const void *data, size_t length);
int cv_receive_frame(int fd, char *buffer, size_t capacity);
int cv_valid_origin(const char *origin);
int cv_valid_grant(const char *grant);
int cv_valid_path(const char *path);
char cv_http_failure(int status);
int cv_next_protocol(char result, int pulse);
int cv_mode(const char *header);
char cv_failure(char hint, int result);
