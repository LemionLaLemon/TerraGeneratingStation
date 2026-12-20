extends Node
# Multiplayer facade (autoload "Net"). Everything here is UI-free.
#
# Coroutines (talk to the lobby, so `await` them):
#   var code := await Net.host(private := false, lobby_name := "", max_count := 8)  # 5-char code, "" on failure
#   var err  := await Net.join("AB3DE")      # code or "ip:port"; OK or an Error, see Net.last_error
#   var d    := await Net.list()             # {protocol, servers:[{code,kind,name,players,max,ready,age}], dedicated_free, ...}
#   var code := await Net.create_dedicated(private := false, lobby_name := "", max_count := 20)  # VPS slot, then join(code)
# Plain calls:
#   Net.leave(reason := "left")
#   Net.set_player_name("Dana")  -> String   # max 32 chars, saved in settings
#   Net.has_player_name() -> bool            # false until the player has set one (default is "Operator")
#   Net.display_name(id := -1)               # name as the lobby sees it ("Dana (2)" if duplicated)
#   Net.chat("text")                         # lobby-wide only, 200 chars, flood-limited by the server
#   Net.is_online(), Net.local_id(), Net.player_count()
# State: role, code, last_error, lobby_url, player_name, game_name, max_players, players {id: {name}},
#   dedicated, chat_log [{id,name,text,system}] (client side only, last 200)
# Signals: hosted, joined, join_failed, left, players_changed, state_synced, chat_received.
# Limits: P2P 2..64 players, VPS dedicated 2..20, names (player and lobby) 32 chars.
#
# Roles: OFFLINE (singleplayer, simulates locally) / HOST (p2p, simulates, others join through the
# VPS relay) / CLIENT (mirrors the server's Plant, sends Plant.command() to it) / DEDICATED
# (headless: `godot --headless -- --server ...`, see _parse_args and the docs).
# Only the server can emit system chat lines (_rpc_chat_msg is "authority"); clients send text only.
# Transport: WebSocket (WebSocketMultiplayerPeer) everywhere, so the web build can play too. Joiners connect to
# wss://<lobby>/g/<code> and the lobby (server/terra_lobby.py) pipes them to the dedicated server or, for a player-hosted
# game, through the host's outbound tunnel (net/relay_agent.gd). TLS is the lobby's nginx. A browser can join and run
# dedicated games but cannot host (no listening sockets). WebSocket is TCP: every RPC is effectively reliable.

signal hosted(code: String)
signal joined
signal join_failed(reason: String)
signal left(reason: String)
signal players_changed
signal state_synced # first full snapshot received (clients)
signal chat_received(sender_id: int, sender_name: String, text: String, is_system: bool)

const PlantSyncScript := preload("res://net/plant_sync.gd")
const RelayAgentScript := preload("res://net/relay_agent.gd")
const FoxAvatarScript := preload("res://net/fox_avatar.gd")

enum Role { OFFLINE, HOST, CLIENT, DEDICATED }

const PROTOCOL := 5 # 5: movement audit (_rpc_setback); 4: button press relay (Plant._rpcBtn); 3: WebSocket transport
const DEFAULT_LOBBY := "https://terra-lobby.interatom.online"
const SYNC_HZ := 30.0
const POSE_HZ := 30.0 # TCP carries it all, so a stall delivers late, never lost; a higher rate keeps remote avatars from stepping
const HELLO_TIMEOUT := 5.0
const WS_BUFFER := 4 * 1024 * 1024 # bytes; a full plant snapshot must fit in one packet
const JOIN_TIMEOUT := 15.0
const HEARTBEAT_S := 5.0
const MIN_PLAYERS := 2
const MAX_PLAYERS_P2P := 64       # host's machine and upload are the real limit
const MAX_PLAYERS_DEDICATED := 20 # VPS servers
const NAME_LEN := 32              # lobby names and player names
const CHAT_LEN := 200
const CHAT_LOG := 200             # lines kept on the client
const CHAT_BURST := 5.0           # server-side flood limit: 5 messages, then 1 per second

