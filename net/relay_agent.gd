class_name RelayAgent
extends Node
# Host side of the lobby tunnel. The host's WebSocket server listens privately on 127.0.0.1:local_port.
# This agent keeps ONE outbound control connection to the lobby (GET /g/h/<code>, upgraded to raw bytes), and for
# every joiner the lobby announces ("J <id>") opens a data connection back (GET /g/h/<code>/<id>) and pipes it into
# the local server. The lobby pipes the joiner's own WebSocket handshake and frames through, so the local server
# talks to the joiner directly and needs no modification. Nothing inbound is ever needed, the host can sit behind NAT.
# Desktop only: a browser cannot open raw sockets. See server/terra_lobby.py for the other end.

signal ready_up
signal lost

const DEAD_AFTER := 15.0
const PING_EVERY := 3.0
const CONNECT_TIMEOUT := 8.0

# One outbound HTTP/1.1 Upgrade connection: TCP, then TLS when the lobby is https, then the upgrade request,
# then raw bytes both ways. Call poll() every frame.
class Conn:
	var tcp := StreamPeerTCP.new()
	var tls: StreamPeerTLS
	var stream: StreamPeer
	var opened := false  # got the 101, stream is raw now
	var failed := false
	var buf := PackedByteArray()  # bytes after the 101 that arrived with it
	var _head := PackedByteArray()
	var _sent := false
	var _request := PackedByteArray()
	var _host := ""
	var _tls_on := false
	var _t0 := Time.get_ticks_msec()
	var tls_options: TLSOptions

	func start(host: String, addr: String, port: int, use_tls: bool, path: String, token: String, tls_opts: TLSOptions = null) -> Error:
		_host = host
		_tls_on = use_tls
		tls_options = tls_opts if tls_opts != null else TLSOptions.client()
		_request = ("GET %s HTTP/1.1\r\nHost: %s\r\nConnection: Upgrade\r\nUpgrade: terra-tunnel\r\nX-Terra-Token: %s\r\n\r\n"
				% [path, host, token]).to_utf8_buffer()
		return tcp.connect_to_host(addr, port) # `host` is only for the Host header and the certificate name

	func poll() -> void:
		if failed or opened:
			return
		if Time.get_ticks_msec() - _t0 > CONNECT_TIMEOUT * 1000.0:
			failed = true
			return
		tcp.poll()
		match tcp.get_status():
			StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE:
				failed = true
				return
			StreamPeerTCP.STATUS_CONNECTING:
				return
		if stream == null:
			if _tls_on:
				tls = StreamPeerTLS.new()
				if tls.connect_to_stream(tcp, _host, tls_options) != OK:
					failed = true
					return
				stream = tls
			else:
				stream = tcp
		if _tls_on:
			tls.poll()
			match tls.get_status():
				StreamPeerTLS.STATUS_ERROR, StreamPeerTLS.STATUS_ERROR_HOSTNAME_MISMATCH, StreamPeerTLS.STATUS_DISCONNECTED:
					failed = true
					return
				StreamPeerTLS.STATUS_HANDSHAKING:
					return
		if not _sent:
			stream.put_data(_request)
			_sent = true
		var n := stream.get_available_bytes()
		if n > 0:
			_head.append_array(stream.get_data(n)[1])
			var end := _find_head_end(_head)
			if end >= 0:
				var line := _head.slice(0, mini(_head.size(), 24)).get_string_from_ascii()
				if not line.begins_with("HTTP/1.1 101"):
					failed = true
					return
				buf = _head.slice(end)
				opened = true

	static func _find_head_end(b: PackedByteArray) -> int:
		for i in range(0, b.size() - 3):
			if b[i] == 13 and b[i + 1] == 10 and b[i + 2] == 13 and b[i + 3] == 10:
				return i + 4
		return -1

	# raw bytes that arrived (call only once opened); returns empty when none or when the stream ended
	func read() -> PackedByteArray:
		var out := buf
		buf = PackedByteArray()
		if stream == null:
			return out
		if _tls_on:
			tls.poll()
			if tls.get_status() != StreamPeerTLS.STATUS_CONNECTED:
				failed = true
				return out
		else:
			tcp.poll()
			if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				failed = true
				return out
		var n := stream.get_available_bytes()
		if n > 0:
			out.append_array(stream.get_data(n)[1])
		return out

	func write(data: PackedByteArray) -> void:
		if stream != null and not failed:
			stream.put_data(data)

	func close() -> void:
		failed = true
		if tls != null:
			tls.disconnect_from_stream()
		tcp.disconnect_from_host()

