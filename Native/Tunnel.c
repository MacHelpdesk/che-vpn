// One user-approved OpenConnect session. No CLI for URLs, credentials or shell commands.
#define __STDC_WANT_LIB_EXT1__ 1
#include "LocalChannel.h"
#include <CommonCrypto/CommonDigest.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <limits.h>
#include <net/if.h>
#include <openconnect.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

// Homebrew openconnect 9.21, vpnc-scripts revision ce9e961bd0f6b867e1c7c35f78f6fb973f6ff101.
// Validate bytes before copying them to a private directory. Do not execute a modified script.
#define SCRIPT_DIGEST "f0c4d936a382f07711263242699b5e2d85d1ace37136bb78785d352997c17742"
struct route_script {
    char dir[64], file[96];
};

static void discard_script(struct route_script *s) {
    if (*s->file) unlink(s->file);
    if (*s->dir) rmdir(s->dir);
}

static int prepare_script(struct route_script *out) {
    unsigned char source[65536], digest[CC_SHA256_DIGEST_LENGTH];
    char hex[sizeof(digest)*2+1];
    int fd = open(VPNC_SCRIPT, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return -1;
    struct stat st;
    int ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size > 0 &&
        st.st_size < (off_t)sizeof(source) && read(fd, source, sizeof source) == st.st_size;
    close(fd);
    if (!ok) return -1;
    CC_SHA256(source, (CC_LONG)st.st_size, digest);
    for (size_t i=0; i<sizeof digest; i++) snprintf(hex+i*2, 3, "%02x", digest[i]);
    if (strcmp(hex, SCRIPT_DIGEST)) return -1;
    if (!out) return 0;
    char pattern[] = "/private/tmp/che-vpn-route.XXXXXXXXXXXX";
    if (!mkdtemp(pattern)) return -1;
    strlcpy(out->dir, pattern, sizeof out->dir);
    snprintf(out->file, sizeof out->file, "%s/vpnc-script", out->dir);
    fd = open(out->file, O_WRONLY | O_EXCL | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0700);
    if (fd < 0) return -1;
    ok = write(fd, source, (size_t)st.st_size) == st.st_size;
    close(fd);
    return ok ? 0 : -1;
}

struct session {
    struct openconnect_info *vpn;
    int channel, command;
    bool tls_error, online, recovering;
    bool preparing, version_accepted;
    char hint;
    atomic_bool stopped;
};

static void notify(struct session *s, char state) {
    // Fixed one-byte status codes. Never pass a server string, address or diagnostic to the parent.
    (void)send(s->channel, &state, 1, 0);
}

static int reject_bad_cert(void *opaque, const char *reason) {
    (void)reason;
    ((struct session *)opaque)->tls_error = true;
    return -1;
}

static int no_extra_forms(void *opaque, struct oc_auth_form *form) {
    (void)opaque;
    (void)form;
    return OC_FORM_RESULT_CANCELLED;
}

static void cancel(struct session *s);

static void progress(void *opaque, int level, const char *format, ...) {
    (void)level;
    struct session *s = opaque;
    if (!format) return;
    // This literal is emitted *after* libopenconnect validates the version response.
    // Never render trace arguments. Cancel this credential-free session before any form can be answered.
    if (s->preparing && !strcmp(format, "IF-T/TLS version from server: %d\n")) {
        s->version_accepted = true;
        cancel(s);
        return;
    }
    // Interpret only libopenconnect's fixed diagnostics. Never format or save arbitrary server data.
    if (!strcmp(format, "Unexpected %d result from server\n")) {
        va_list args;
        va_start(args, format);
        s->hint = cv_http_failure(va_arg(args, int));
        va_end(args);
    } else if (strstr(format, "server has disabled support for")) s->hint = 'V';
    else if (strstr(format, "requested Host Checker")) s->hint = 'H';
    else if (strstr(format, "cookie not accepted") || strstr(format, "Cookie is no longer valid")) s->hint = 'L';
    else if (strstr(format, "IF-T/TLS version negotiation")) s->hint = 'P';
    else if (strstr(format, "Failed to connect") || strstr(format, "Failed to resolve") ||
             strstr(format, "Error reading HTTP response") || strstr(format, "SSL connection failure")) s->hint = 'F';
    else if (strstr(format, "KMP") && level == PRG_ERR) s->hint = 'M';
    else if (strstr(format, "Server response to hostname packet is error")) s->hint = 'J';
    if (s->online && !s->recovering &&
        (strstr(format, "sleep %ds, remaining timeout") || strstr(format, "SSL negotiation with") ||
         strstr(format, "Attempting to connect to"))) {
        s->recovering = true;
        notify(s, 'R');
    }
}

static bool interface_ready(struct openconnect_info *vpn) {
    const char *name = openconnect_get_ifname(vpn);
    const struct oc_ip_info *ip = NULL;
    if (!name || !*name || openconnect_get_ip_info(vpn, &ip, NULL, NULL) || !ip) return false;
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list)) return false;
    bool found = false;
    for (struct ifaddrs *a = list; a && !found; a = a->ifa_next) {
        if (!a->ifa_addr || !(a->ifa_flags & IFF_UP) || strcmp(a->ifa_name, name)) continue;
        if (a->ifa_addr->sa_family == AF_INET && ip->addr) {
            struct in_addr addr;
            found = inet_pton(AF_INET, ip->addr, &addr) == 1 &&
                addr.s_addr == ((struct sockaddr_in *)a->ifa_addr)->sin_addr.s_addr;
        } else if (a->ifa_addr->sa_family == AF_INET6 && ip->addr6) {
            struct in6_addr addr;
            found = inet_pton(AF_INET6, ip->addr6, &addr) == 1 &&
                IN6_ARE_ADDR_EQUAL(&addr, &((struct sockaddr_in6 *)a->ifa_addr)->sin6_addr);
        }
    }
    freeifaddrs(list);
    return found;
}

