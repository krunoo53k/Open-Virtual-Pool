# lint-ignore-file: add-child-heavy,script-too-long,long-func,test-hook,no-tree-reach,cli-in-game-script (dev-only harness must observe scene changes and attach a persistent probe)
extends Node

## Drives two real clients through the actual scenes (Lobby, Room, OnlineMatch)
## against a real server. The cross-repo e2e harness bypasses these scenes, so
## it cannot catch a handoff/scene-change regression. Skips when no server
## binary is available; CI's all-tools step runs without one.

const LOBBY := "res://scenes/online/lobby/lobby.tscn"

var _server_pid := -1
var _probe: FlowProbe
var _done := false


class FlowProbe extends Node:
	var url := ""
	var host: NetworkSession
	var joiner: NetworkSession
	var host_errors: Array[String] = []
	var joiner_errors: Array[String] = []
	var join_sent := false
	var ready_sent := false
	var scene_seen := ""
	var peer_name := ""
	var host_seat := -1
	var match_node_seen := false
	var started_ms := 0
	var finish_ms := 0
	var server_pid := -1
	var fails: Array[String] = []

	func _exit_tree() -> void:
		if server_pid > 0:
			OS.kill(server_pid)

	func setup(p_url: String) -> void:
		url = p_url
		started_ms = Time.get_ticks_msec()

	func _process(_delta: float) -> void:
		if finish_ms > 0:
			if Time.get_ticks_msec() >= finish_ms:
				_settle()
			return
		if Time.get_ticks_msec() - started_ms > 60000:
			_fail("flow timed out at %s (host=%s room=%s joiner=%s join=%s ready=%s errors=%s/%s)" % [
				scene_seen,
				str(host != null and host.is_socket_connected()),
				host.room_id if host != null else "none",
				str(joiner != null and joiner.is_socket_connected()),
				str(join_sent), str(ready_sent),
				str(host_errors), str(joiner_errors),
			])
			return
		var scene := get_tree().current_scene
		if scene is Lobby:
			scene_seen = "lobby"
			_drive_lobby(scene)
			if host != null and not host.room_id.is_empty() and not join_sent:
				join_sent = true
				joiner.send_room_join(host.room_id)
		elif scene is Room:
			scene_seen = "room"
			if not ready_sent and not (scene as Room)._ready_button.disabled:
				ready_sent = true
				(scene as Room)._ready_button.pressed.emit()
		elif scene is OnlineMatch:
			scene_seen = "match"
			_inspect_match(scene as OnlineMatch)

	func _drive_lobby(lobby) -> void:
		if host != null:
			return
		host = lobby.get("_session")
		if host == null:
			return
		host.error_received.connect(func(code: String, _message: String, _seq: int):
			host_errors.append(code))
		host.welcome.connect(_on_host_welcome)
		lobby.get("_server_url").text = url
		lobby.get("_player_name").text = "Flow Host"
		lobby.call("_on_connect_pressed")
		joiner = NetworkSession.new()
		get_tree().root.add_child(joiner)
		joiner.player_name = "Flow Joiner"
		joiner.error_received.connect(func(code: String, _message: String, _seq: int):
			joiner_errors.append(code))
		joiner.room_list.connect(_on_joiner_room_list)
		joiner.room_joined.connect(_on_joiner_joined)
		joiner.connect_to_server(url)

	func _on_host_welcome(_token: String) -> void:
		host.send_room_create("Flow Room")

	func _on_joiner_room_list(_rooms: Array) -> void:
		if join_sent or host.room_id.is_empty():
			return
		join_sent = true
		joiner.send_room_join(host.room_id)

	func _on_joiner_joined(_data: Dictionary) -> void:
		joiner.send_ready(true)

	func _inspect_match(match_scene: OnlineMatch) -> void:
		if not match_node_seen:
			match_node_seen = true
			host_seat = match_scene.seat
			peer_name = match_scene.peer_name
			if match_scene.session == null:
				_fail("match lost the session across the handoff")
			if match_scene.match_node == null:
				_fail("match did not instantiate its match scene")
			finish_ms = Time.get_ticks_msec() + 15000

	func _settle() -> void:
		finish_ms = -1
		if scene_seen != "match":
			_fail("never reached the match scene (stopped at " + scene_seen + ")")
		if host_seat != 0:
			_fail("host entered the match in seat %d" % host_seat)
		if peer_name != "Flow Joiner":
			_fail("match lost the peer name: '" + peer_name + "'")
		if not host_errors.is_empty():
			_fail("host errors: " + str(host_errors))
		if not joiner_errors.is_empty():
			_fail("joiner errors: " + str(joiner_errors))
		if host != null and not host.is_socket_connected():
			_fail("host socket closed on match entry")
		if joiner != null and not joiner.is_socket_connected():
			_fail("joiner socket closed on match entry")
		_done()

	func _fail(message: String) -> void:
		fails.append(message)
		_done()

	func _done() -> void:
		if fails.is_empty():
			print("ROOM FLOW OK: both real clients reached the match with the session intact")
			get_tree().quit(0)
			return
		print("ROOM FLOW FAILED: " + "; ".join(fails))
		get_tree().quit(1)


func _ready() -> void:
	var binary := _server_binary()
	if binary.is_empty() or not FileAccess.file_exists(binary):
		print("room flow: skip (no server binary; set OVPS_SERVER_BIN)")
		get_tree().quit(0)
		return
	var port := _free_port()
	if port < 0:
		printerr("room flow: no free port")
		get_tree().quit(1)
		return
	_server_pid = OS.create_process(binary, ["--bind", "127.0.0.1:%d" % port,
		"--metrics", "127.0.0.1:%d" % (port + 1)])
	if _server_pid <= 0:
		printerr("room flow: could not start the server")
		get_tree().quit(1)
		return
	_probe = FlowProbe.new()
	_probe.server_pid = _server_pid
	_probe.setup("ws://127.0.0.1:%d" % port)
	# The root is still setting up this scene's children; attaching and
	# switching must happen after that setup completes.
	get_tree().root.add_child.call_deferred(_probe)
	get_tree().change_scene_to_file.call_deferred(LOBBY)


func _server_binary() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server-bin="):
			return arg.substr("--server-bin=".length())
	var from_env := OS.get_environment("OVPS_SERVER_BIN")
	if not from_env.is_empty():
		return from_env
	return OS.get_environment("HOME") \
		+ "/development/Games/Open-Virtual-Pool-Server/target/debug/open-virtual-pool-server"


func _free_port() -> int:
	for _attempt in range(400):
		var port := randi_range(21000, 40000)
		var probe := TCPServer.new()
		if probe.listen(port, "127.0.0.1") != OK:
			continue
		probe.stop()
		var second := TCPServer.new()
		if second.listen(port + 1, "127.0.0.1") == OK:
			second.stop()
			return port
	return -1
