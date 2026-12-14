#include "LocalChannel.h"
#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <limits.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#define PREFIX "/private/tmp/che-vpn."
#define SUFFIX "/session"
#define RANDOM_LEN 12

static int private_dir(const char *path, uid_t uid, char *dir) {
    const size_t start = strlen(PREFIX);
    const size_t n = start + RANDOM_LEN;
    if (!path || strncmp(path, PREFIX, start) || strlen(path) != n + strlen(SUFFIX)
        || strcmp(path+n, SUFFIX)) return 0;
    for (size_t i = start; i < n; i++) if (!isalnum((unsigned char)path[i])) return 0;
    memcpy(dir, path, n);
    dir[n] = 0;
    struct stat info;
    return !lstat(dir, &info) && S_ISDIR(info.st_mode) && info.st_uid == uid && !(info.st_mode & 077);
}

static int setup_fd(int fd) {
    int one = 1;
    if (fd >= 0 && (fcntl(fd, F_SETFD, FD_CLOEXEC) < 0 ||
                    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one) < 0)) {
        close(fd);
        return -1;
    }
    return fd;
}

static struct sockaddr_un address(const char *path) {
    struct sockaddr_un addr = {0};
    addr.sun_len = sizeof addr;
    addr.sun_family = AF_UNIX;
    strlcpy(addr.sun_path, path, sizeof addr.sun_path);
    return addr;
}

int cv_listen(char *path, size_t capacity) {
    char dir[] = PREFIX "XXXXXXXXXXXX";
    if (!path || capacity < sizeof dir + strlen(SUFFIX) || !mkdtemp(dir)) return -1;
    snprintf(path, capacity, "%s%s", dir, SUFFIX);
    int fd = setup_fd(socket(AF_UNIX, SOCK_STREAM, 0));
    struct sockaddr_un addr = address(path);
    if (fd < 0 || bind(fd, (const struct sockaddr *)&addr, sizeof addr) ||
        chmod(path, 0600) || listen(fd, 1)) {
        cv_dispose(fd, path);
        return -1;
    }
    return fd;
}

void cv_dispose(int listener, const char *path) {
    char dir[108];
    if (listener >= 0) close(listener);
    if (private_dir(path, getuid(), dir)) {
        unlink(path);
        rmdir(dir);
    }
}

static pid_t verified_peer(int fd, uid_t expected) {
    uid_t uid;
    gid_t gid;
    pid_t pid = 0;
    socklen_t len = sizeof pid;
    if (getpeereid(fd, &uid, &gid) || uid != expected ||
        getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) || len != sizeof pid || pid <= 0) return -1;
    return pid;
}

int cv_dial(const char *path, uid_t owner, pid_t pid) {
    char dir[108];
    if (pid <= 0 || !private_dir(path, owner, dir)) return -1;
    int fd = setup_fd(socket(AF_UNIX, SOCK_STREAM, 0));
    if (fd < 0) return -1;
    struct sockaddr_un addr = address(path);
    if (connect(fd, (const struct sockaddr *)&addr, sizeof addr) || verified_peer(fd, owner) != pid) {
        close(fd);
        return -1;
    }
    return fd;
}

int cv_accept(int listener, uid_t expected, const char *executable, int timeout_ms) {
    struct pollfd item = {.fd = listener, .events = POLLIN};
    if (timeout_ms < 0 || poll(&item, 1, timeout_ms) != 1 || !(item.revents & POLLIN)) return -1;
    int fd = setup_fd(accept(listener, NULL, NULL));
    if (fd < 0) return -1;
    pid_t pid = verified_peer(fd, expected);
    char actual[PROC_PIDPATHINFO_MAXSIZE] = {0};
    struct stat a, b;
    if (pid <= 0 || !executable || proc_pidpath(pid, actual, sizeof actual) <= 0 ||
        stat(actual, &a) || stat(executable, &b) || a.st_dev != b.st_dev || a.st_ino != b.st_ino) {
        close(fd);
        return -1;
    }
    return fd;
}

