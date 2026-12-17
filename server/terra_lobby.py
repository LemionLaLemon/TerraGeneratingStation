#!/usr/bin/env python3
"""Terra Generating Station lobby / relay / dedicated-server manager.

One stdlib-only process that provides:
  * HTTP control API (list / host / join / dedicated / heartbeat), TCP.
  * UDP relay for P2P hosts: the host's ENet server stays private, joiners talk to a
    public relay port, and the host tunnels datagrams through that same port.
  * Spawns and reaps headless dedicated game servers (hard cap, destroyed when empty).

Run:   terra_lobby.py serve [options]        daemon
       terra_lobby.py status [--url URL]     print sessions / free slots
       terra_lobby.py kill CODE [--url URL]  stop a session (loopback only)

Relay wire format (UDP, on a relay port):
  host -> relay   01 <token 16B>            HELLO  (relay answers 01)
                  02 <cid u16> <payload>    DATA to joiner `cid`
                  03                        PING   (relay answers 03)
  relay -> host   02 <cid u16> <payload>    DATA from joiner `cid`
                  04 <cid u16>              joiner `cid` went idle, close its socket
  joiner <-> relay: raw ENet datagrams, no header (it is a normal ENet client).
"""
import argparse
import asyncio
import json
import logging
import os
import secrets
import shlex
import subprocess
import sys
import time
import urllib.request

ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"  # no 0 O 1 I L
CODE_LEN = 5
PROTOCOL = 2

log = logging.getLogger("terra-lobby")


def new_code(taken):
    for _ in range(1000):
        c = "".join(secrets.choice(ALPHABET) for _ in range(CODE_LEN))
        if c not in taken:
            return c
    raise RuntimeError("no free codes")


def clean_name(v, fallback):
    s = "".join(" " if ord(c) < 32 else c for c in str(v)).strip()[:32].strip()
    return s or fallback


def clamp_max(v, default, hi):
    try:
        n = int(v)
    except (TypeError, ValueError):
        n = default
    return max(2, min(n, hi))


def parse_ports(spec):
    out = []
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        if "-" in part:
            a, b = part.split("-")
            out.extend(range(int(a), int(b) + 1))
        else:
            out.append(int(part))
    return out


class Session:
    def __init__(self, kind, code, name, private, max_players, port):
        self.kind = kind  # "dedicated" | "p2p"
        self.code = code
        self.name = name
        self.private = private
        self.max_players = max_players
        self.port = port
        self.token = secrets.token_hex(16)
        self.owner = None
        self.players = 0
        self.created = time.time()
        self.last_hb = time.time()
        self.ready = False
        self.empty_since = None
        self.had_players = False
        # dedicated
        self.proc = None
        # relay
        self.relay = None  # RelayPort
        self.host_addr = None
        self.last_host = 0.0
        self.clients = {}  # addr -> [cid, last_seen]
        self.by_id = {}  # cid -> addr
        self.next_cid = 1

    def public(self):
        return {
            "code": self.code,
            "kind": self.kind,
            "name": self.name,
            "players": self.players,
            "max": self.max_players,
            "ready": self.ready,
            "age": int(time.time() - self.created),
        }


