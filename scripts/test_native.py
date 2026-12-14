"""Exercise the native IPC without admin rights, real credentials, or a network connection."""
from pathlib import Path
import tempfile
import subprocess

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as build:
    out = str(Path(build) / "channel-test")
    subprocess.run(["xcrun", "clang", "-Wall", "-Wextra", "-Werror", "-std=c11", "-D_DARWIN_C_SOURCE",
                    "-I", "Sources/LocalChannel/include", "Sources/LocalChannel/channel.c",
                    "Tests/Native/channel_test.c", "-o", out], cwd=root, check=True)
    subprocess.run([out], check=True, timeout=10)

    tunnel = root / ".build/debug/che-vpn-tunnel"
    check = subprocess.run([tunnel, "--check"], capture_output=True, timeout=8)
    assert check.returncode == 0 and check.stdout.strip() == b"che-vpn/3"
    invalid = subprocess.run([tunnel, "0", "0", "/tmp/no"], capture_output=True, timeout=8)
    assert invalid.returncode != 0 and not invalid.stdout
    for data in [b"", b"https://example.org/\n", b"https://guest@example.org/\n/\n",
                 b"https://example.org/\n/a?token=NO_ECHO\n", b"https://example.org/\n/\nEXTRA\n",
                 b"https://example.org/\n/\0extra\n", b"x"*4096]:
        denied = subprocess.run([tunnel, "--prepare-pulse"], input=data, capture_output=True, timeout=5)
        assert denied.returncode == 64 and not denied.stdout and not denied.stderr
    linked = subprocess.check_output(["otool","-L",tunnel],text=True).lower()
    assert "openconnect" not in linked and "gnutls" not in linked
    print("Native Swift tunnel guardrails OK")
