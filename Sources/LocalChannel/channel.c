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
#include <ifaddrs.h>
#include <net/if.h>
#include <net/if_utun.h>
#include <net/route.h>
#include <netinet/in.h>
#include <sys/kern_control.h>
#include <sys/sys_domain.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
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
    if (!data || !length || length > 32768) return -1;
    uint32_t size = htonl((uint32_t)length);
    if (exact_io(fd, &size, sizeof size, 1)) return -1;
    return exact_io(fd, (void *)data, length, 1);
}

int cv_receive_frame(int fd, char *buffer, size_t capacity) {
    uint32_t size = 0;
    if (!buffer || exact_io(fd, &size, sizeof size, 0)) return -1;
    size = ntohl(size);
    if (!size || size >= capacity || size > 32768 || exact_io(fd, buffer, size, 0)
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

int cv_valid_path(const char *path) {
    if (!path || *path != '/' || strlen(path) > 2048 || strstr(path, "//")) return 0;
    for (const char *p = path; *p; ++p) {
        if (!isascii((unsigned char)*p) || (!isalnum((unsigned char)*p) && !strchr("/.-_~", *p))) return 0;
        if (*p == '/' && p[1] == '.' && (!p[2] || p[2] == '/' ||
            (p[2] == '.' && (!p[3] || p[3] == '/')))) return 0;
    }
    return 1;
}


int cv_open_utun(char *name, size_t capacity) {
    if (geteuid() != 0 || getuid() != 0 || !name || capacity < IFNAMSIZ) return -1;
    int fd = setup_fd(socket(PF_SYSTEM, SOCK_DGRAM, SYSPROTO_CONTROL));
    if (fd < 0) return -1;
    struct ctl_info control = {0};
    strlcpy(control.ctl_name, UTUN_CONTROL_NAME, sizeof control.ctl_name);
    if (ioctl(fd, CTLIOCGINFO, &control) < 0) goto error;
    struct sockaddr_ctl addr = {0};
    addr.sc_family = AF_SYSTEM;
    addr.sc_len = sizeof addr;
    addr.ss_sysaddr = AF_SYS_CONTROL;
    addr.sc_id = control.ctl_id;
    addr.sc_unit = 0;
    if (connect(fd,(const struct sockaddr *)&addr,sizeof addr)) goto error;
    socklen_t size = IFNAMSIZ;
    memset(name, 0, capacity);
    if (getsockopt(fd, SYSPROTO_CONTROL, UTUN_OPT_IFNAME,name,&size)) goto error;
    name[IFNAMSIZ-1] = '\0';
    if (strncmp(name,"utun",4) || !name[4] || strspn(name+4,"0123456789") != strlen(name+4)) goto error;
    int flags = fcntl(fd, F_GETFL);
    if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) < 0) goto error;
    return fd;
error:
    close(fd);
    return -1;
}

int cv_owns_ipv4(const char *name, uint32_t address) {
    struct ifaddrs *list = NULL;
    if (!name || getifaddrs(&list)) return 0;
    int found = 0;
    for (struct ifaddrs *a = list; a; a = a->ifa_next) {
        if (a->ifa_addr && a->ifa_addr->sa_family == AF_INET && (a->ifa_flags & IFF_UP)
            && !strcmp(name,a->ifa_name)
            && ntohl(((const struct sockaddr_in *)a->ifa_addr)->sin_addr.s_addr) == address) {
            found = 1;
            break;
        }
    }
    freeifaddrs(list);
    return found;
}

// The bytes of an IPv4 address in the table. A mask is cut short after its last byte that is not zero.
static uint32_t table_address(const unsigned char *at) {
    uint32_t value = 0;
    for (int i = 0; i < 4; i++) value = value << 8 | (4 + i < at[0] ? at[4 + i] : 0);
    return value;
}

