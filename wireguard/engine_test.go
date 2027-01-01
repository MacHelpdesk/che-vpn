package main

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"golang.org/x/crypto/curve25519"
	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
	"golang.zx2c4.com/wireguard/tun/tuntest"
)

// A made-up pair: the private key is one byte again and again.
func pair(t *testing.T, fill byte) (private, public []byte) {
	t.Helper()
	private = bytes.Repeat([]byte{fill}, 32)
	public, err := curve25519.X25519(private, curve25519.Basepoint)
	if err != nil {
		t.Fatal(err)
	}
	return private, public
}

func channel(t *testing.T) (mine, theirs int) {
	t.Helper()
	ends, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_STREAM, 0)
	if err != nil {
		t.Fatal(err)
	}
	return ends[0], ends[1]
}

// What the sign-in program sends: a frame with the settings, then one byte with the interface.
func give(t *testing.T, channel int, settings any, device int) {
	t.Helper()
	text, err := json.Marshal(settings)
	if err != nil {
		t.Fatal(err)
	}
	frame := binary.BigEndian.AppendUint32(nil, uint32(len(text)))
	if _, err := unix.Write(channel, append(frame, text...)); err != nil {
		t.Fatal(err)
	}
	if err := unix.Sendmsg(channel, []byte{'C'}, unix.UnixRights(device), nil, 0); err != nil {
		t.Fatal(err)
	}
}

func report(t *testing.T, channel int) byte {
	t.Helper()
	poll := []unix.PollFd{{Fd: int32(channel), Events: unix.POLLIN}}
	if n, err := unix.Poll(poll, 15000); err != nil || n != 1 {
		t.Fatalf("no report: %d %v", n, err)
	}
	var one [1]byte
	if n, err := unix.Read(channel, one[:]); err != nil || n != 1 {
		t.Fatalf("the channel ended: %d %v", n, err)
	}
	return one[0]
}