class RelayPort(asyncio.DatagramProtocol):
    CLIENT_IDLE = 30.0
    MAX_CLIENTS = 128  # headroom over the 64-player cap for reconnect churn

    def __init__(self, port):
        self.port = port
        self.transport = None
        self.session = None

    def connection_made(self, transport):
        self.transport = transport

    def bind_session(self, s):
        self.session = s
        s.relay = self

    def release(self):
        if self.session:
            self.session.relay = None
        self.session = None

    def datagram_received(self, data, addr):
        s = self.session
        if s is None or not data:
            return
        now = time.time()
        if len(data) == 17 and data[0] == 1 and data[1:] == bytes.fromhex(s.token)[:16]:
            if s.host_addr != addr:
                log.info("session %s host at %s", s.code, addr)
            s.host_addr = addr
            s.last_host = now
            self.transport.sendto(b"\x01", addr)
            return
        if addr == s.host_addr:
            s.last_host = now
            t = data[0]
            if t == 2 and len(data) > 3:
                cid = int.from_bytes(data[1:3], "big")
                dst = s.by_id.get(cid)
                if dst:
                    self.transport.sendto(data[3:], dst)
            elif t == 3:
                self.transport.sendto(b"\x03", addr)
            return
        # joiner
        if s.host_addr is None or len(data) > 1500:
            return
        c = s.clients.get(addr)
        if c is None:
            if len(s.clients) >= self.MAX_CLIENTS:
                return
            cid = s.next_cid
            s.next_cid = (s.next_cid % 65535) + 1
            c = [cid, now]
            s.clients[addr] = c
            s.by_id[cid] = addr
        c[1] = now
        self.transport.sendto(b"\x02" + c[0].to_bytes(2, "big") + data, s.host_addr)

    def sweep(self, now):
        s = self.session
        if not s:
            return
        for addr, (cid, seen) in list(s.clients.items()):
            if now - seen > self.CLIENT_IDLE:
                del s.clients[addr]
                s.by_id.pop(cid, None)
                if s.host_addr:
                    self.transport.sendto(b"\x04" + cid.to_bytes(2, "big"), s.host_addr)


