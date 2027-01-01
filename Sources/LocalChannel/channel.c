#include "LocalChannel.h"
#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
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
#include <sys/sysctl.h>
#include <unistd.h>

static int setup_fd(int fd) {
    int one = 1;
    if (fd >= 0 && (fcntl(fd, F_SETFD, FD_CLOEXEC) < 0 ||
                    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one) < 0)) {
        close(fd);
        return -1;
    }
    return fd;
}

int cv_pair(int ends[2]) {
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds)) return -1;
    ends[0] = setup_fd(fds[0]);
    ends[1] = setup_fd(fds[1]);
    if (ends[0] >= 0 && ends[1] >= 0) return 0;
    for (int i = 0; i < 2; i++) if (ends[i] >= 0) close(ends[i]);
    return -1;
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

// Whether an address or a mask in the table has these bytes. Both are cut short after the last byte that is not zero.
static int table_has(const unsigned char *at, int family, const unsigned char *wanted) {
    const int start = family == AF_INET ? 4 : 8, width = family == AF_INET ? 4 : 16;
    for (int i = 0; i < width; i++) {
        if ((at && start + i < at[0] ? at[start + i] : 0) != wanted[i]) return 0;
    }
    return 1;
}

static int find_route(const char *table, size_t size, int family, const unsigned char *network, int prefix,
                      unsigned index) {
    const int bits = family == AF_INET ? 32 : 128;
    unsigned char mask[16] = {0};
    for (int i = 0; i < prefix; i++) mask[i / 8] |= 0x80 >> i % 8;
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
        if (parts[0][0] < 2 || parts[0][1] != family || !table_has(parts[0], family, network)) continue;
        if (head.rtm_flags & RTF_HOST ? prefix == bits : table_has(parts[2], family, mask)) return 1;
    }
    return 0;
}

int cv_has_route(int family, const unsigned char *network, int prefix, const char *name) {
    unsigned index = name ? if_nametoindex(name) : 0;
    if (!index || (family != AF_INET && family != AF_INET6)) return -1;
    if (!network || prefix < 0 || prefix > (family == AF_INET ? 32 : 128)) return -1;
    int query[] = {CTL_NET, PF_ROUTE, 0, family, NET_RT_DUMP, 0};
    // The table can grow between the two calls.
    for (int attempt = 0; attempt < 4; attempt++) {
        size_t size = 0;
        if (sysctl(query, 6, NULL, &size, NULL, 0)) return -1;
        size += 16384;
        char *table = malloc(size);
        if (!table) return -1;
        int failed = sysctl(query, 6, table, &size, NULL, 0);
        int reason = errno;
        int found = failed ? -1 : find_route(table, size, family, network, prefix, index);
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