static int exact_io(int fd, void *buf, size_t size, int sending) {
    unsigned char *cursor = buf;
    while (size) {
        ssize_t result = sending ? send(fd, cursor, size, 0) : recv(fd, cursor, size, 0);
        if (result < 0 && errno == EINTR) continue;
        if (result <= 0) return -1;
        cursor += result;
        size -= (size_t)result;
    }
    return 0;
}

int cv_send_frame(int fd, const void *data, size_t length) {
    if (!data || !length || length > 4096) return -1;
    uint32_t size = htonl((uint32_t)length);
    if (exact_io(fd, &size, sizeof size, 1)) return -1;
    return exact_io(fd, (void *)data, length, 1);
}

int cv_receive_frame(int fd, char *buffer, size_t capacity) {
    uint32_t size = 0;
    if (!buffer || exact_io(fd, &size, sizeof size, 0)) return -1;
    size = ntohl(size);
    if (!size || size >= capacity || size > 4096 || exact_io(fd, buffer, size, 0)
        || memchr(buffer, 0, size)) return -1;
    buffer[size] = '\0';
    return (int)size;
}

int cv_valid_origin(const char *origin) {
    if (!origin || strncmp(origin, "https://", 8)) return 0;
    const char *host = origin + 8;
    size_t n = strcspn(host, ":/");
    if (!n || n > 253 || !memchr(host, '.', n)) return 0;
    size_t label = 0;
    for (size_t i = 0; i < n; i++) {
        unsigned char ch = host[i];
        if (ch == '.') {
            if (!label || host[i-1] == '-') return 0;
            label = 0;
        } else {
            if (ch == '-' ? !label : !isascii(ch) || !isalnum(ch)) return 0;
            if (++label > 63) return 0;
        }
    }
    if (!label || host[n-1] == '-') return 0;
    const char *tail = host + n;
    if (*tail == ':') {
        ++tail;
        size_t digits = strspn(tail, "0123456789");
        if (!digits || digits > 5 || tail[0] == '0' || strtol(tail, NULL, 10) > 65535) return 0;
        tail += digits;
    }
    return !strcmp(tail, "/");
}

int cv_valid_grant(const char *grant) {
    if (!grant || strncmp(grant, "DSID=", 5) || !grant[5] || strlen(grant) > 2053) return 0;
    for (const unsigned char *p = (const unsigned char *)grant + 5; *p; p++)
        if (*p < 0x21 || *p > 0x7e || strchr("\";,\\", *p)) return 0;
    return 1;
}

int cv_valid_path(const char *path) {
    if (!path || *path != '/' || strlen(path) > 2048 || strstr(path, "//")) return 0;
    for (const char *p = path; *p; ++p) {
        if (!isascii((unsigned char)*p) || (!isalnum((unsigned char)*p) && !strchr("/.-_~", *p))) return 0;
        if (*p == '/' && p[1] == '.' && (!p[2] || p[2] == '/' ||
            (p[2] == '.' && (!p[3] || p[3] == '/')))) return 0;
    }
    return 1;
}

char cv_http_failure(int status) {
    if (status == 401) return 'L';
    if (status == 403) return 'B';
    if (status >= 300 && status < 400) return 'G';
    if (status == 404 || status == 405 || status == 410) return 'U';
    return 'T';
}

int cv_next_protocol(char result, int pulse) {
    // Only the explicit oNCP-disabled signal calls for the newer protocol.
    return result == 'V' && !pulse;
}

int cv_mode(const char *header) {
    if (!header) return -1;
    if (!strcmp(header, "che-vpn/2/auto")) return 0;
    if (!strcmp(header, "che-vpn/2/pulse")) return 1;
    return -1;
}

char cv_failure(char hint, int result) {
    if (hint && hint != 'V') return hint;
    if (result == -EPERM) return 'I';
    if (result == -EINVAL) return 'M';
    if (result == -EIO || result == -ETIMEDOUT || result == -ECONNRESET) return 'F';
    return 'T';
}