static void cancel(struct session *s) {
    const unsigned char command = OC_CMD_CANCEL;
    (void)write(s->command, &command, 1);
}

static void resumed(void *opaque) {
    struct session *s = opaque;
    if (!interface_ready(s->vpn)) {
        notify(s, 'N');
        cancel(s);
        return;
    }
    s->recovering = false;
    s->hint = 0;
    notify(s, 'C');
}

static void *listen_for_stop(void *opaque) {
    struct session *s = opaque;
    struct pollfd peer = {.fd = s->channel, .events = POLLIN};
    // The caller sends one 'x' or closes its end. Nothing else can be requested.
    while (poll(&peer, 1, -1) < 0 && errno == EINTR) {}
    atomic_store(&s->stopped, true);
    cancel(s);
    return NULL;
}

static int new_vpn(struct session *s) {
    if (openconnect_init_ssl()) return -1;
    s->vpn = openconnect_vpninfo_new("che-vpn", reject_bad_cert, NULL, no_extra_forms, progress, s);
    if (!s->vpn || openconnect_set_protocol(s->vpn, "nc")) return -1;
    openconnect_set_loglevel(s->vpn, PRG_INFO);
    openconnect_set_reconnected_handler(s->vpn, resumed);
    s->command = openconnect_setup_cmd_pipe(s->vpn);
    return s->command < 0 ? -1 : 0;
}

// The preliminary process receives two non-secret fields over a pipe. It cannot
// configure routes, accept a grant, or ask for input. Only a positive version
// event from the installed library is sufficient to proceed.
static bool read_endpoint(FILE *input, char **origin, char **path, char *buf, size_t cap) {
    size_t n = fread(buf, 1, cap, input);
    if (!n || n >= cap || ferror(input) || buf[n - 1] != '\n' || memchr(buf, 0, n)) return false;
    buf[n - 1] = 0;
    char *newline = strchr(buf, '\n');
    if (!newline) return false;
    *newline = 0;
    *origin = buf;
    *path = newline + 1;
    return cv_valid_origin(*origin) && cv_valid_path(*path);
}

static char preparation_result(const struct session *s, int result) {
    if (s->tls_error) return 'E';
    if (s->hint == 'P' || s->hint == 'H' || s->hint == 'B' || s->hint == 'L') return s->hint;
    if (s->version_accepted) return 'K';
    if (!result) return 'U';
    return cv_failure(s->hint, result);
}

static int prepare_pulse(struct session *s) {
    if (!getuid() || getuid() != geteuid() || isatty(STDIN_FILENO)) return 64;
    char buf[2400], *origin, *path;
    alarm(15);
    if (!read_endpoint(stdin, &origin, &path, buf, sizeof buf)) return 64;
    if (new_vpn(s) || openconnect_set_protocol(s->vpn, "pulse") ||
        openconnect_parse_url(s->vpn, origin) || openconnect_set_urlpath(s->vpn, path+1)) {
        if (s->vpn) openconnect_vpninfo_free(s->vpn);
        return 70;
    }
    s->preparing = true;
    // No HTTP dumps, cookie, user name, certificate, custom agent or form submission.
    // All diagnostics go to progress(), which only inspects constant format strings.
    openconnect_set_loglevel(s->vpn, PRG_TRACE);
    int result = openconnect_obtain_cookie(s->vpn);
    char code = preparation_result(s, result);
    openconnect_vpninfo_free(s->vpn);
    alarm(0);
    printf("che-vpn/check/1 %c\n", code);
    return 0;
}