var role: Role = Role.OFFLINE
var code := ""
var last_error := ""
var lobby_url := DEFAULT_LOBBY
var player_name := ""
var max_players := 8   # limit of the session you are in / about to host
var game_name := ""    # name shown in list() for the session you are in
var players := {}   # peer id -> {"name": String}; the dedicated server itself is not listed
var dedicated := false
var chat_log: Array = []  # [{id, name, text, system}] kept on THIS client only; cleared on leave
var _chat_bucket := {}    # server: peer id -> [tokens, last_time]

var _sync
var _synced_peers := {}  # server: peers that completed the handshake
var _token := ""
var _relay
var _hb: Timer
var _hb_fail := 0
var _hb_busy := false
var _sync_accum := 0.0
var _pose_accum := 0.0
var _poses := {}
var _avatars := {}
var _avatar_root: Node3D
var _join_serial := 0
signal _join_done(ok: bool, reason: String)

func _init() -> void:
	dedicated = OS.get_cmdline_user_args().has("--server")

var _prof # net_profiler.gd, only when TERRA_PROFILE is set

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.has_environment("TERRA_PROFILE"):
		_prof = load("res://net/net_profiler.gd").new()
		add_child(_prof)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(func(): _join_done.emit(false, "could not reach the server"))
	multiplayer.server_disconnected.connect(func(): leave("the host closed the game"))
	var args := _parse_args()
	lobby_url = str(args.get("lobby", OS.get_environment("TERRA_LOBBY") if OS.has_environment("TERRA_LOBBY") else DEFAULT_LOBBY)).rstrip("/")
	player_name = clean_name(str(Settings.get_setting("Net", "Name", "Operator")), "Operator") if not dedicated else "server"
	if dedicated:
		_start_dedicated.call_deferred(args)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if role != Role.OFFLINE:
			leave("quit")

static func _parse_args() -> Dictionary:
	# `--key value` and bare `--flag` after the `--` separator.
	var out := {}
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		if a[i].begins_with("--"):
			var k := a[i].substr(2)
			if i + 1 < a.size() and not a[i + 1].begins_with("--"):
				out[k] = a[i + 1]
				i += 1
			else:
				out[k] = true
		i += 1
	return out

func get_sync():
	if _sync == null:
		_sync = PlantSyncScript.new()
	return _sync

func is_online() -> bool:
	return role != Role.OFFLINE

func local_id() -> int:
	return multiplayer.get_unique_id()

# ---------------------------------------------------------------- public API

func list() -> Dictionary:
	var r := await _http("GET", "/list")
	if not r.ok:
		last_error = r.error
		return {}
	return r.data

static func clean_name(n: String, fallback: String) -> String:
	var out := ""
	for ch in n.strip_edges():
		out += " " if ch.unicode_at(0) < 32 else ch
	out = out.strip_edges().substr(0, NAME_LEN)
	return out if out != "" else fallback

func host(private := false, lobby_name := "", max_count := 8) -> String:
	# lobby_name is what list() shows (default "<you>'s game"); max_count is the player limit
	# including the host, clamped to MIN_PLAYERS..MAX_PLAYERS.
	if role != Role.OFFLINE:
		last_error = "already in a session"
		return ""
	last_error = ""
	if OS.has_feature("web"):
		last_error = "a browser cannot host a game, join one or start a dedicated server"
		return ""
	max_players = clampi(max_count, MIN_PLAYERS, MAX_PLAYERS_P2P)
	game_name = clean_name(lobby_name, "%s's game" % player_name)
	var peer := WebSocketMultiplayerPeer.new()
	var local_port := _open_local_server(peer)
	if local_port == 0:
		last_error = "could not open a local server port"
		return ""
	if not await _register_relay(local_port, private, game_name, max_players):
		peer.close()
		return ""
	multiplayer.multiplayer_peer = peer
	role = Role.HOST
	players = {1: {"name": player_name}}
	_begin_session()
	hosted.emit(code)
	return code

func create_dedicated(private := false, lobby_name := "", max_count := MAX_PLAYERS_DEDICATED) -> String:
	# Ask the VPS to spin up one of its (max 2) dedicated servers. Returns the join code.
	last_error = ""
	var r := await _http("POST", "/dedicated", {"private": private, "name": clean_name(lobby_name, "Dedicated"),
			"max": clampi(max_count, MIN_PLAYERS, MAX_PLAYERS_DEDICATED)})
	if not r.ok:
		last_error = r.error
		return ""
	return r.data.get("code", "")

