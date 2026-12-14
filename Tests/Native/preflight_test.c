// Use the actual diagnostic handler with synthetic library events. No sockets to a gateway.
#define main che_vpn_tunnel_entry_for_tests
#include "../../Native/Tunnel.c"
#undef main

#include <assert.h>

static void verify_success_requires_the_library_event(void) {
    int p[2];
    assert(pipe(p) == 0);
    struct session s = {.command = p[1], .preparing = true};
    progress(&s, PRG_INFO, "Connected to HTTPS on %s with ciphersuite %s\n", "example.invalid", "TLS");
    progress(&s, PRG_INFO, "Got HTTP response: %s\n", "HTTP/1.1 101 switching protocols");
    // A server-provided message, even one resembling a success line, is never a positive result.
    progress(&s, PRG_INFO, "%s", "IF-T/TLS version from server: %d\n");
    assert(preparation_result(&s, 0) != 'K');
    assert(!s.version_accepted);
    progress(&s, PRG_TRACE, "IF-T/TLS version from server: %d\n", 1);
    assert(s.version_accepted && preparation_result(&s, -EINTR) == 'K');
    unsigned char stop = 0;
    assert(read(p[0], &stop, 1) == 1 && stop == OC_CMD_CANCEL);
    assert(no_extra_forms(&s, NULL) == OC_FORM_RESULT_CANCELLED);
    // A trust or policy failure must dominate even a positive negotiation.
    progress(&s, PRG_ERR, "Pulse server requested Host Checker; not yet supported\n");
    assert(preparation_result(&s, -EINVAL) == 'H');
    assert(reject_bad_cert(&s, "fixture") != 0);
    assert(preparation_result(&s, -EINVAL) == 'E');
    close(p[0]);
    close(p[1]);
}

static void verify_failure_does_not_require_a_sign_in(void) {
    struct session s = {.command = -1, .preparing = true};
    progress(&s, PRG_ERR, "Unexpected response to IF-T/TLS version negotiation:\n");
    assert(preparation_result(&s, -EINVAL) == 'P');
    progress(&s, PRG_ERR, "Unexpected %d result from server\n", 403);
    assert(preparation_result(&s, -EPERM) == 'B');
    s.hint = 0;
    progress(&s, PRG_INFO, "Failed to connect to host %s\n", "example.invalid");
    assert(preparation_result(&s, -ECONNREFUSED) == 'F');
    s.hint = 0;
    assert(preparation_result(&s, -EINVAL) != 'K');
    assert(preparation_result(&s, -EPERM) != 'K');
    assert(preparation_result(&s, 0) == 'U');
}

static void verify_standalone_check_never_answers_a_form(void) {
    struct session s = {.channel = -1, .command = -1};
    assert(!new_vpn(&s));
    assert(!openconnect_set_protocol(s.vpn, "pulse"));
    assert(!openconnect_parse_url(s.vpn, "https://vpn.example.org/"));
    assert(!openconnect_set_urlpath(s.vpn, "staff"));
    assert(!strcmp(openconnect_get_protocol(s.vpn), "pulse"));
    assert(!strcmp(openconnect_get_urlpath(s.vpn), "staff"));
    assert(openconnect_get_cookie(s.vpn) == NULL);
    assert(no_extra_forms(&s, NULL) == OC_FORM_RESULT_CANCELLED);
    openconnect_vpninfo_free(s.vpn);
}

int main(void) {
    verify_success_requires_the_library_event();
    verify_failure_does_not_require_a_sign_in();
    verify_standalone_check_never_answers_a_form();
    puts("Native preflight events and early cancellation OK");
    return 0;
}