class Lobby:
    def __init__(self, a):
        self.a = a
        self.sessions = {}
        self.relays = {}
        self.dedicated_ports = parse_ports(a.dedicated_ports)
        self.relay_ports = parse_ports(a.relay_ports)
        self.rate = {}
        self.host_last = {}
        self.dedicated_last = {}

    # ---- slots ----
    def used_ports(self):
        return {s.port for s in self.sessions.values()}

    def free_dedicated(self):
        return [p for p in self.dedicated_ports if p not in self.used_ports()]

    def free_relay(self):
        return [p for p in self.relay_ports if self.relays[p].session is None]

    # ---- lifecycle ----
    async def start(self):
        loop = asyncio.get_running_loop()
        for p in self.relay_ports:
            try:
                tr, proto = await loop.create_datagram_endpoint(
                    lambda p=p: RelayPort(p), local_addr=(self.a.bind, p))
            except OSError as e:
                log.error("cannot bind UDP %s:%d (%s). Check `board port-check %d`.", self.a.bind, p, e, p)
                raise SystemExit(2)
            self.relays[p] = proto
        http_bind = getattr(self.a, "http_bind", None) or self.a.bind
        try:
            self.http = await asyncio.start_server(self.on_http, http_bind, self.a.http_port)
        except OSError as e:
            log.error("cannot bind TCP %s:%d (%s). Check `board port-check %d`.", http_bind, self.a.http_port, e, self.a.http_port)
            raise SystemExit(2)
        asyncio.create_task(self.reaper())
        log.info("lobby up: http %d, dedicated %s, relay %s, public host %s",
                 self.a.http_port, self.dedicated_ports, self.relay_ports, self.a.public_host)

    def destroy(self, s, why):
        log.info("destroy %s (%s): %s", s.code, s.kind, why)
        self.sessions.pop(s.code, None)
        if s.relay:
            s.relay.release()
        if s.proc and s.proc.poll() is None:
            try:
                s.proc.terminate()
            except OSError:
                pass
            asyncio.get_running_loop().call_later(6, self.hardkill, s.proc)

    @staticmethod
    def hardkill(proc):
        if proc.poll() is None:  # only the pid we spawned
            try:
                proc.kill()
            except OSError:
                pass

    async def reaper(self):
        while True:
            await asyncio.sleep(2)
            now = time.time()
            for r in self.relays.values():
                r.sweep(now)
            for s in list(self.sessions.values()):
                if s.kind == "p2p":
                    if now - max(s.last_host, s.created) > (15 if s.host_addr else 20):
                        self.destroy(s, "host silent")
                else:
                    if s.proc.poll() is not None:
                        self.destroy(s, "process exited %s" % s.proc.returncode)
                    elif not s.ready and now - s.created > self.a.start_timeout:
                        self.destroy(s, "never became ready")
                    elif s.ready and now - s.last_hb > 30:
                        self.destroy(s, "heartbeat lost")
                    elif s.ready and s.players == 0:
                        if s.empty_since is None:
                            s.empty_since = now
                        grace = self.a.empty_grace if s.had_players else self.a.nobody_grace
                        if now - s.empty_since > grace:
                            self.destroy(s, "empty")
                    else:
                        s.empty_since = None

    def cooldown_left(self, table, ip, seconds):
        if seconds <= 0 or ip in ("127.0.0.1", "::1"):
            return 0.0
        now = time.time()
        last = table.get(ip)
        if len(table) > 2000:
            cutoff = now - max(seconds, 60.0)
            for k, v in list(table.items()):
                if v < cutoff:
                    table.pop(k, None)
        if last is not None and now - last < seconds:
            return seconds - (now - last)
        return 0.0

    # ---- operations ----
    def op_list(self):
        return {
            "protocol": PROTOCOL,
            "servers": [s.public() for s in self.sessions.values() if not s.private and s.ready],
            "dedicated_free": len(self.free_dedicated()),
            "dedicated_max": len(self.dedicated_ports),
            "relay_free": len(self.free_relay()),
        }

    def op_host(self, body, ip):
        mine = sum(1 for s in self.sessions.values() if s.kind == "p2p" and s.owner == ip)
        if mine >= 2 and ip not in ("127.0.0.1", "::1"):
            return 409, {"error": "you already host two sessions"}
        wait = self.cooldown_left(self.host_last, ip, self.a.host_cooldown)
        if wait > 0:
            return 429, {"error": "wait %ds before hosting again" % max(1, int(wait + 0.999))}
        free = self.free_relay()
        if not free:
            return 409, {"error": "no relay slots free"}
        port = free[0]
        s = Session("p2p", new_code(self.sessions), clean_name(body.get("name", ""), "P2P game"),
                    bool(body.get("private")), clamp_max(body.get("max"), 8, self.a.max_p2p_players), port)
        s.owner = ip
        s.ready = True
        self.relays[port].bind_session(s)
        self.sessions[s.code] = s
        self.host_last[ip] = time.time()
        log.info("p2p session %s on udp %d for %s", s.code, port, ip)
        return 200, {"code": s.code, "token": s.token, "host": self.a.public_host, "port": port}

    def op_dedicated(self, body, ip):
        mine = sum(1 for s in self.sessions.values() if s.kind == "dedicated" and s.owner == ip)
        if mine >= self.a.max_dedicated_per_ip and ip not in ("127.0.0.1", "::1"):
            return 409, {"error": "you already have a dedicated server running"}
        wait = self.cooldown_left(self.dedicated_last, ip, self.a.dedicated_cooldown)
        if wait > 0:
            return 429, {"error": "wait %ds before starting another dedicated server" % max(1, int(wait + 0.999))}
        free = self.free_dedicated()
        if not free:
            return 409, {"error": "both dedicated servers are in use"}
        if not self.a.server_bin or not os.path.exists(self.a.server_bin):
            return 503, {"error": "server binary missing on the lobby host"}
        port = free[0]
        code = new_code(self.sessions)
        name = clean_name(body.get("name", ""), "Dedicated")
        s = Session("dedicated", code, name, bool(body.get("private")), clamp_max(body.get("max"), self.a.max_players, self.a.max_players), port)
        s.owner = ip
        cmd = [self.a.server_bin, "--headless"]
        if self.a.server_pck:
            cmd += ["--main-pack", self.a.server_pck]
        cmd += ["--", "--server", "--direct", "--port", str(port), "--lobby", "http://127.0.0.1:%d" % self.a.http_port,
                "--code", code, "--token", s.token, "--max", str(s.max_players), "--name", name]
        cmd += shlex.split(self.a.server_extra)
        log.info("spawn dedicated %s on udp %d: %s", code, port, " ".join(cmd[:4]))
        s.proc = subprocess.Popen(cmd, cwd=os.path.dirname(os.path.abspath(self.a.server_bin)),
                                  stdout=open(os.path.join(self.a.log_dir, "dedicated-%d.log" % port), "ab"),
                                  stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)
        self.sessions[code] = s
        self.dedicated_last[ip] = time.time()
        return 200, {"code": code, "host": self.a.public_host, "port": port, "starting": True}

    def op_join(self, code):
        s = self.sessions.get(code.upper())
        if not s:
            return 404, {"error": "no such game"}
        if not s.ready:
            return 425, {"error": "server is starting, retry in a moment"}
        if s.players >= s.max_players:
            return 409, {"error": "game is full"}
        return 200, {"host": self.a.public_host, "port": s.port, "kind": s.kind, "name": s.name, "protocol": PROTOCOL}

    def op_heartbeat(self, body):
        s = self.sessions.get(str(body.get("code", "")).upper())
        if not s or body.get("token") != s.token:
            return 404, {"error": "unknown session"}
        n = max(0, int(body.get("players", 0)))
        s.players = n
        s.last_hb = time.time()
        s.ready = True
        if n > 0:
            s.had_players = True
            s.empty_since = None
        return 200, {"ok": True}

    def op_close(self, body):
        s = self.sessions.get(str(body.get("code", "")).upper())
        if not s or body.get("token") != s.token:
            return 404, {"error": "unknown session"}
        self.destroy(s, "closed by owner")
        return 200, {"ok": True}

    # ---- http ----
    def limited(self, ip):
        now = time.time()
        q = [t for t in self.rate.get(ip, []) if now - t < 60]
        q.append(now)
        self.rate[ip] = q
        if len(self.rate) > 2000:
            self.rate = {k: v for k, v in self.rate.items() if v and now - v[-1] < 60}
        return len(q) > 120

    async def on_http(self, reader, writer):
        peer_ip = writer.get_extra_info("peername")[0]
        ip = peer_ip
        try:
            head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 5)
            lines = head.decode("latin1").split("\r\n")
            method, target, _ = lines[0].split(" ", 2)
            hdr = {}
            for ln in lines[1:]:
                if ":" in ln:
                    k, v = ln.split(":", 1)
                    hdr[k.strip().lower()] = v.strip()
            n = int(hdr.get("content-length", "0") or 0)
            if n > 8192:
                raise ValueError("body too large")
            raw = await asyncio.wait_for(reader.readexactly(n), 5) if n else b""
            body = json.loads(raw) if raw else {}
            proxied_ip = hdr.get("x-real-ip", "").strip() if peer_ip in ("127.0.0.1", "::1") else ""
            ip = proxied_ip or peer_ip
            is_direct_loopback = (peer_ip in ("127.0.0.1", "::1")) and (not proxied_ip)
            if self.limited(ip):
                code, out = 429, {"error": "slow down"}
            else:
                code, out = self.route(method, target.split("?")[0], body, ip, is_direct_loopback)
        except Exception as e:  # malformed request
            log.debug("bad request from %s: %r", ip, e)
            code, out = 400, {"error": "bad request"}
        data = json.dumps(out).encode()
        writer.write(b"HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n"
                     % (code, len(data)) + data)
        try:
            await writer.drain()
        finally:
            writer.close()

    def route(self, method, path, body, ip, is_direct_loopback=False):
        if method == "GET" and path == "/health":
            return 200, {"ok": True, "protocol": PROTOCOL}
        if method == "GET" and path == "/list":
            return 200, self.op_list()
        if method == "GET" and path.startswith("/join/"):
            return self.op_join(path[6:])
        if method == "POST" and path == "/host":
            return self.op_host(body, ip)
        if method == "POST" and path == "/dedicated":
            return self.op_dedicated(body, ip)
        if method == "POST" and path == "/heartbeat":
            return self.op_heartbeat(body)
        if method == "POST" and path == "/close":
            return self.op_close(body)
        if path.startswith("/admin/"):
            if not is_direct_loopback:
                return 403, {"error": "loopback only"}
            if path == "/admin/status":
                return 200, {"sessions": [dict(s.public(), port=s.port, private=s.private,
                                               pid=(s.proc.pid if s.proc else None)) for s in self.sessions.values()]}
            if path == "/admin/kill":
                s = self.sessions.get(str(body.get("code", "")).upper())
                if not s:
                    return 404, {"error": "unknown session"}
                self.destroy(s, "killed by admin")
                return 200, {"ok": True}
        return 404, {"error": "not found"}


