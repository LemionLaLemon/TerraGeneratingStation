#!/usr/bin/env python3
"""Terra Generating Station lobby / tunnel / dedicated-server manager.

One stdlib-only process that provides:
  * HTTP control API (list / host / join / dedicated / heartbeat), TCP, with CORS so the web build can call it.
  * Game traffic. Everything is WebSocket (Godot's WebSocketMultiplayerPeer), carried over this same HTTP port
    so one nginx `location /g/` (with Upgrade headers) fronts it all and provides the TLS:
      joiner  -> GET /g/<CODE>   a WebSocket upgrade (nginx may strip the /g, so /<CODE> works too). This process never speaks WebSocket itself: it reads the
                                 request head, finds the game's server and then pipes raw bytes both ways, so the
                                 game server does the handshake with the joiner directly.
      dedicated game: the pipe goes to the game process on 127.0.0.1:<port>.
      player-hosted game: the host keeps one outbound control tunnel to us; for each joiner we ask the host
                                 to open a data tunnel back and pipe the joiner into it, the host pipes that into
                                 its own local server. The host stays behind its NAT.
  * Spawns and reaps headless dedicated game servers (hard cap, destroyed when empty).

Run:   terra_lobby.py serve [options]        daemon
       terra_lobby.py status [--url URL]     print sessions / free slots
       terra_lobby.py kill CODE [--url URL]  stop a session (loopback only)

Host tunnels (plain HTTP/1.1 Upgrade, token in the X-Terra-Token header; after the 101 it is raw bytes):
  GET /g/h/<CODE>      control. We send "R\n" once, then "J <id>\n" per joiner, both sides send "P\n" as a ping.
  GET /g/h/<CODE>/<id> data for joiner <id>. After the 101 it carries the joiner's bytes unchanged.
(Both live under /g/ so a single nginx `location /g/` with Upgrade headers fronts them; /h/... also works directly.)
"""
import argparse
import asyncio
import json
import logging
import os
import re
import secrets
import shlex
import subprocess
import sys
import time
import urllib.request

ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"  # no 0 O 1 I L
CODE_LEN = 5
PROTOCOL = 5  # 5: movement audit; 4: button press relay; 3: WebSocket transport (was ENet over UDP)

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
        self.port = port  # dedicated: the game process listens on 127.0.0.1:<port>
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
        # p2p tunnels
        self.ctl = None  # writer of the host's control tunnel
        self.last_host = 0.0
        self.pending = {}  # joiner id -> Future for the host's data tunnel (reader, writer, done)
        self.next_cid = 1
        self.pipes = set()  # writers of every live tunnel/joiner stream, closed when the session ends
        self.ip_conns = {}  # joiner ip -> live joiner streams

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


MAX_STREAMS = 128  # live joiner streams per session: headroom over the 64-player cap for reconnect churn
MAX_STREAMS_PER_IP = 8
PIPE_CHUNK = 65536
JOINER_PATH = re.compile(r"/[2-9A-HJKMNP-Z]{5}")  # /<CODE>: a joiner's WebSocket upgrade, after the /g prefix is gone


async def pipe(r1, w1, r2, w2):
    """Copy bytes r1->w2 and r2->w1 until either side ends, then close both."""
    async def one(r, w):
        try:
            while True:
                d = await r.read(PIPE_CHUNK)
                if not d:
                    break
                w.write(d)
                await w.drain()
        except (ConnectionError, OSError, asyncio.CancelledError):
            pass
        finally:
            try:
                w.close()
            except Exception:
                pass
    await asyncio.gather(one(r1, w2), one(r2, w1), return_exceptions=True)
    for w in (w1, w2):
        try:
            w.close()
        except Exception:
            pass


def plain(writer, code, msg):
    body = json.dumps({"error": msg}).encode()
    writer.write(b"HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n"
                 % (code, len(body)) + body)


UPGRADE_101 = b"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: terra-tunnel\r\n\r\n"


