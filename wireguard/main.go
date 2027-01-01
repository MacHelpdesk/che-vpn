// The program che-vpn-wireguard carries the traffic of an outward connection of Che VPN. It runs as the person: the
// interface was made, and the routes were set, by the tunnel program.
package main

import (
	"fmt"
	"os"
	"os/signal"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/tun"
)

// Set by the build to the version of Che VPN.
var version = "0.0.0"

func main() {
	if len(os.Args) == 2 && os.Args[1] == "--version" {
		fmt.Println("che-vpn-wireguard " + version)
		return
	}
	kind, err := unix.GetsockoptInt(unix.Stdin, unix.SOL_SOCKET, unix.SO_TYPE)
	if len(os.Args) != 1 || os.Geteuid() == 0 || os.Getuid() == 0 || err != nil || kind != unix.SOCK_STREAM {
		os.Exit(64)
	}
	// The private key is in the memory of this program.
	_ = unix.Setrlimit(unix.RLIMIT_CORE, &unix.Rlimit{})
	signal.Ignore(unix.SIGPIPE)
	// The size of a packet is the one the tunnel program has set: setting it again needs its rights.
	os.Exit(serve(unix.Stdin, func(file *os.File) (tun.Device, error) { return tun.CreateTUNFromFile(file, 0) }))
}
