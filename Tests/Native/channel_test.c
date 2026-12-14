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
    assert(cv_valid_path("/login/group-path_123"));
    assert(!cv_valid_path("https://other.example.org/"));
    assert(!cv_valid_path("/login?code=123"));
    assert(!cv_valid_path("/test\n\radditional"));
    assert(!cv_valid_path("//other.example.org"));
    assert(!cv_valid_path("/../other"));
    int pair[2], fake[2];
    assert(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
    assert(socketpair(AF_UNIX, SOCK_DGRAM, 0, fake) == 0);
    assert(cv_pass_interface(pair[0], fake[0]) == 0);
    int device = cv_take_interface(pair[1]);
    assert(device >= 0 && device != fake[0]);
    close(fake[0]);
    char b = 0;
    assert(send(device, "x", 1, 0) == 1);
    assert(recv(fake[1], &b, 1, 0) == 1 && b == 'x');
    close(device);
    close(fake[1]);
    assert(send(pair[0], "N", 1, 0) == 1 && cv_take_interface(pair[1]) == -1);
    close(pair[0]);
    close(pair[1]);
    assert(cv_owns_ipv4("lo0",0x7f000001));
    assert(!cv_owns_ipv4("doesNotExist",0x0a000001));
    char name[32];
    assert(geteuid() != 0 && cv_open_utun(name,sizeof name)<0);
    verify_channel(argv[0]);
    puts("Local channel, descriptor transfer, and network safety OK");
    return 0;
}