def http_json(url, body=None, timeout=5):
    req = urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read())


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sv = sub.add_parser("serve")
    sv.add_argument("--bind", default="0.0.0.0")
    sv.add_argument("--http-bind", default=None, help="TCP bind address for HTTP control (defaults to --bind)")
    sv.add_argument("--public-host", default=os.environ.get("TERRA_PUBLIC_HOST", "127.0.0.1"))
    sv.add_argument("--http-port", type=int, default=7770, help="TCP control port")
    sv.add_argument("--dedicated-ports", default="7771-7772", help="UDP, one per dedicated server (the cap)")
    sv.add_argument("--relay-ports", default="7773-7776", help="UDP, one per concurrent P2P session")
    sv.add_argument("--server-bin", default=os.environ.get("TERRA_SERVER_BIN", ""), help="game executable run headless")
    sv.add_argument("--server-pck", default="", help="optional --main-pack for the executable")
    sv.add_argument("--server-extra", default="", help="extra user args for the game server")
    sv.add_argument("--max-players", type=int, default=20, help="player cap of the VPS dedicated servers")
    sv.add_argument("--max-p2p-players", type=int, default=64, help="player cap a p2p host may ask for")
    sv.add_argument("--max-dedicated-per-ip", type=int, default=1, help="max concurrent dedicated servers per IP")
    sv.add_argument("--dedicated-cooldown", type=float, default=60, help="seconds between dedicated server starts per IP")
    sv.add_argument("--host-cooldown", type=float, default=10, help="seconds between P2P host starts per IP")
    sv.add_argument("--empty-grace", type=float, default=10, help="seconds a dedicated server lives after its last player leaves")
    sv.add_argument("--nobody-grace", type=float, default=120, help="seconds a fresh dedicated server waits for a first player")
    sv.add_argument("--start-timeout", type=float, default=90)
    sv.add_argument("--log-dir", default=".")
    for name in ("status", "kill"):
        p = sub.add_parser(name)
        p.add_argument("--url", default="http://127.0.0.1:7770")
        if name == "kill":
            p.add_argument("code")
    a = ap.parse_args()
    if a.cmd == "serve":
        return serve(a)
    import urllib.error
    try:
        cli(a)
    except urllib.error.HTTPError as e:
        print("error:", json.loads(e.read() or b"{}").get("error", "HTTP %d" % e.code))
        sys.exit(1)
    except urllib.error.URLError as e:
        print("error: lobby not reachable at", a.url, "-", e.reason)
        sys.exit(1)


