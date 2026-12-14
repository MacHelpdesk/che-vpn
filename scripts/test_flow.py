"""Run a real stdio MCP session with a temporary profile and two offline boundary fixtures."""
import json
import os
from pathlib import Path
import select
import shutil
import subprocess
import sys
import tempfile
import time

source = Path(sys.argv[1]).resolve(strict=True)
with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    env = dict(os.environ, HOME=temporary, CFFIXED_USER_HOME=temporary)
    support = root / "Library/Application Support"
    support.mkdir(parents=True)
    cli = root / "che-vpn"
    shutil.copy2(source, cli)

    def command(*args, input_text=None):
        return subprocess.check_output([cli, *args], input=input_text, env=env, text=True, timeout=8).strip()

    # Do not add any data until the actual process has demonstrated that its storage is isolated.
    empty = json.loads(command("list"))
    if empty["profiles"] or not (support / "che-vpn/control.lock").is_file():
        raise SystemExit("Unable to isolate the test user's settings")
    profile = command("add", input_text="https://vpn.example.invalid:8443/staff-login\n")
    assert command("protocol", profile, "pulse") == "pulse"
    assert command("preference", profile) == "ask"

    # A local stand-in deliberately has no networking code or ability to start a tunnel.
    helper = root / "che-vpn-tunnel"
    helper.write_text("""#!/bin/sh
set -eu
test "$#" = 1 && test "$1" = "--prepare-pulse"
IFS= read -r origin && IFS= read -r path
test "$origin" = "https://vpn.example.invalid:8443/"
test "$path" = "/staff-login"
if IFS= read -r extra; then exit 1; fi
cd "$(dirname "$0")"
echo check >>events
printf 'che-vpn/check/1 %s\\n' "$(cat signal)"
""")
    helper.chmod(0o700)
    login = root / "che-vpn-login"
    login.write_text("""#!/bin/sh
test "$#" = 2 && test "$1" = "--session" || exit 1
cd "$(dirname "$0")"
echo login >>events
""")
    login.chmod(0o700)
    signal = root / "signal"
    events = root / "events"
    signal.write_text("P")
    with subprocess.Popen([cli, "serve"], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True, bufsize=1) as server:
        def send(method, params, number=None):
            message = {"jsonrpc":"2.0", "method":method, "params":params}
            if number is not None:
                message["id"] = number
            server.stdin.write(json.dumps(message)+"\n")
            server.stdin.flush()
            if number is None:
                return
            assert select.select([server.stdout], [], [], 8)[0], "MCP timeout"
            raw = server.stdout.readline()
            assert ".invalid" not in raw and "staff-login" not in raw
            result = json.loads(raw)
            assert result["id"] == number
            return result["result"]

        def invoke(name, number):
            result = send("tools/call", {"name":name, "arguments":{"profile_id":profile}}, number)
            assert json.loads(result["content"][0]["text"]) == result["structuredContent"]
            return result["structuredContent"]

        try:
            info = send("initialize", {"protocolVersion":"2025-11-25", "capabilities":{},
                                       "clientInfo":{"name":"offline-test","version":"1"}}, 1)
            send("notifications/initialized", {})
            assert info["serverInfo"]["name"] == "che-vpn"
            denied = invoke("vpn_check", 2)
            assert denied["code"] == "pulse_check_failed"
            assert denied["check"]["failure"] == "pulseNegotiation"
            assert invoke("vpn_status", 3)["code"] == "disconnected"
            blocked = invoke("vpn_connect", 4)
            assert blocked["error"] and blocked["code"] == "failed"
            assert blocked["profiles"][0]["phase"] == "checking_pulse"
            assert blocked["profiles"][0]["next_action"] == "check_compatibility"
            assert invoke("vpn_connect", 5)["code"] == "retry_required"
            assert events.read_text().splitlines() == ["check","check"]
            assert command("preference", profile) == "ask"
            signal.write_text("K")
            assert invoke("vpn_check", 6)["code"] == "pulse_check_passed"
            assert invoke("vpn_status", 7)["code"] == "failed"  # prior failure remains intact
            assert events.read_text().splitlines() == ["check"]*3
            requested = invoke("vpn_reconnect", 8)
            assert requested["code"] == "requested"
            assert requested["profiles"][0]["phase"] == "opening_login"
            # Process.run() returns as soon as the child has launched, before its first write.
            until = time.monotonic() + 2
            while "login" not in events.read_text() and time.monotonic() < until:
                time.sleep(0.02)
            assert events.read_text().splitlines() == ["check"]*4 + ["login"], events.read_text()
            assert invoke("vpn_reconnect", 9)["code"] == "in_progress"
            assert invoke("vpn_check", 10)["code"] == "busy"
            assert invoke("vpn_disconnect", 11)["profiles"][0]["state"] == "disconnected"
            assert invoke("vpn_status", 12)["code"] == "disconnected"
            server.stdin.close()
            assert server.wait(timeout=8) == 0
            assert events.read_text().splitlines() == ["check"]*4 + ["login"]
            print("Offline stdio flow OK: rejected, checked, launched once, cancelled")
        finally:
            if server.poll() is None:
                server.kill()
