// Stunt Track Racer VR online server: relay and referee for races of 2 to 9 cars.
// Protocol: docs/net-protocol.md.
//
//	stunt-racer-server -port 27015 [-data /var/lib/stunt-racer] [-v] [-sim-latency 80ms] [-sim-loss 0.03]
package main

import (
	"flag"
	"log"
	"math/rand"
	"net"
	"os"
	"time"
)

// minGame is the oldest game version that may be played: the release the
// server was built for (-ldflags "-X main.minGame=1.2.3"). Empty: any.
var minGame = ""

type inPacket struct {
	data []byte
	addr *net.UDPAddr
}

func main() {
	port := flag.Int("port", 27015, "UDP port")
	verbose := flag.Bool("v", false, "log sessions, rooms and results")
	simLatency := flag.Duration("sim-latency", 0, "testing: delay every packet the server sends")
	simLoss := flag.Float64("sim-loss", 0, "testing: drop this share (0..1) of the packets the server sends")
	data := flag.String("data", os.Getenv("STATE_DIRECTORY"), "folder of the leaderboards; empty: lost at the end")
	oldest := flag.String("min-game", minGame, "oldest game version (x.y.z) that may be played; older ones ask for the update and end; empty: any")
	flag.Parse()

	conn, err := net.ListenUDP("udp", &net.UDPAddr{Port: *port})
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("listening on udp :%d", *port)

	addrs := map[string]*net.UDPAddr{}
	lossRng := rand.New(rand.NewSource(time.Now().UnixNano()))
	send := func(addr string, data []byte) {
		ua := addrs[addr]
		if ua == nil {
			return
		}
		if *simLoss > 0 && lossRng.Float64() < *simLoss {
			return
		}
		if *simLatency > 0 {
			time.AfterFunc(*simLatency, func() { conn.WriteToUDP(data, ua) })
			return
		}
		conn.WriteToUDP(data, ua)
	}
	sv := NewServer(time.Now(), time.Now().UnixNano(), send)
	sv.Verbose = *verbose
	sv.MinGame = *oldest
	if *oldest != "" {
		log.Printf("oldest game version: %s", *oldest)
	}
	boards, err := NewBoards(*data, time.Now().UnixNano())
	if err != nil {
		log.Fatalf("leaderboards in %q: %v", *data, err)
	}
	sv.Boards = boards
	if *data == "" {
		log.Print("no -data folder: the leaderboards are not kept")
	}

	in := make(chan inPacket, 1024)
	go func() {
		buf := make([]byte, 1500)
		for {
			n, addr, err := conn.ReadFromUDP(buf)
			if err != nil {
				log.Printf("read: %v", err)
				continue
			}
			in <- inPacket{data: append([]byte(nil), buf[:n]...), addr: addr}
		}
	}()

	tick := time.NewTicker(20 * time.Millisecond)
	for {
		select {
		case p := <-in:
			key := p.addr.String()
			addrs[key] = p.addr
			sv.Handle(p.data, key, time.Now())
		case now := <-tick.C:
			sv.Tick(now)
			// forget addresses without a session
			for k := range addrs {
				if sv.byAddr[k] == nil {
					delete(addrs, k)
				}
			}
		}
	}
}
