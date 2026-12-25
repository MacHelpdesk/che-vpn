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
int cv_valid_path(const char *path);
int cv_open_utun(char *name, size_t capacity);
int cv_pass_interface(int channel, int device);
int cv_take_interface(int channel);
int cv_owns_ipv4(const char *name, uint32_t address);
// Whether the system's table has the IPv4 route `network`/`prefix` on the interface `name`: 1 yes, 0 no, -1 unknown.
int cv_has_route(uint32_t network, int prefix, const char *name);
