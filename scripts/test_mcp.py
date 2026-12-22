"""Read-only stdio/CLI smoke test. Never requests a valid VPN connection."""
import json
import select
import subprocess
import sys
from pathlib import Path

binary = str(Path(sys.argv[1]).resolve())
with subprocess.Popen([binary, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                      stderr=subprocess.PIPE, text=True, bufsize=1) as proc:
    def send(method, params, n=None):
        msg = {"jsonrpc": "2.0", "method": method, "params": params}
        if n is not None:
            msg["id"] = n
        proc.stdin.write(json.dumps(msg) + "\n")
        proc.stdin.flush()
        if n is not None:
            assert select.select([proc.stdout], [], [], 8)[0], "MCP response timeout"
            line = proc.stdout.readline()
            assert line, "server did not respond"
            reply = json.loads(line)
            assert reply["id"] == n and "result" in reply
            return reply["result"]

    try:
        info = send("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                   "clientInfo": {"name": "che-vpn-test", "version": "1.0"}}, 1)
        assert info["serverInfo"]["name"] == "che-vpn"
        send("notifications/initialized", {})
        tools = send("tools/list", {}, 2)["tools"]
        names = {x["name"] for x in tools}
        assert names == {"vpn_list", "vpn_keychain_status", "vpn_keychain_setup", "vpn_check", "vpn_connect", "vpn_reconnect", "vpn_status", "vpn_wait", "vpn_disconnect",
                         "vpn_add", "vpn_remove", "vpn_forget", "vpn_remember", "vpn_preference", "vpn_protocol", "vpn_rename",
                         "vpn_borrow", "vpn_return", "vpn_others"}
        assert len(tools) == 19, len(tools)
        # spec-example: mcp-tools / tools and their arguments
        # This test runs against the real settings of this machine: never call vpn_add or a tool that changes anything.
        extra = {"vpn_list": set(), "vpn_others": set(), "vpn_add": set(), "vpn_protocol": {"profile_id", "mode"},
                 "vpn_rename": {"profile_id", "name"}, "vpn_return": {"borrow_id"},
                 "vpn_wait": {"profile_id", "target", "timeout_seconds", "borrow_id"}}
        for tool in tools:
            schema = tool["inputSchema"]
            assert not schema["additionalProperties"]
            expected = extra.get(tool["name"], {"profile_id"})
            assert set(schema["properties"]) == expected, tool["name"]
            required = expected if tool["name"] in {"vpn_rename", "vpn_return"} else expected & {"profile_id"}
            assert set(schema["required"]) == required, tool["name"]
            if tool["name"] == "vpn_check":
                assert tool["annotations"]["openWorldHint"] and not tool["annotations"]["destructiveHint"]
            assert tool["annotations"]["readOnlyHint"] == (tool["name"] in {"vpn_status", "vpn_list", "vpn_wait", "vpn_keychain_status", "vpn_preference", "vpn_others"})
        response = send("tools/call", {"name": "vpn_list", "arguments": {}}, 3)
        payload = response["structuredContent"]
        assert json.loads(response["content"][0]["text"]) == payload
        assert payload["code"] == "profiles" and not payload["error"]
        for profile in payload["profiles"]:
            assert set(profile) <= {"id", "slot", "state", "failure", "phase", "transport", "next_action", "gateway_error_type", "ended_by", "name",
                                    "borrows", "closes_on_return"}
            assert profile["transport"] in {"pulse", "auto"} and profile["phase"] and profile["next_action"]
            assert len(profile["id"]) == 20 and profile["id"].startswith("vpn_")
        failure = send("tools/call", {"name": "vpn_connect", "arguments": {
            "password": "MUST_NOT_ECHO", "profile_id": "invalid"}}, 4)
        assert failure["isError"] and "MUST_NOT_ECHO" not in str(failure)
        assert failure["structuredContent"]["code"] == "invalidArguments"
        if payload["profiles"]:
            arg = {"profile_id": payload["profiles"][0]["id"]}
            status = send("tools/call", {"name": "vpn_status", "arguments": arg}, 5)
            assert status["structuredContent"]["profiles"][0]["id"] == arg["profile_id"]
        proc.stdin.close()
        assert proc.wait(timeout=8) == 0
        assert "MUST_NOT_ECHO" not in proc.stderr.read()
        print("stdio OK", info["protocolVersion"], len(names), "tools,", len(payload["profiles"]), "profiles")
    finally:
        if proc.poll() is None:
            proc.kill()

listed = subprocess.check_output([binary, "list"], timeout=8, text=True)
assert json.loads(listed)["code"] == "profiles"
assert "https://" not in listed
invalid = subprocess.run([binary, "connect", "MUST_NOT_ECHO"], timeout=8, capture_output=True, text=True)
assert invalid.returncode and "MUST_NOT_ECHO" not in (invalid.stdout + invalid.stderr)
print("CLI OK")
