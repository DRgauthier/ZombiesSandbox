class_name DedicatedServer
extends Node

## Milestone 5 Dedicated Home Server Configuration & Bootstrapper.
## Used automatically when running the dedicated server export (OS.has_feature("dedicated_server")),
## passing `--server` on the CLI, or launching scenes/dedicated_server.tscn directly.
##
## Supported CLI options (either standard args or after `--`):
##   --server                   Force dedicated headless server mode
##   --port=7777                UDP port to listen on (default: 7777)
##   --max-players=4            Max human player slots 1..4 (default: 4)
##   --name="My Home Server"    Server name shown in LAN browser & lobby
##   --upnp                     Attempt automatic UPnP port mapping on startup
##   --auto-start=3             Seconds to auto-deploy once all players are Ready (0 = manual leader only)

const DEFAULT_CONFIG: Dictionary = {
	"port": 7777,
	"max_players": 4,
	"server_name": "ZombiesPC Home Server",
	"enable_upnp": false,
	"auto_start_seconds": 3.0,
}


static func should_auto_start() -> bool:
	if OS.has_feature("dedicated_server"):
		return true
	for arg in _get_all_cmdline_args():
		if arg == "--server" or arg == "--dedicated":
			return true
	return false


static func parse_server_config() -> Dictionary:
	var cfg: Dictionary = DEFAULT_CONFIG.duplicate(true)

	# 1) Optional server_config.json next to executable (for easy home-server editing)
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	var external_cfg_path: String = exe_dir.path_join("server_config.json")
	if FileAccess.file_exists(external_cfg_path):
		var f: FileAccess = FileAccess.open(external_cfg_path, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				for k in parsed.keys():
					cfg[k] = parsed[k]

	# 2) CLI overrides take highest precedence
	for arg in _get_all_cmdline_args():
		if arg.begins_with("--port="):
			var p_str: String = arg.substr(7).strip_edges()
			if p_str.is_valid_int():
				cfg["port"] = clampi(p_str.to_int(), 1024, 65535)
		elif arg.begins_with("--max-players="):
			var m_str: String = arg.substr(14).strip_edges()
			if m_str.is_valid_int():
				cfg["max_players"] = clampi(m_str.to_int(), 1, NetworkManager.MAX_PLAYERS)
		elif arg.begins_with("--name="):
			var n_str: String = arg.substr(7).strip_edges().trim_prefix("\"").trim_suffix("\"")
			if not n_str.is_empty():
				cfg["server_name"] = n_str.substr(0, 32)
		elif arg == "--upnp":
			cfg["enable_upnp"] = true
		elif arg.begins_with("--auto-start="):
			var a_str: String = arg.substr(13).strip_edges()
			if a_str.is_valid_float():
				cfg["auto_start_seconds"] = maxf(0.0, a_str.to_float())

	return cfg


static func _get_all_cmdline_args() -> PackedStringArray:
	var combined := PackedStringArray()
	combined.append_array(OS.get_cmdline_args())
	combined.append_array(OS.get_cmdline_user_args())
	return combined


func _ready() -> void:
	# Dedicated scene entrypoint: instantiate Main (GameController) in dedicated server mode
	var main_packed: PackedScene = load("res://scenes/main.tscn")
	var main_inst := main_packed.instantiate() as GameController
	main_inst.force_dedicated_server_mode = true
	get_tree().root.add_child.call_deferred(main_inst)
	queue_free()