# one joiner: the data connection to the lobby and the loopback connection to our own server
class Pair:
	var up: Conn
	var local := StreamPeerTCP.new()
	var dead := false

var acked := false
var tls_options: TLSOptions # set by the caller before start(); null = system trust store
var _host := ""
var _addr := "" # resolved once, IPv4 preferred: a host with no IPv6 route must not be handed an AAAA record first
var _port := 0
var _tls := false
var _code := ""
var _token := ""
var _local_port := 0
var _ctl: Conn
var _ctl_in := ""
var _pairs: Array[Pair] = []
var _last_ack := 0.0
var _next_ping := 0.0
var _dead := false

func start(lobby_url: String, code: String, token: String, local_port: int) -> Error:
	_code = code
	_token = token
	_local_port = local_port
	var u := lobby_url.strip_edges()
	_tls = u.begins_with("https://")
	u = u.trim_prefix("https://").trim_prefix("http://").trim_suffix("/")
	_host = u.get_slice(":", 0)
	_port = int(u.get_slice(":", 1)) if ":" in u else (443 if _tls else 80)
	_addr = IP.resolve_hostname(_host, IP.TYPE_IPV4)
	if _addr == "":
		_addr = IP.resolve_hostname(_host, IP.TYPE_ANY)
	if _addr == "":
		return ERR_CANT_RESOLVE
	_ctl = Conn.new()
	_last_ack = _now()
	return _ctl.start(_host, _addr, _port, _tls, "/g/h/" + _code, _token, tls_options)

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _process(_d: float) -> void:
	if _dead:
		return
	var now := _now()
	_ctl.poll()
	if _ctl.failed:
		_die()
		return
	if _ctl.opened:
		var data := _ctl.read()
		if _ctl.failed:
			_die()
			return
		if not data.is_empty():
			_ctl_in += data.get_string_from_utf8()
			while "\n" in _ctl_in:
				var line := _ctl_in.get_slice("\n", 0).strip_edges()
				_ctl_in = _ctl_in.substr(_ctl_in.find("\n") + 1)
				_on_line(line, now)
		if acked and now >= _next_ping:
			_ctl.write("P\n".to_utf8_buffer())
			_next_ping = now + PING_EVERY
	if now - _last_ack > DEAD_AFTER:
		_die()
		return
	for p in _pairs:
		_pump(p)
	_pairs = _pairs.filter(func(p): return not p.dead)

func _on_line(line: String, now: float) -> void:
	_last_ack = now
	if line == "R":
		if not acked:
			acked = true
			ready_up.emit()
	elif line.begins_with("J "):
		var id := line.substr(2).to_int()
		var p := Pair.new()
		p.up = Conn.new()
		if p.up.start(_host, _addr, _port, _tls, "/g/h/%s/%d" % [_code, id], _token, tls_options) == OK:
			_pairs.append(p)

func _pump(p: Pair) -> void:
	p.up.poll()
	if p.up.failed:
		_close_pair(p)
		return
	if not p.up.opened:
		return
	if p.local.get_status() == StreamPeerTCP.STATUS_NONE:
		p.local.connect_to_host("127.0.0.1", _local_port)
	p.local.poll()
	match p.local.get_status():
		StreamPeerTCP.STATUS_ERROR:
			_close_pair(p)
			return
		StreamPeerTCP.STATUS_CONNECTED:
			var from_up := p.up.read()
			if p.up.failed:
				_close_pair(p)
				return
			if not from_up.is_empty():
				p.local.put_data(from_up)
			var n := p.local.get_available_bytes()
			if n > 0:
				p.up.write(p.local.get_data(n)[1])
		_:
			pass # still connecting; bytes from the lobby wait in the socket

func _close_pair(p: Pair) -> void:
	p.dead = true
	p.up.close()
	p.local.disconnect_from_host()

func _die() -> void:
	if _dead:
		return
	_dead = true
	stop()
	lost.emit()

func stop() -> void:
	_dead = true
	for p in _pairs:
		_close_pair(p)
	_pairs.clear()
	if _ctl != null:
		_ctl.close()
