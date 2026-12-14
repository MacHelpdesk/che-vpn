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

    tunnel = str(Path(build) / "che-vpn-tunnel")
    subprocess.run(["/bin/sh", "scripts/build_tunnel.sh", tunnel], cwd=root, check=True)
    check = subprocess.run([tunnel, "--check"], capture_output=True, timeout=8)
    assert check.returncode == 0, "OpenConnect or vpnc-script validation failed"
    assert check.stdout.strip() == b"che-vpn/2", "native helper did not confirm its IPC version"
    invalid = subprocess.run([tunnel, "0", "0", "/tmp/no"], capture_output=True, timeout=8)
    assert invalid.returncode != 0 and not invalid.stdout
    print("Tunnel validation and offline OpenConnect initialization OK")

    for data in [b"", b"https://example.org/\n", b"https://guest@example.org/\n/\n",
                 b"https://example.org/\n/a?token=NO_ECHO\n", b"https://example.org/\n/\nEXTRA\n",
                 b"https://example.org/\n/\0extra\n", b"x"*4096]:
        denied = subprocess.run([tunnel, "--prepare-pulse"], input=data, capture_output=True, timeout=5)
        assert denied.returncode == 64 and not denied.stdout and not denied.stderr, "invalid input must be rejected before networking"
    print("Credential-free preflight input validation OK")

    import platform
    prefix = "/opt/homebrew" if platform.machine() == "arm64" else "/usr/local"
    library = Path(prefix) / "opt/openconnect"
    gate = str(Path(build) / "gate-test")
    subprocess.run(["xcrun", "clang", "-std=c11", "-D_DARWIN_C_SOURCE", "-Wall", "-Wextra", "-Werror",
                    "-I", "Sources/LocalChannel/include", "-I", library / "include",
                    '-DVPNC_SCRIPT="' + prefix + '/etc/vpnc/vpnc-script"',
                    "Tests/Native/preflight_test.c", "Sources/LocalChannel/channel.c",
                    "-L", library / "lib", "-lopenconnect", "-o", gate], cwd=root, check=True)
    subprocess.run([gate], check=True, timeout=8)