class Lobby:
    def __init__(self, a):
        self.a = a
        self.sessions = {}
        self.dedicated_ports = parse_ports(a.dedicated_ports)
        self.rate = {}
        self.host_last = {}
        self.dedicated_last = {}

    # ---- slots ----
    def used_ports(self):
        return {s.port for s in self.sessions.values()}

    def free_dedicated(self):
        return [p for p in self.dedicated_ports if p not in self.used_ports()]

    def free_p2p(self):
        return max(0, self.a.max_p2p_sessions - sum(1 for s in self.sessions.values() if s.kind == "p2p"))

    # ---- lifecycle ----
    async def start(self):
        http_bind = getattr(self.a, "http_bind", None) or self.a.bind
        try:
            self.http = await asyncio.start_server(self.on_http, http_bind, self.a.http_port)
        except OSError as e:
            log.error("cannot bind TCP %s:%d (%s). Check `board port-check %d`.", http_bind, self.a.http_port, e, self.a.http_port)
            raise SystemExit(2)
        asyncio.create_task(self.reaper())
        log.info("lobby up: http/ws %d, dedicated game ports (loopback) %s, p2p sessions max %d, public host %s",
                 self.a.http_port, self.dedicated_ports, self.a.max_p2p_sessions, self.a.public_host)

    def destroy(self, s, why):
        log.info("destroy %s (%s): %s", s.code, s.kind, why)
        self.sessions.pop(s.code, None)
        for w in list(s.pipes) + ([s.ctl] if s.ctl else []):
            try:
                w.close()
            except Exception:
                pass
        for fut in s.pending.values():
            if not fut.done():
                fut.cancel()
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
            for s in list(self.sessions.values()):
                if s.kind == "p2p":
                    if now - max(s.last_host, s.created) > 20:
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
            "relay_free": self.free_p2p(),  # kept for old clients; counts free player-hosted slots
        }

    def op_host(self, body, ip):
        mine = sum(1 for s in self.sessions.values() if s.kind == "p2p" and s.owner == ip)
        if mine >= 2 and ip not in ("127.0.0.1", "::1"):
            return 409, {"error": "you already host two sessions"}
        wait = self.cooldown_left(self.host_last, ip, self.a.host_cooldown)
        if wait > 0:
            return 429, {"error": "wait %ds before hosting again" % max(1, int(wait + 0.999))}
        if self.free_p2p() <= 0:
            return 409, {"error": "no player-hosted slots free"}
        s = Session("p2p", new_code(self.sessions), clean_name(body.get("name", ""), "P2P game"),
                    bool(body.get("private")), clamp_max(body.get("max"), 8, self.a.max_p2p_players), 0)
        s.owner = ip
        s.ready = True
        self.sessions[s.code] = s
        self.host_last[ip] = time.time()
        log.info("p2p session %s for %s", s.code, ip)
        # host/port are zero: nothing is reachable directly any more, the host opens /h/<code> and joiners use /g/<code>
        return 200, {"code": s.code, "token": s.token, "host": self.a.public_host, "port": 0, "tunnel": "/g/h/" + s.code}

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
        log.info("spawn dedicated %s on 127.0.0.1:%d: %s", code, port, " ".join(cmd[:4]))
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
        return 200, {"host": self.a.public_host, "port": 0, "path": "/g/" + s.code, "kind": s.kind, "name": s.name, "protocol": PROTOCOL}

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

    CORS = (b"Access-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
            b"Access-Control-Allow-Headers: Content-Type\r\nAccess-Control-Max-Age: 600\r\n")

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
            proxied_ip = hdr.get("x-real-ip", "").strip() if peer_ip in ("127.0.0.1", "::1") else ""
            ip = proxied_ip or peer_ip
            path = target.split("?")[0]
            if path.startswith("/g/"):
                path = path[2:]  # nginx's `location /g/` may or may not strip its own prefix: accept both
            if path.startswith("/h/") or JOINER_PATH.fullmatch(path):
                if self.limited(ip):
                    plain(writer, 429, "slow down")
                    await writer.drain()
                    writer.close()
                    return
                await self.on_tunnel(reader, writer, path, hdr, head, ip)  # owns the connection from here
                return
            if method == "OPTIONS":  # CORS preflight from the web build
                writer.write(b"HTTP/1.1 204 No Content\r\n" + self.CORS + b"Content-Length: 0\r\nConnection: close\r\n\r\n")
                await writer.drain()
                writer.close()
                return
            n = int(hdr.get("content-length", "0") or 0)
            if n > 8192:
                raise ValueError("body too large")
            raw = await asyncio.wait_for(reader.readexactly(n), 5) if n else b""
            body = json.loads(raw) if raw else {}
            is_direct_loopback = (peer_ip in ("127.0.0.1", "::1")) and (not proxied_ip)
            if self.limited(ip):
                code, out = 429, {"error": "slow down"}
            else:
                code, out = self.route(method, path, body, ip, is_direct_loopback)
        except Exception as e:  # malformed request
            log.debug("bad request from %s: %r", ip, e)
            code, out = 400, {"error": "bad request"}
        data = json.dumps(out).encode()
        writer.write(b"HTTP/1.1 %d X\r\nContent-Type: application/json\r\n" % code + self.CORS
                     + b"Content-Length: %d\r\nConnection: close\r\n\r\n" % len(data) + data)
        try:
            await writer.drain()
        finally:
            writer.close()

    # ---- tunnels ----
    async def on_tunnel(self, reader, writer, path, hdr, head, ip):
        parts = path.strip("/").split("/")  # [CODE] (joiner) | ["h", CODE] | ["h", CODE, ID]
        if parts[0] != "h":
            parts = ["g"] + parts
        try:
            s = self.sessions.get(parts[1].upper()) if len(parts) >= 2 else None
            if s is None:
                plain(writer, 404, "no such game")
            elif parts[0] == "g" and len(parts) == 2:
                await self.tunnel_joiner(s, reader, writer, hdr, head, ip)
                return
            elif parts[0] == "h" and s.kind == "p2p" and hdr.get("x-terra-token") and secrets.compare_digest(
                    hdr["x-terra-token"], s.token):
                if len(parts) == 2:
                    await self.tunnel_control(s, reader, writer)
                    return
                if len(parts) == 3 and parts[2].isdigit():
                    await self.tunnel_data(s, int(parts[2]), reader, writer)
                    return
                plain(writer, 404, "not found")
            else:
                plain(writer, 403, "forbidden")
            await writer.drain()
        except Exception as e:
            log.debug("tunnel error from %s: %r", ip, e)
        try:
            writer.close()
        except Exception:
            pass

    async def tunnel_joiner(self, s, reader, writer, hdr, head, ip):
        if "upgrade" not in hdr.get("connection", "").lower():
            plain(writer, 400, "websocket upgrade required")
        elif not s.ready:
            plain(writer, 425, "server is starting, retry in a moment")
        elif s.players >= s.max_players:
            plain(writer, 409, "game is full")
        elif len(s.pipes) >= MAX_STREAMS or s.ip_conns.get(ip, 0) >= MAX_STREAMS_PER_IP:
            plain(writer, 429, "too many connections")
        else:
            s.ip_conns[ip] = s.ip_conns.get(ip, 0) + 1
            try:
                if s.kind == "dedicated":
                    try:
                        gr, gw = await asyncio.wait_for(asyncio.open_connection("127.0.0.1", s.port), 3)
                    except (OSError, asyncio.TimeoutError):
                        plain(writer, 503, "game server not reachable")
                        await writer.drain()
                        writer.close()
                        return
                    done = None
                else:  # player-hosted: ask the host to open a data tunnel for this joiner
                    if s.ctl is None:
                        plain(writer, 503, "host not connected")
                        await writer.drain()
                        writer.close()
                        return
                    cid = s.next_cid
                    s.next_cid = (s.next_cid % 65535) + 1
                    fut = asyncio.get_running_loop().create_future()
                    s.pending[cid] = fut
                    try:
                        s.ctl.write(b"J %d\n" % cid)
                        await s.ctl.drain()
                        gr, gw, done = await asyncio.wait_for(fut, 8)
                    except (OSError, asyncio.TimeoutError, asyncio.CancelledError):
                        plain(writer, 504, "the host did not answer")
                        await writer.drain()
                        writer.close()
                        return
                    finally:
                        s.pending.pop(cid, None)
                s.pipes.update((writer, gw))
                gw.write(head)  # the joiner's request, unchanged: the game server answers the handshake itself
                try:
                    await pipe(reader, writer, gr, gw)
                finally:
                    s.pipes.discard(writer)
                    s.pipes.discard(gw)
                    if done is not None and not done.done():
                        done.set_result(True)
            finally:
                n = s.ip_conns.get(ip, 1) - 1
                if n > 0:
                    s.ip_conns[ip] = n
                else:
                    s.ip_conns.pop(ip, None)
            return
        await writer.drain()
        writer.close()

    async def tunnel_control(self, s, reader, writer):
        writer.write(UPGRADE_101 + b"R\n")
        await writer.drain()
        if s.ctl is not None:
            try:
                s.ctl.close()
            except Exception:
                pass
        s.ctl = writer
        s.last_host = time.time()
        log.info("session %s host connected", s.code)
        try:
            while True:
                line = await asyncio.wait_for(reader.readline(), 15)
                if not line:
                    break
                s.last_host = time.time()
                if line.strip() == b"P":
                    writer.write(b"P\n")
                    await writer.drain()
        except (OSError, asyncio.TimeoutError, asyncio.CancelledError):
            pass
        finally:
            if s.ctl is writer:
                s.ctl = None
                log.info("session %s host control lost", s.code)
            writer.close()

    async def tunnel_data(self, s, cid, reader, writer):
        fut = s.pending.get(cid)
        if fut is None or fut.done():
            plain(writer, 404, "no such joiner")
            await writer.drain()
            writer.close()
            return
        writer.write(UPGRADE_101)
        await writer.drain()
        done = asyncio.get_running_loop().create_future()
        fut.set_result((reader, writer, done))
        await done  # the joiner's task pipes through us; hold the connection until it is finished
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
    sv.add_argument("--dedicated-ports", default="7771-7772", help="loopback TCP, one per dedicated server (the cap)")
    sv.add_argument("--max-p2p-sessions", type=int, default=8, help="player-hosted sessions the lobby will carry at once")
    sv.add_argument("--relay-ports", default="", help=argparse.SUPPRESS)  # old option, ignored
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
            print("%-6s %-9s tcp/%-5d %2d/%-2d pid=%-7s %s" % (s["code"], s["kind"], s["port"], s["players"], s["max"], s["pid"], s["name"]))
        l = http_json(a.url + "/list")
        print("free: dedicated %d/%d, player-hosted %d" % (l["dedicated_free"], l["dedicated_max"], l["relay_free"]))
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