func join(target: String) -> Error:
	# `target` is a 5-char code, or "ip:port" for a direct connection (LAN / testing).
	if role != Role.OFFLINE:
		last_error = "already in a session"
		return ERR_ALREADY_IN_USE
	last_error = ""
	target = target.strip_edges()
	var url := ""
	var c := target.to_upper()
	if ":" in target:
		url = "ws://" + target # direct connection to a server's own port (LAN / testing)
	else:
		if c.length() != 5:
			last_error = "codes are 5 characters"
			join_failed.emit(last_error)
			return ERR_INVALID_PARAMETER
		var deadline := Time.get_ticks_msec() + 60000
		while true:
			var r := await _http("GET", "/join/" + c)
			if r.ok:
				url = lobby_url.replace("https://", "wss://").replace("http://", "ws://") + str(r.data.get("path", "/g/" + c))
				if int(r.data.get("protocol", PROTOCOL)) != PROTOCOL:
					last_error = "game version mismatch"
					join_failed.emit(last_error)
					return ERR_UNAVAILABLE
				break
			if r.status == 425 and Time.get_ticks_msec() < deadline: # dedicated server still booting
				await get_tree().create_timer(1.5).timeout
				continue
			last_error = r.error
			join_failed.emit(last_error)
			return ERR_CANT_CONNECT
	var peer := WebSocketMultiplayerPeer.new()
	_size_buffers(peer)
	var err := peer.create_client(url, tls_options())
	if err != OK:
		last_error = "connect failed (%d)" % err
		join_failed.emit(last_error)
		return err
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT
	code = c if ":" not in target else target
	_join_serial += 1
	var serial := _join_serial
	get_tree().create_timer(JOIN_TIMEOUT).timeout.connect(func():
		if serial == _join_serial:
			_join_done.emit(false, "timed out connecting"))
	var res = await _join_done
	_join_serial += 1
	if not res[0]:
		last_error = res[1]
		_teardown()
		join_failed.emit(last_error)
		return ERR_CANT_CONNECT
	joined.emit()
	return OK

func leave(reason := "left") -> void:
	if role == Role.OFFLINE:
		return
	if _token != "" and code != "":
		_http("POST", "/close", {"code": code, "token": _token}, 3.0) # fire and forget
	_teardown()
	left.emit(reason)

func set_player_name(n: String) -> String:
	# Sets (and saves) your username, max 32 chars. Works before or during a session.
	# Returns the cleaned name. The server may add " (2)" if someone already uses it.
	player_name = clean_name(n, "Operator")
	if not dedicated:
		Settings.save_setting("Net", "Name", player_name)
	if role == Role.HOST:
		players[1]["name"] = _unique_name(player_name, 1)
		_broadcast_players()
	elif role == Role.CLIENT and multiplayer.get_unique_id() != 1:
		_rpc_rename.rpc_id(1, player_name)
	return player_name

func has_player_name() -> bool:
	# True once the player has chosen a name (saved in settings). Until then player_name is just "Operator".
	return not dedicated and str(Settings.get_setting("Net", "Name", "")).strip_edges() != ""

func display_name(id: int = -1) -> String:
	# Name as the lobby sees it (after de-duplication). Defaults to you.
	if id == -1:
		id = multiplayer.get_unique_id()
	return str(players.get(id, {}).get("name", player_name))

func chat(text: String) -> void:
	# Announce to everyone in the lobby (no private messages). Ignored when offline.
	text = clean_chat(text)
	if text == "" or role == Role.OFFLINE:
		return
	if multiplayer.is_server():
		_server_chat(1, text)
	else:
		_rpc_chat.rpc_id(1, text)

static func clean_chat(t: String) -> String:
	var out := ""
	for ch in t:
		out += " " if ch.unicode_at(0) < 32 else ch
	return out.strip_edges().substr(0, CHAT_LEN)

func player_count() -> int:
	return players.size()

# ---------------------------------------------------------------- hosting internals

static func tls_options() -> TLSOptions:
	# System trust store, unless TERRA_LOBBY_CA points at a PEM (a self-hosted lobby with its own certificate)
	if OS.has_environment("TERRA_LOBBY_CA"):
		var cert := X509Certificate.new()
		if cert.load(OS.get_environment("TERRA_LOBBY_CA")) == OK:
			return TLSOptions.client(cert)
	return TLSOptions.client()