def cli(a):
    if a.cmd == "status":
        d = http_json(a.url + "/admin/status")
        for s in d["sessions"]:
            print("%-6s %-9s udp/%-5d %2d/%-2d pid=%-7s %s" % (s["code"], s["kind"], s["port"], s["players"], s["max"], s["pid"], s["name"]))
        l = http_json(a.url + "/list")
        print("free: dedicated %d/%d, relay %d" % (l["dedicated_free"], l["dedicated_max"], l["relay_free"]))
    elif a.cmd == "kill":
        print(http_json(a.url + "/admin/kill", {"code": a.code}))


def serve(a):
    import signal
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", stream=sys.stdout)

    async def run():
        lobby = Lobby(a)
        await lobby.start()
        stop = asyncio.Event()
        for sig in (signal.SIGTERM, signal.SIGINT):
            asyncio.get_running_loop().add_signal_handler(sig, stop.set)
        await stop.wait()
        log.info("shutting down, stopping %d session(s)", len(lobby.sessions))
        for s in list(lobby.sessions.values()):
            if s.proc and s.proc.poll() is None:  # only pids this process spawned
                s.proc.terminate()
        await asyncio.sleep(1.5)
        for s in lobby.sessions.values():
            if s.proc:
                lobby.hardkill(s.proc)

    asyncio.run(run())


if __name__ == "__main__":
    main()
