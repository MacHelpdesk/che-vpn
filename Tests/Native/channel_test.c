#include "LocalChannel.h"
#include <assert.h>
#include <errno.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

static void verify_channel(const char *program) {
    char path[108] = {0}, text[500] = {0};
    int listener = cv_listen(path, sizeof path);
    assert(listener >= 0);
    struct stat info;
    assert(lstat(path, &info) == 0 && S_ISSOCK(info.st_mode) && (info.st_mode & 077) == 0);
    int bad = cv_dial(path, getuid(), getpid() + 1);
    assert(bad == -1);
    int fd = cv_accept(listener, getuid(), program, 150);
    if (fd >= 0) close(fd);
    int client = cv_dial(path, getuid(), getpid());
    assert(client >= 0);
    int server = cv_accept(listener, getuid(), program, 1000);
    assert(server >= 0);
    assert(cv_send_frame(client, "demo", 4) == 0);
    assert(cv_receive_frame(server, text, sizeof text) == 4 && strcmp(text, "demo") == 0);
    assert(cv_send_frame(client, "a\0b", 3) == 0);
    assert(cv_receive_frame(server, text, sizeof text) == -1);
    assert(cv_send_frame(client, text, 0) == -1);
    assert(cv_send_frame(client, "large", 5) == 0);
    assert(cv_receive_frame(server, text, 3) == -1);
    close(client);
    close(server);
    client = cv_dial(path, getuid(), getpid());
    assert(client >= 0);
    assert(cv_accept(listener, getuid(), "/bin/sh", 1000) == -1);
    close(client);
    client = cv_dial(path, getuid(), getpid());
    assert(client >= 0);
    assert(cv_accept(listener, getuid()+1, program, 1000) == -1);
    close(client);
    cv_dispose(listener, path);
    assert(access(path, F_OK) == -1);
}

int main(int argc, char **argv) {
    assert(argc == 1);
    assert(cv_valid_origin("https://vpn.example.org/"));
    assert(cv_valid_origin("https://vpn.example.org:8443/"));
    assert(!cv_valid_origin("http://vpn.example.org/"));
    assert(!cv_valid_origin("https://example.org:0/"));
    assert(!cv_valid_origin("https://example.org:99999/"));
    assert(!cv_valid_origin("https://user@vpn.example.org/"));
    assert(!cv_valid_origin("https://example.net/anything"));
    assert(!cv_valid_origin("https://evil.test/;data"));
    assert(!cv_valid_origin("https://vpn.exa\nmple.org/"));
    assert(cv_valid_grant("DSID=local_demo-1.0"));
    assert(!cv_valid_grant("DSID="));
    assert(!cv_valid_grant("DSID=a;field=other"));
    assert(!cv_valid_grant("DSID=a\n"));
    assert(!cv_valid_grant("other=a"));
    assert(cv_mode("che-vpn/2/auto") == 0);
    assert(cv_mode("che-vpn/2/pulse") == 1);
    assert(cv_mode("che-vpn/1/pulse") == -1);
    assert(cv_mode("che-vpn/2/other") == -1);
    assert(cv_http_failure(403) == 'B');
    assert(cv_failure(0,-EPERM) == 'I');
    assert(cv_failure('B',-EPERM) == 'B');
    assert(cv_failure('J',-EINVAL) == 'J');
    assert(cv_failure(0,-ECONNRESET) == 'F');
    assert(cv_http_failure(401) == 'L');
    assert(cv_http_failure(302) == 'G');
    assert(cv_http_failure(500) == 'T');
    assert(cv_http_failure(404) == 'U');
    assert(cv_valid_path("/login/group-path_123"));
    assert(!cv_valid_path("https://other.example.org/"));
    assert(!cv_valid_path("/login?code=123"));
    assert(!cv_valid_path("/test\n\radditional"));
    assert(!cv_valid_path("//other.example.org"));
    assert(!cv_valid_path("/../other"));
    assert(cv_next_protocol('V', 0) == 1);
    assert(cv_next_protocol('V', 1) == 0);
    for (const char *p="GALTHENUMF"; *p; p++) assert(!cv_next_protocol(*p, 0));
    verify_channel(argv[0]);
    puts("Local channel and request validation OK");
    return 0;
}