func _size_buffers(peer: WebSocketMultiplayerPeer) -> void:
	peer.inbound_buffer_size = WS_BUFFER
	peer.outbound_buffer_size = WS_BUFFER
	peer.max_queued_packets = 8192

func _open_local_server(peer: WebSocketMultiplayerPeer) -> int:
	_size_buffers(peer)
	for _i in 30: # private, on loopback; remote players come in through the lobby tunnel
		var port := randi_range(20000, 45000)
		if peer.create_server(port, "127.0.0.1") == OK:
			return port
	return 0

func _register_relay(local_port: int, private: bool, game_name: String, maxp: int) -> bool:
	var r := await _http("POST", "/host", {"private": private, "name": game_name, "max": maxp})
	if not r.ok:
		last_error = r.error
		return false
	code = r.data.code
	_token = r.data.token
	_relay = RelayAgentScript.new()
	_relay.tls_options = tls_options()
	add_child(_relay)
	if _relay.start(lobby_url, code, _token, local_port) != OK:
		last_error = "could not open the relay uplink"
		_free_relay()
		return false
	_relay.lost.connect(func():
		if dedicated:
			print("[server] relay connection lost, shutting down")
			get_tree().quit(4)
		else:
			leave("lost the relay connection"))
	for _i in 80: # up to 8 s for the lobby to accept the control tunnel
		if _relay.acked:
			return true
		await get_tree().create_timer(0.1).timeout
	last_error = "the lobby did not accept the host tunnel"
	_http("POST", "/close", {"code": code, "token": _token}, 3.0)
	_free_relay()
	_token = ""
	code = ""
	return false

func _free_relay() -> void:
	if _relay:
		_relay.stop()
		_relay.queue_free()
		_relay = null

func _begin_session() -> void:
	get_sync() # build the schema before anyone asks
	_sync.delta() # prime the baseline
	_synced_peers.clear()
	_sync_accum = 0.0
	_start_heartbeat()

func _start_dedicated(args: Dictionary) -> void:
	max_players = clampi(int(args.get("max", 20)), MIN_PLAYERS, MAX_PLAYERS_P2P)
	lobby_url = str(args.get("lobby", lobby_url)).rstrip("/")
	game_name = clean_name(str(args.get("name", "Dedicated")), "Dedicated")
	var name_ := game_name
	var peer := WebSocketMultiplayerPeer.new()
	_size_buffers(peer)
	var direct: bool = args.has("direct") or not args.has("lobby")
	if direct:
		var port := int(args.get("port", 7777))
		var managed: bool = args.has("code") and args.has("token") # spawned by the VPS manager: only it may connect
		var err := peer.create_server(port, "127.0.0.1" if managed else "*")
		if err != OK:
			push_error("cannot listen on tcp/%d (error %d)" % [port, err])
			get_tree().quit(2)
			return
		if managed:
			code = str(args.code).to_upper()
			_token = str(args.token)
		print("[server] listening on tcp/%d%s" % [port, " as %s" % code if code != "" else " (no lobby, connect with ip:port)"])
	else:
		var lp := _open_local_server(peer)
		if lp == 0 or not await _register_relay(lp, bool(args.get("private", false)), name_, max_players):
			push_error("cannot register with the lobby at %s: %s" % [lobby_url, last_error])
			get_tree().quit(3)
			return
		print("[server] JOIN CODE: %s (relayed via %s)" % [code, lobby_url])
	multiplayer.multiplayer_peer = peer
	role = Role.DEDICATED
	players = {}
	_begin_session()
	print("[server] plant schema %s (%d values)" % [_sync.schema_hash.substr(0, 8), _sync.slot_count()])
	hosted.emit(code)

func _start_heartbeat() -> void:
	if _token == "" or code == "":
		return
	if _hb == null:
		_hb = Timer.new()
		_hb.wait_time = HEARTBEAT_S
		_hb.timeout.connect(_heartbeat)
		add_child(_hb)
	_hb_fail = 0
	_hb.start()
	_heartbeat()

func _heartbeat() -> void:
	if _token == "" or _hb_busy:
		return
	_hb_busy = true
	var r := await _http("POST", "/heartbeat", {"code": code, "token": _token, "players": players.size()}, 4.0)
	_hb_busy = false
	if r.ok:
		_hb_fail = 0
	elif role == Role.DEDICATED and (r.status == 404 or (r.status == 0 and (_hb_fail + 1) * HEARTBEAT_S > 45.0)):
		print("[server] lobby dropped this session, shutting down")
		get_tree().quit(0)
	else:
		_hb_fail += 1

