class_name RelayAgent
extends Node
# Host side of the VPS relay. The host's ENet server listens privately on 127.0.0.1:local_port.
# This agent keeps an outbound UDP "uplink" to the relay's public port and tunnels each remote
# joiner's datagrams to the local server through a dedicated local socket, so ENet sees one
# distinct peer per joiner and needs no modification. See server/terra_lobby.py for the wire format.

signal ready_up
signal lost

const T_HELLO := 1
const T_DATA := 2
const T_PING := 3
const T_GONE := 4
const DEAD_AFTER := 15.0

var acked := false
var _up := PacketPeerUDP.new()
var _hello := PackedByteArray()
var _local_port := 0
var _clients := {}  # cid -> PacketPeerUDP
var _last_ack := 0.0
var _next_ping := 0.0
var _next_hello := 0.0
var _dead := false

func start(host: String, port: int, token_hex: String, local_port: int) -> Error:
	_local_port = local_port
	_hello = PackedByteArray([T_HELLO])
	_hello.append_array(token_hex.hex_decode())
	var err := _up.connect_to_host(host, port)
	_last_ack = _now()
	return err

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _process(_d: float) -> void:
	if _dead:
		return
	var now := _now()
	if not acked:
		if now >= _next_hello:
			_up.put_packet(_hello)
			_next_hello = now + 0.5
	elif now >= _next_ping:
		_up.put_packet(PackedByteArray([T_PING]))
		_next_ping = now + 3.0

	while _up.get_available_packet_count() > 0:
		var pkt := _up.get_packet()
		if pkt.is_empty():
			continue
		match pkt[0]:
			T_HELLO:
				_last_ack = now
				if not acked:
					acked = true
					ready_up.emit()
			T_PING:
				_last_ack = now
			T_DATA:
				if pkt.size() > 3:
					_last_ack = now
					var cid := (pkt[1] << 8) | pkt[2]
					var c: PacketPeerUDP = _clients.get(cid)
					if c == null:
						c = PacketPeerUDP.new()
						c.connect_to_host("127.0.0.1", _local_port)
						_clients[cid] = c
					c.put_packet(pkt.slice(3))
			T_GONE:
				if pkt.size() >= 3:
					_drop((pkt[1] << 8) | pkt[2])

	for cid in _clients:
		var c: PacketPeerUDP = _clients[cid]
		while c.get_available_packet_count() > 0:
			var out := PackedByteArray([T_DATA, cid >> 8, cid & 255])
			out.append_array(c.get_packet())
			_up.put_packet(out)

	if now - _last_ack > DEAD_AFTER:
		_dead = true
		lost.emit()

func _drop(cid: int) -> void:
	var c: PacketPeerUDP = _clients.get(cid)
	if c:
		c.close()
		_clients.erase(cid)

func stop() -> void:
	_dead = true
	for cid in _clients.keys():
		_drop(cid)
	_up.close()