// spectra-scenario: outward-connection / The engine carries traffic to a server and back
func TestTheEngineCarriesTrafficToAServerAndBack(t *testing.T) {
	private, public := pair(t, 1)
	serverPrivate, serverPublic := pair(t, 2)
	here, there := netip.MustParseAddr("192.0.2.1"), netip.MustParseAddr("192.0.2.2")

	far := tuntest.NewChannelTUN()
	server := device.NewDevice(far.TUN(), conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	defer server.Close()
	settings := fmt.Sprintf("private_key=%x\npublic_key=%x\nallowed_ip=192.0.2.1/32\n", serverPrivate, public)
	if err := server.IpcSet(settings); err != nil {
		t.Fatal(err)
	}
	if err := server.Up(); err != nil {
		t.Fatal(err)
	}
	state, err := server.IpcGet()
	if err != nil {
		t.Fatal(err)
	}
	port := value(state, "listen_port")
	if port == 0 {
		t.Fatal("the server has no port")
	}

	near := tuntest.NewChannelTUN()
	mine, theirs := channel(t)
	ended := make(chan int, 1)
	go func() {
		ended <- serve(theirs, func(file *os.File) (tun.Device, error) {
			file.Close()
			return near.TUN(), nil
		})
		unix.Close(theirs)
	}()
	null, err := os.Open(os.DevNull)
	if err != nil {
		t.Fatal(err)
	}
	defer null.Close()
	give(t, mine, map[string]string{
		"private_key": base64.StdEncoding.EncodeToString(private),
		"public_key":  base64.StdEncoding.EncodeToString(serverPublic),
		"server":      fmt.Sprintf("127.0.0.1:%d", port),
	}, int(null.Fd()))
	if got := report(t, mine); got != answers {
		t.Fatalf("the first report is %q", got)
	}
	for _, way := range []struct {
		name     string
		from, to *tuntest.ChannelTUN
		packet   []byte
	}{
		{"to the server", near, far, tuntest.Ping(there, here)},
		{"from the server", far, near, tuntest.Ping(here, there)},
	} {
		way.from.Outbound <- way.packet
		select {
		case got := <-way.to.Inbound:
			if !bytes.Equal(got, way.packet) {
				t.Errorf("%s: another packet", way.name)
			}
		case <-time.After(10 * time.Second):
			t.Fatalf("%s: no packet", way.name)
		}
	}
	// IPv6 is not carried: it stays here.
	near.Outbound <- append([]byte{0x60, 0, 0, 0, 0, 0, 59, 64}, make([]byte, 32)...)
	select {
	case <-far.Inbound:
		t.Error("an IPv6 packet came out at the server")
	case <-time.After(1500 * time.Millisecond):
	}
	// Once only, although it looked several times.
	poll := []unix.PollFd{{Fd: int32(mine), Events: unix.POLLIN}}
	if n, _ := unix.Poll(poll, 0); n != 0 {
		t.Error("a report although nothing has changed")
	}
	unix.Close(mine)
	select {
	case code := <-ended:
		if code != 0 {
			t.Errorf("the engine ended with %d", code)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("the engine goes on without its channel")
	}
}

// spectra-scenario: outward-connection / The server falls silent
// spectra-scenario: outward-connection / The server falls silent / when a server counts as silent
func TestAServerThatFallsSilentIsNoticed(t *testing.T) {
	start := time.Now()
	after := func(seconds int) time.Time { return start.Add(time.Duration(seconds) * time.Second) }
	// Nothing is said before the first handshake, however long it takes and whatever was sent.
	var waiting meter
	for _, seconds := range []int{0, 30, 300} {
		if got := waiting.read(counters{sent: uint64(seconds * 148)}, after(seconds)); got != 0 {
			t.Errorf("%q after %d seconds without a handshake", got, seconds)
		}
	}
	for _, row := range []struct {
		seconds int
		sent    uint64
		silent  bool
	}{
		{19, 5000, false}, {20, 5000, true}, {20, 400, false}, {20, 401, true},
		{120, 308, false}, {126, 456, true}, {179, 0, false}, {180, 0, true},
	} {
		var m meter
		if got := m.read(counters{handshake: true, received: 92, sent: 148}, start); got != answers {
			t.Fatalf("the handshake is reported as %q", got)
		}
		got := m.read(counters{handshake: true, received: 92, sent: 148 + row.sent}, after(row.seconds))
		if (got == silent) != row.silent || (got != silent && got != 0) {
			t.Errorf("%d seconds and %d bytes: %q", row.seconds, row.sent, got)
		}
		if !row.silent {
			continue
		}
		if again := m.read(counters{handshake: true, received: 92, sent: 9000}, after(row.seconds+1)); again != 0 {
			t.Errorf("said again: %q", again)
		}
		if back := m.read(counters{handshake: true, received: 93, sent: 9000}, after(row.seconds+2)); back != answers {
			t.Errorf("a byte came, and the report is %q", back)
		}
	}
}

func build(t *testing.T) string {
	t.Helper()
	program := filepath.Join(t.TempDir(), "che-vpn-wireguard")
	if out, err := exec.Command("go", "build", "-ldflags", "-X main.version=1.2.3", "-o", program, ".").CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	return program
}

// spectra-scenario: outward-connection / The engine is started wrongly
// spectra-scenario: outward-connection / The engine is started wrongly / starts that are refused
func TestWrongStartsAreRefused(t *testing.T) {
	program := build(t)
	run := func(stdin *os.File, arguments ...string) (int, string) {
		command := exec.Command(program, arguments...)
		if stdin != nil {
			command.Stdin = stdin
		}
		out, err := command.CombinedOutput()
		var exit *exec.ExitError
		if err != nil && !errors.As(err, &exit) {
			t.Fatal(err)
		}
		return command.ProcessState.ExitCode(), string(out)
	}
	if code, out := run(nil, "--version"); code != 0 || out != "che-vpn-wireguard 1.2.3\n" {
		t.Errorf("--version: %d %q", code, out)
	}
	for _, wrong := range [][]string{{"--help"}, {"--version", "x"}, {""}} {
		if code, out := run(nil, wrong...); code != 64 || out != "" {
			t.Errorf("%q: %d %q", wrong, code, out)
		}
	}
	if code, out := run(nil); code != 64 || out != "" {
		t.Errorf("no channel: %d %q", code, out)
	}
	_, public := pair(t, 2)
	whole := map[string]string{
		"private_key": base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{1}, 32)),
		"public_key":  base64.StdEncoding.EncodeToString(public), "server": "192.0.2.7:51820",
	}
	given := func(change, to string) (int, string) {
		settings := map[string]string{}
		for name, text := range whole {
			settings[name] = text
		}
		if change != "" {
			settings[change] = to
		}
		mine, theirs := channel(t)
		defer unix.Close(mine)
		null, err := os.Open(os.DevNull)
		if err != nil {
			t.Fatal(err)
		}
		defer null.Close()
		give(t, mine, settings, int(null.Fd()))
		end := os.NewFile(uintptr(theirs), "channel")
		defer end.Close()
		return run(end)
	}
	// Complete, but the interface is none.
	if code, out := given("", ""); code != 1 || out != "" {
		t.Errorf("no interface: %d %q", code, out)
	}
	if code, out := given("private_key", ""); code != 1 || out != "" {
		t.Errorf("no private key: %d %q", code, out)
	}
	good := settings{whole["private_key"], whole["public_key"], whole["server"]}
	if _, err := good.words(); err != nil {
		t.Errorf("complete settings are refused: %v", err)
	}
	for _, change := range []func(*settings){
		func(s *settings) { s.PrivateKey = "" }, func(s *settings) { s.PrivateKey = "AAAA" },
		func(s *settings) { s.PrivateKey = strings.Repeat("A", 43) + "=" }, func(s *settings) { s.PublicKey = "" },
		func(s *settings) { s.PublicKey += "\nlisten_port=1" }, func(s *settings) { s.Server = "" },
		func(s *settings) { s.Server = "vpn.example.org:51820" }, func(s *settings) { s.Server = "192.0.2.7" },
		func(s *settings) { s.Server = "192.0.2.7:0" }, func(s *settings) { s.Server = "[2001:db8::1]:51820" },
		func(s *settings) { s.Server += "\nlisten_port=1" },
	} {
		wrong := good
		change(&wrong)
		if words, err := wrong.words(); err == nil {
			t.Errorf("taken: %q", words)
		}
	}
}