static char run(struct session *s, struct route_script *script) {
    char header[32] = {0}, origin[300] = {0}, path[2049] = {0}, grant[2054] = {0};
    struct timeval timeout = {.tv_sec = 15};
    if (setsockopt(s->channel, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout)) return 'F';
    if (cv_receive_frame(s->channel, header, sizeof header) <= 0) return 'F';
    int pulse = cv_mode(header);
    if (pulse < 0) return 'F';
    int valid = cv_receive_frame(s->channel, origin, sizeof origin) > 0 && cv_valid_origin(origin) &&
        cv_receive_frame(s->channel, path, sizeof path) > 0 && cv_valid_path(path) &&
        cv_receive_frame(s->channel, grant, sizeof grant) > 0 && cv_valid_grant(grant) &&
        !openconnect_parse_url(s->vpn, origin) &&
        (!pulse || (!openconnect_set_protocol(s->vpn, "pulse") && !openconnect_set_urlpath(s->vpn, path+1))) &&
        !openconnect_set_cookie(s->vpn, pulse ? grant+5 : grant);
    pthread_t stop;
    if (!valid || pthread_create(&stop, NULL, listen_for_stop, s)) {
        memset_s(grant, sizeof grant, 0, sizeof grant);
        return 'F';
    }
    char state = 'T';
    int result = openconnect_make_cstp_connection(s->vpn);
    if (result && cv_next_protocol(s->hint, pulse) && !s->tls_error && !atomic_load(&s->stopped)) {
        // This server explicitly offers Pulse instead of legacy oNCP. Use the original
        // same-origin login path and the current web login, never another identity.
        s->hint = 0;
        openconnect_reset_ssl(s->vpn);
        if (openconnect_set_protocol(s->vpn, "pulse") ||
            openconnect_set_urlpath(s->vpn, path+1) ||
            openconnect_set_cookie(s->vpn, grant+5)) {
            state = 'U';
            goto done;
        }
        result = openconnect_make_cstp_connection(s->vpn);
    }
    memset_s(grant, sizeof grant, 0, sizeof grant);
    if (result) {
        state = cv_failure(s->hint, result);
        goto done;
    }
    s->hint = 0;
    if (atomic_load(&s->stopped)) goto done;
    state = 'N';
    if (openconnect_setup_tun_device(s->vpn, script->file, NULL)) goto done;
    if (interface_ready(s->vpn) && !atomic_load(&s->stopped)) {
        s->online = true;
        notify(s, 'C');
        state = 'F';
        // Transport recovery reuses the authenticated session. It never resubmits credentials.
        (void)openconnect_setup_dtls(s->vpn, 60);
    } else {
        cancel(s);
    }
    (void)openconnect_mainloop(s->vpn, 300, 5);
done:
    memset_s(grant, sizeof grant, 0, sizeof grant);
    if (s->hint == 'L') state = 'L';
    if (atomic_load(&s->stopped)) state = 'D';
    else if (s->tls_error) state = 'E';
    shutdown(s->channel, SHUT_RD);
    pthread_join(stop, NULL);
    return state;
}

static long positive_number(const char *text) {
    char *tail = NULL;
    errno = 0;
    long n = strtol(text, &tail, 10);
    return !errno && tail != text && !*tail && n > 0 && n <= INT_MAX ? n : -1;
}

int main(int argc, char **argv) {
    struct session s = {.channel = -1, .command = -1};
    struct route_script route = {0};
    if (argc == 2 && !strcmp(argv[1], "--prepare-pulse")) return prepare_pulse(&s);
    if (argc == 2 && !strcmp(argv[1], "--check")) {
        int ok = !prepare_script(NULL) && !new_vpn(&s);
        if (s.vpn) openconnect_vpninfo_free(s.vpn);
        if (ok) puts("che-vpn/2");
        return ok ? 0 : 1;
    }
    if (argc != 4 || geteuid() != 0 || getuid() != 0) return 2;
    long uid = positive_number(argv[1]), pid = positive_number(argv[2]);
    if (uid < 1 || pid < 1) return 2;
    const struct rlimit no_core = {0, 0};
    if (setrlimit(RLIMIT_CORE, &no_core) || chdir("/")) return 2;
    umask(0077);
    signal(SIGPIPE, SIG_IGN);
    s.channel = cv_dial(argv[3], (uid_t)uid, (pid_t)pid);
    if (s.channel < 0) return 2;
    char result = 'N';
    if (!prepare_script(&route) && !new_vpn(&s)) result = run(&s, &route);
    if (s.vpn) openconnect_vpninfo_free(s.vpn);
    discard_script(&route);
    notify(&s, result);
    close(s.channel);
    return result == 'D' ? 0 : 1;
}