func _teardown() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new() # null makes is_server() error
	_free_relay()
	if _hb:
		_hb.stop()
	role = Role.OFFLINE
	code = ""
	_token = ""
	players = {}
	_synced_peers.clear()
	_poses.clear()
	_move.clear()
	chat_log.clear()
	_chat_bucket.clear()
	_clear_avatars()
	players_changed.emit()

# ---------------------------------------------------------------- handshake

func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server():
		return
	get_tree().create_timer(HELLO_TIMEOUT).timeout.connect(func():
		if role != Role.OFFLINE and multiplayer.is_server() and not _synced_peers.has(id) \
				and id in multiplayer.get_peers():
			multiplayer.multiplayer_peer.disconnect_peer(id))

func _on_connected_to_server() -> void:
	_rpc_hello.rpc_id(1, PROTOCOL, get_sync().schema_hash, player_name)

func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	_synced_peers.erase(id)
	_poses.erase(id)
	_move.erase(id)
	_chat_bucket.erase(id)
	if players.has(id):
		var gone: String = players[id]["name"]
		players.erase(id)
		_broadcast_players()
		_server_system("%s left" % gone)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(proto: int, schema: String, pname: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	var why := ""
	if proto != PROTOCOL:
		why = "network protocol mismatch (server %d, you %d)" % [PROTOCOL, proto]
	elif schema != get_sync().schema_hash:
		why = "game version mismatch (plant layout differs); update the game"
	elif players.size() >= max_players:
		why = "game is full"
	if why != "":
		_rpc_rejected.rpc_id(id, why)
		get_tree().create_timer(0.5).timeout.connect(func():
			if role != Role.OFFLINE and id in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	players[id] = {"name": _unique_name(clean_name(pname, "Operator"), id)}
	_synced_peers[id] = true
	var snap: Array = _sync.full()
	_rpc_welcome.rpc_id(id, players, snap[0], snap[1])
	_broadcast_players()
	_server_system("%s joined" % players[id]["name"])

@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason: String) -> void:
	_join_done.emit(false, reason)

@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(plist: Dictionary, nums: PackedFloat32Array, vars: Array) -> void:
	get_sync().apply_full(nums, vars)
	players = plist
	_join_done.emit(true, "")
	players_changed.emit()
	state_synced.emit()

func _broadcast_players() -> void:
	for id in _synced_peers:
		_rpc_players.rpc_id(id, players)
	players_changed.emit()
	_heartbeat() # tell the lobby right away so it can reap empty servers promptly

@rpc("authority", "call_remote", "reliable")
func _rpc_players(plist: Dictionary) -> void:
	players = plist
	players_changed.emit()

# ---------------------------------------------------------------- names + chat
# The server only forwards chat. It stores nothing: each client keeps its own log (chat_log),
# so leaving and rejoining starts with an empty one.

func _unique_name(n: String, id: int) -> String:
	var taken := {}
	for pid in players:
		if pid != id:
			taken[str(players[pid].get("name", "")).to_lower()] = true
	if not taken.has(n.to_lower()):
		return n
	var i := 2
	while true:
		var suffix := " (%d)" % i
		var cand := n.substr(0, NAME_LEN - suffix.length()) + suffix
		if not taken.has(cand.to_lower()):
			return cand
		i += 1
	return n

@rpc("any_peer", "call_remote", "reliable")
func _rpc_rename(n: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var old: String = players[id]["name"]
	players[id]["name"] = _unique_name(clean_name(n, "Operator"), id)
	if players[id]["name"] != old:
		_server_system("%s is now %s" % [old, players[id]["name"]])
	_broadcast_players()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_chat(text: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		_server_chat(id, clean_chat(text))

func _chat_ok(id: int) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var b: Array = _chat_bucket.get(id, [CHAT_BURST, now])
	b[0] = minf(CHAT_BURST, b[0] + (now - b[1]))
	b[1] = now
	_chat_bucket[id] = b
	if b[0] < 1.0:
		return false
	b[0] -= 1.0
	return true

func _server_chat(id: int, text: String) -> void:
	if text == "" or not _chat_ok(id):
		return
	_fan_out_chat(id, str(players.get(id, {}).get("name", "server")), text, false)

func _server_system(text: String) -> void:
	_fan_out_chat(0, "", text, true)

func _fan_out_chat(id: int, who: String, text: String, system: bool) -> void:
	for pid in _synced_peers:
		_rpc_chat_msg.rpc_id(pid, id, who, text, system)
	if not dedicated: # the host is a client too; a dedicated server keeps nothing
		_push_chat(id, who, text, system)

@rpc("authority", "call_remote", "reliable")
func _rpc_chat_msg(id: int, who: String, text: String, system: bool) -> void:
	_push_chat(id, who, clean_chat(text), system)

func _push_chat(id: int, who: String, text: String, system: bool) -> void:
	chat_log.append({"id": id, "name": who, "text": text, "system": system})
	if chat_log.size() > CHAT_LOG:
		chat_log.pop_front()
	chat_received.emit(id, who, text, system)

# ---------------------------------------------------------------- state + poses

@rpc("authority", "call_remote", "reliable", 1)
func _rpc_state(d: Array) -> void:
	if _prof:
		_prof.state(d)
	_sync.apply_delta(d)

@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_pose(pos: Vector3, yaw: float, pitch: float) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id) and pos.is_finite() and is_finite(yaw) and is_finite(pitch):
		if _move_ok(id, pos):
			_poses[id] = [pos, yaw, pitch]

# Movement is the client's own (player.gd walks locally, so it never waits for the server); the server only audits it.
# Each player has a distance budget that refills at MOVE_BUDGET_MPS (walking is 4 m/s) up to MOVE_BUDGET_CAP, so a lag
# spike that delivers several poses at once is fine. A pose that overspends it is dropped and the client is put back at the
# last accepted position. Anything slower than that is never touched, so there are no corrections during normal play.
const MOVE_BUDGET_MPS := 12.0
const MOVE_BUDGET_CAP := 45.0 # m, about 4 s of fast movement saved up
const MOVE_SLACK := 1.5 # m of tolerance on top of the budget
const MOVE_MAX_FALL_MPS := 80.0 # vertical, falling or being pushed by physics
const SETBACK_EVERY_MS := 250
var _move := {} # peer id -> {pos, t, budget, setback_t}

func _move_ok(id: int, pos: Vector3) -> bool:
	var now := Time.get_ticks_msec()
	var m = _move.get(id)
	if m == null:
		_move[id] = {"pos": pos, "t": now, "budget": MOVE_BUDGET_CAP, "setback_t": 0}
		return true
	var dt := (now - int(m.t)) / 1000.0
	m.t = now
	m.budget = minf(MOVE_BUDGET_CAP, float(m.budget) + dt * MOVE_BUDGET_MPS)
	var d: Vector3 = pos - (m.pos as Vector3)
	var flat := Vector2(d.x, d.z).length()
	if flat <= float(m.budget) + MOVE_SLACK and absf(d.y) <= MOVE_MAX_FALL_MPS * maxf(dt, 0.1) + MOVE_SLACK:
		m.budget = maxf(0.0, float(m.budget) - flat)
		m.pos = pos
		return true
	if now - int(m.setback_t) >= SETBACK_EVERY_MS: # poses already in flight would otherwise each trigger one
		m.setback_t = now
		_rpc_setback.rpc_id(id, m.pos)
	return false

@rpc("authority", "call_remote", "reliable", 2)
func _rpc_setback(pos: Vector3) -> void:
	if not pos.is_finite():
		return
	var p := _local_player()
	if p == null:
		return
	p.global_position = pos
	if "velocity" in p:
		p.velocity = Vector3.ZERO

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_poses(p: Dictionary) -> void:
	if _prof:
		_prof.pose()
	_poses = p

func _physics_process(dt: float) -> void:
	if role == Role.OFFLINE:
		return
	_sync_accum += dt
	_pose_accum += dt
	if multiplayer.is_server() and _sync_accum >= 1.0 / SYNC_HZ:
		_sync_accum = 0.0
		if not _synced_peers.is_empty():
			var d: Array = _sync.delta()
			if not d.is_empty():
				for id in _synced_peers:
					_rpc_state.rpc_id(id, d)
	if _pose_accum >= 1.0 / POSE_HZ:
		_pose_accum = 0.0
		_pose_tick()

func _local_player() -> Node3D:
	var s := get_tree().current_scene
	return s.get_node_or_null("Player") as Node3D if s else null

func _head_pitch(p: Node3D, cam: Node3D) -> float:
	# Pitch for the avatar's head so it points at what this player is looking at. The fox's head is
	# far below the camera, so reusing the camera pitch makes it point at the floor.
	if cam == null:
		return 0.0
	var from := cam.global_position
	var dir := -cam.global_transform.basis.z
	var to := from + dir * 12.0
	var q := PhysicsRayQueryParameters3D.create(from, to)
	if p is CollisionObject3D:
		q.exclude = [p.get_rid()]
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	var target: Vector3 = hit.position if not hit.is_empty() else to
	var d := target - (p.global_position + Vector3(0, FoxAvatarScript.NECK_Y, 0))
	return atan2(d.y, Vector2(d.x, d.z).length())

func _pose_tick() -> void:
	var p := _local_player()
	if p != null:
		var cam := p.get_node_or_null("Camera3D") as Node3D
		var pose := [p.global_position, p.rotation.y, _head_pitch(p, cam)]
		if multiplayer.is_server():
			_poses[1] = pose
		elif multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_rpc_pose.rpc_id(1, pose[0], pose[1], pose[2])
	if multiplayer.is_server():
		for id in _synced_peers:
			_rpc_poses.rpc_id(id, _poses)

# ---------------------------------------------------------------- avatars (net/fox_avatar.gd)

func _process(dt: float) -> void:
	if role == Role.OFFLINE:
		return
	if dedicated:
		return
	var me := multiplayer.get_unique_id()
	for id in players:
		if id != me and not _avatars.has(id):
			_make_avatar(id)
	for id in _avatars.keys():
		if not players.has(id):
			_avatars[id].queue_free()
			_avatars.erase(id)
	for id in _avatars:
		var pose = _poses.get(id)
		if pose:
			var n: Node3D = _avatars[id]
			n.global_position = n.global_position.lerp(pose[0], clampf(dt * 18.0, 0.0, 1.0))
			n.rotation.y = lerp_angle(n.rotation.y, pose[1], clampf(dt * 18.0, 0.0, 1.0))
			n.set_pitch(pose[2])
		var tag := _avatars[id].get_node("Tag") as Label3D
		var nm := str(players.get(id, {}).get("name", "?"))
		if tag.text != nm:
			tag.text = nm

func _make_avatar(id: int) -> void:
	if _avatar_root == null:
		_avatar_root = Node3D.new()
		_avatar_root.name = "Avatars"
		add_child(_avatar_root)
	var n: Node3D = FoxAvatarScript.new()
	n.name = "P%d" % id
	var tag := Label3D.new()
	tag.name = "Tag"
	tag.text = str(players[id].get("name", "?"))
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, 0.45, 0)
	tag.pixel_size = 0.004
	tag.no_depth_test = true
	n.add_child(tag)
	_avatar_root.add_child(n)
	_avatars[id] = n

func _clear_avatars() -> void:
	for id in _avatars:
		_avatars[id].queue_free()
	_avatars.clear()

# ---------------------------------------------------------------- lobby HTTP

func _http(method: String, path: String, body = null, timeout := 6.0) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = timeout
	req.set_tls_options(tls_options())
	add_child(req)
	var m := HTTPClient.METHOD_GET if method == "GET" else HTTPClient.METHOD_POST
	var payload := JSON.stringify(body) if body != null else ""
	var err := req.request(lobby_url + path, ["Content-Type: application/json"], m, payload)
	if err != OK:
		req.queue_free()
		return {"ok": false, "status": 0, "data": {}, "error": "bad lobby url (%d)" % err}
	var res = await req.request_completed # [result, status, headers, body]
	req.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "status": 0, "data": {}, "error": "lobby unreachable (%d)" % res[0]}
	var parsed = JSON.parse_string(res[3].get_string_from_utf8())
	var data: Dictionary = parsed if parsed is Dictionary else {}
	var status: int = res[1]
	return {"ok": status >= 200 and status < 300, "status": status, "data": data,
			"error": str(data.get("error", "HTTP %d" % status))}
