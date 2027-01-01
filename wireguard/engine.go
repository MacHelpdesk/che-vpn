package main

import (
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"strconv"
	"strings"
	"time"

	"golang.org/x/sys/unix"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun"
)

// What the engine says over the channel, one byte each, and only when it changes.
const (
	answers byte = 'U'
	silent  byte = 'D'
)

const (
	// A peer that gets data and has none to send answers with an empty packet after 10 seconds. So data that
	// stays without any answer for longer means that nobody is there.
	patience = 20 * time.Second
	// Keepalives are not answered. An idle connection sends five of them, 160 bytes, before the library makes a new
	// handshake of 148 bytes after two minutes. Only the second of those that gets no answer goes over this.
	idle = 400
	// After this time the keys are too old to be used, whatever was sent.
	expiry = 180 * time.Second
	// Keeps the way back open through a router that forgets a silent connection.
	keepalive = 25
)

type settings struct {
	PrivateKey string `json:"private_key"`
	PublicKey  string `json:"public_key"`
	Server     string `json:"server"`
}

// The settings in the words of the library. Only what was read as a key or an address gets there, never the text that
// was given: a line break in it would be another setting.
func (s settings) words() (string, error) {
	private, err := key(s.PrivateKey)
	if err != nil {
		return "", err
	}
	public, err := key(s.PublicKey)
	if err != nil {
		return "", err
	}
	server, err := netip.ParseAddrPort(s.Server)
	if err != nil || !server.Addr().Is4() || server.Port() == 0 {
		return "", errors.New("no server")
	}
	return fmt.Sprintf(
		"private_key=%x\npublic_key=%x\nendpoint=%s\npersistent_keepalive_interval=%d\nallowed_ip=0.0.0.0/0\n",
		private, public, server, keepalive), nil
}

func key(text string) ([]byte, error) {
	bytes, err := base64.StdEncoding.Strict().DecodeString(text)
	if err != nil || len(bytes) != device.NoisePrivateKeySize {
		return nil, errors.New("no key")
	}
	for _, one := range bytes {
		if one != 0 {
			return bytes, nil
		}
	}
	return nil, errors.New("no key")
}

type counters struct {
	handshake      bool
	received, sent uint64
}

// meter tells from the counters whether the server answers.
type meter struct {
	started, lost bool
	// The moment something was received last, and what had been sent and received by then.
	last time.Time
	then counters
}

// read gives what has to be said now, or 0.
func (m *meter) read(now counters, at time.Time) byte {
	if !now.handshake {
		return 0
	}
	if !m.started || now.received != m.then.received {
		m.last, m.then = at, now
		if m.started && !m.lost {
			return 0
		}
		m.started, m.lost = true, false
		return answers
	}
	quiet := at.Sub(m.last)
	if m.lost || quiet < patience || (quiet < expiry && now.sent-m.then.sent <= idle) {
		return 0
	}
	m.lost = true
	return silent
}

func value(state, name string) uint64 {
	for _, line := range strings.Split(state, "\n") {
		if text, found := strings.CutPrefix(line, name+"="); found {
			number, _ := strconv.ParseUint(text, 10, 64)
			return number
		}
	}
	return 0
}

func count(link *device.Device) (counters, error) {
	state, err := link.IpcGet()
	if err != nil {
		return counters{}, err
	}
	return counters{
		handshake: value(state, "last_handshake_time_sec") != 0,
		received:  value(state, "rx_bytes"), sent: value(state, "tx_bytes"),
	}, nil
}

func exact(channel int, into []byte) error {
	for len(into) > 0 {
		n, err := unix.Read(channel, into)
		if err == unix.EINTR {
			continue
		}
		if err != nil {
			return err
		}
		if n == 0 {
			return errors.New("the channel ended")
		}
		into = into[n:]
	}
	return nil
}

// take reads a frame with the settings, and then one byte that the interface comes with.
func take(channel int) (words string, file *os.File, err error) {
	var size [4]byte
	if err := exact(channel, size[:]); err != nil {
		return "", nil, err
	}
	length := binary.BigEndian.Uint32(size[:])
	if length == 0 || length > 4096 {
		return "", nil, errors.New("no settings")
	}
	text := make([]byte, length)
	if err := exact(channel, text); err != nil {
		return "", nil, err
	}
	var given settings
	if err := json.Unmarshal(text, &given); err != nil {
		return "", nil, err
	}
	if words, err = given.words(); err != nil {
		return "", nil, err
	}
	var one [1]byte
	rights := make([]byte, unix.CmsgSpace(4))
	n, size2, _, _, err := unix.Recvmsg(channel, one[:], rights, 0)
	if err != nil || n != 1 || one[0] != 'C' {
		return "", nil, errors.New("no interface")
	}
	messages, err := unix.ParseSocketControlMessage(rights[:size2])
	if err != nil || len(messages) != 1 {
		return "", nil, errors.New("no interface")
	}
	found, err := unix.ParseUnixRights(&messages[0])
	if err != nil || len(found) != 1 {
		return "", nil, errors.New("no interface")
	}
	unix.CloseOnExec(found[0])
	if err := unix.SetNonblock(found[0], true); err != nil {
		unix.Close(found[0])
		return "", nil, err
	}
	return words, os.NewFile(uintptr(found[0]), "interface"), nil
}

// serve carries the traffic until the other end of the channel is closed. It gives the exit status.
func serve(channel int, open func(*os.File) (tun.Device, error)) int {
	words, file, err := take(channel)
	if err != nil {
		return 1
	}
	link, err := open(file)
	if err != nil {
		return 1
	}
	engine := device.NewDevice(link, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	defer engine.Close()
	if engine.IpcSet(words) != nil || engine.Up() != nil {
		return 1
	}
	left := make(chan struct{})
	go func() {
		defer close(left)
		// Nothing more is sent to the engine: whatever can be read is the end.
		var one [1]byte
		_ = exact(channel, one[:])
	}()
	var meter meter
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	for {
		now, err := count(engine)
		if err != nil {
			return 1
		}
		if word := meter.read(now, time.Now()); word != 0 {
			if _, err := unix.Write(channel, []byte{word}); err != nil {
				return 0
			}
		}
		select {
		case <-left:
			return 0
		case <-engine.Wait():
			// The interface is gone.
			return 1
		case <-tick.C:
		}
	}
}