static int find_route(const char *table, size_t size, uint32_t network, int prefix, unsigned index) {
    const uint32_t wanted = prefix ? ~(uint32_t)0 << (32 - prefix) : 0;
    for (size_t at = 0; at < size;) {
        struct rt_msghdr head;
        if (size - at < sizeof head) return -1;
        memcpy(&head, table + at, sizeof head);
        if (head.rtm_msglen < sizeof head || head.rtm_msglen > size - at) return -1;
        const unsigned char *next = (const unsigned char *)table + at + sizeof head;
        const unsigned char *end = (const unsigned char *)table + at + head.rtm_msglen;
        at += head.rtm_msglen;
        if (head.rtm_index != index || !(head.rtm_addrs & RTA_DST)) continue;
        const unsigned char *parts[3] = {0};
        for (int kind = 0; kind < 3; kind++) {
            if (!(head.rtm_addrs & (1 << kind))) continue;
            if (next >= end || *next > end - next) return -1;
            parts[kind] = next;
            next += *next ? (*next + 3) & ~3 : 4;
        }
        if (parts[0][0] < 2 || parts[0][1] != AF_INET || table_address(parts[0]) != network) continue;
        uint32_t mask = head.rtm_flags & RTF_HOST ? ~(uint32_t)0 : parts[2] ? table_address(parts[2]) : 0;
        if (mask == wanted) return 1;
    }
    return 0;
}

int cv_has_route(uint32_t network, int prefix, const char *name) {
    unsigned index = name ? if_nametoindex(name) : 0;
    if (!index || prefix < 0 || prefix > 32) return -1;
    int query[] = {CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_DUMP, 0};
    // The table can grow between the two calls.
    for (int attempt = 0; attempt < 4; attempt++) {
        size_t size = 0;
        if (sysctl(query, 6, NULL, &size, NULL, 0)) return -1;
        size += 16384;
        char *table = malloc(size);
        if (!table) return -1;
        int failed = sysctl(query, 6, table, &size, NULL, 0);
        int reason = errno;
        int found = failed ? -1 : find_route(table, size, network, prefix, index);
        free(table);
        if (!failed) return found;
        if (reason != ENOMEM) return -1;
    }
    return -1;
}

// Only a file descriptor passes from the network helper to the login process.
// The helper never receives web credentials or handles VPN traffic.
union transfer {
    struct cmsghdr alignment;
    unsigned char bytes[CMSG_SPACE(sizeof(int))];
};

int cv_pass_interface(int channel,int device) {
    if (device < 0) return -1;
    unsigned char ready = 'C';
    struct iovec iov = {.iov_base=&ready,.iov_len=1};
    union transfer ancillary = {0};
    struct msghdr msg = {.msg_iov=&iov,.msg_iovlen=1,.msg_control=ancillary.bytes,
                          .msg_controllen=sizeof ancillary.bytes};
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (!c) return -1;
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof device);
    memcpy(CMSG_DATA(c), &device, sizeof device);
    return sendmsg(channel, &msg, 0) == 1 ? 0 : -1;
}

int cv_take_interface(int channel) {
    unsigned char state = 0;
    struct iovec iov = {.iov_base=&state,.iov_len=1};
    union transfer ancillary = {0};
    struct msghdr msg = {.msg_iov=&iov,.msg_iovlen=1,.msg_control=ancillary.bytes,
                          .msg_controllen=sizeof ancillary.bytes};
    if (recvmsg(channel, &msg, 0) != 1) return -1;
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (!c || c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS || c->cmsg_len != CMSG_LEN(sizeof(int)))
        return -1;
    int fd = -1;
    memcpy(&fd,CMSG_DATA(c),sizeof fd);
    int type;
    socklen_t len = sizeof type;
    if (state != 'C' || (msg.msg_flags & MSG_CTRUNC) || getsockopt(fd, SOL_SOCKET, SO_TYPE, &type, &len)
        || type != SOCK_DGRAM || fcntl(fd,F_SETFD,FD_CLOEXEC) < 0) {
        if (fd >= 0) close(fd);
        return -1;
    }
    return fd;
}
