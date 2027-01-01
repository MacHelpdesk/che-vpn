#pragma once
#include <sys/types.h>
#include <stddef.h>
#include <stdint.h>

// A fresh channel for one sign-in and the tunnel program. It has no name: nobody can come to it who was not given an end.
int cv_pair(int ends[2]);
int cv_send_frame(int fd, const void *data, size_t length);
int cv_receive_frame(int fd, char *buffer, size_t capacity);
int cv_valid_origin(const char *origin);
int cv_valid_path(const char *path);
int cv_open_utun(char *name, size_t capacity);
int cv_pass_interface(int channel, int device);
int cv_take_interface(int channel);
int cv_owns_ipv4(const char *name, uint32_t address);
// Whether the system's table has the route `network`/`prefix` on the interface `name`: 1 yes, 0 no, -1 unknown. `network`
// has the 4 bytes of AF_INET or the 16 of AF_INET6.
int cv_has_route(int family, const unsigned char *network, int prefix, const char *name);
