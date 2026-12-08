extends Node

## Persistent Save System with Base64/JSON Export & Import (Autoload: SaveManager).
## Writes automatically to user://savegame.json, loads automatically on boot,
## and validates imported Base64 payloads with strict schema, type, bounds, and SHA-256 checksum checks.

signal save_completed(success: bool)
signal save_loaded(success: bool)
signal save_imported(success: bool, message: String)

const SAVE_PATH: String = "user://savegame.json"
const SAVE_VERSION: int = 1
const MAX_SCRAPS: int = 99999999
const CHECKSUM_SALT: String = "ZombiesPC_M2_SaveV1_Integrity"

var last_save_ok: bool = false
var last_load_status: String = "Fresh profile"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_game()


func save_game() -> bool:
	var payload: Dictionary = _build_signed_payload()
	var json_text: String = JSON.stringify(payload, "\t")
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		last_save_ok = false
		save_completed.emit(false)
		return false
	file.store_string(json_text)
	file.flush()
	file.close()
	last_save_ok = true
	save_completed.emit(true)
	return true


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		last_load_status = "No local save found — initialized new profile"
		save_loaded.emit(false)
		return false

	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		last_load_status = "Failed to open local save file"
		save_loaded.emit(false)
		return false

	var raw_text: String = file.get_as_text()
	file.close()

	var validation: Dictionary = _validate_json_text(raw_text)
	if not bool(validation.get("ok", false)):
		last_load_status = "Corrupted local save ignored: %s" % String(validation.get("error", "Unknown error"))
		save_loaded.emit(false)
		return false

	var profile: Dictionary = validation["profile"]
	MetaProgression.apply_profile_dict(profile, true)
	last_load_status = "Loaded from %s" % SAVE_PATH
	save_loaded.emit(true)
	return true


func export_save_string() -> String:
	var payload: Dictionary = _build_signed_payload()
	var compact_json: String = JSON.stringify(payload)
	return Marshalls.utf8_to_base64(compact_json)


func import_save_string(encoded_str: String) -> Dictionary:
	var cleaned: String = encoded_str.strip_edges().replace("\r", "").replace("\n", "").replace(" ", "").replace("\t", "")
	if cleaned.is_empty():
		var empty_err: String = "Invalid save string: input is empty."
		save_imported.emit(false, empty_err)
		return {"ok": false, "error": empty_err}

	if not _is_valid_base64_format(cleaned):
		var b64_err: String = "Invalid save string: malformed Base64 encoding."
		save_imported.emit(false, b64_err)
		return {"ok": false, "error": b64_err}

	var raw_bytes: PackedByteArray = Marshalls.base64_to_raw(cleaned)
	if raw_bytes.is_empty():
		var decode_err: String = "Invalid save string: failed to decode payload."
		save_imported.emit(false, decode_err)
		return {"ok": false, "error": decode_err}

	# Verify byte sequence is valid printable UTF-8 JSON (reject arbitrary binary noise)
	for b in raw_bytes:
		if b == 0:
			var bin_err: String = "Invalid save string: binary data detected."
			save_imported.emit(false, bin_err)
			return {"ok": false, "error": bin_err}

	var decoded_json: String = raw_bytes.get_string_from_utf8()
	if decoded_json.is_empty():
		var utf8_err: String = "Invalid save string: unreadable text encoding."
		save_imported.emit(false, utf8_err)
		return {"ok": false, "error": utf8_err}

	var validation: Dictionary = _validate_json_text(decoded_json)
	if not bool(validation.get("ok", false)):
		var err_msg: String = String(validation.get("error", "Invalid save string."))
		save_imported.emit(false, err_msg)
		return {"ok": false, "error": err_msg}

	var profile: Dictionary = validation["profile"]
	MetaProgression.apply_profile_dict(profile, true)
	var saved: bool = save_game()
	if not saved:
		var write_err: String = "Save imported into memory, but failed to write %s." % SAVE_PATH
		save_imported.emit(false, write_err)
		return {"ok": false, "error": write_err}

	AudioManager.play_save_confirm()
	var ok_msg: String = "Save imported successfully! (%d Skull Scraps, %d Upgrade Tiers)" % [
		MetaProgression.skull_scraps,
		MetaProgression.get_total_upgrade_tiers(),
	]
	save_imported.emit(true, ok_msg)
	return {"ok": true, "message": ok_msg}


func _build_signed_payload() -> Dictionary:
	var profile: Dictionary = MetaProgression.to_profile_dict()
	var payload: Dictionary = {
		"version": SAVE_VERSION,
		"skull_scraps": int(profile["skull_scraps"]),
		"upgrades": profile["upgrades"],
		"selected_starter_weapon": String(profile["selected_starter_weapon"]),
		"stats": profile["stats"],
	}
	payload["checksum"] = _compute_checksum(payload)
	return payload


func _compute_checksum(payload: Dictionary) -> String:
	# Canonical deterministic string over all profile fields so key ordering in JSON never alters checksum
	var upgrades: Dictionary = payload["upgrades"]
	var stats: Dictionary = payload["stats"]
	var parts: PackedStringArray = PackedStringArray([
		CHECKSUM_SALT,
		"v=%d" % int(payload["version"]),
		"scraps=%d" % int(payload["skull_scraps"]),
		"weapon=%s" % String(payload["selected_starter_weapon"]),
	])
	for key in MetaProgression.UPGRADE_ORDER:
		parts.append("%s=%d" % [key, int(upgrades.get(key, 0))])
	parts.append("runs=%d" % int(stats.get("runs_completed", 0)))
	parts.append("kills=%d" % int(stats.get("total_kills", 0)))
	parts.append("best_wave=%d" % int(stats.get("best_wave", 0)))
	return "|".join(parts).sha256_text()


func _validate_json_text(json_text: String) -> Dictionary:
	var json := JSON.new()
	var parse_err: Error = json.parse(json_text)
	if parse_err != OK:
		return {"ok": false, "error": "Invalid save string: corrupted JSON structure."}

	var root_variant: Variant = json.data
	if not (root_variant is Dictionary):
		return {"ok": false, "error": "Invalid save string: root payload must be a JSON object."}

	var data: Dictionary = root_variant

	# 1) Required top-level keys
	var required_keys: Array[String] = [
		"version",
		"skull_scraps",
		"upgrades",
		"selected_starter_weapon",
		"stats",
		"checksum",
	]
	for req_key in required_keys:
		if not data.has(req_key):
			return {"ok": false, "error": "Invalid save string: missing required field '%s'." % req_key}

	# 2) Version check
	if not _is_whole_number(data["version"]):
		return {"ok": false, "error": "Invalid save string: invalid version number."}
	var version: int = int(round(float(data["version"])))
	if version != SAVE_VERSION:
		return {"ok": false, "error": "Invalid save string: unsupported save version (%d)." % version}

	# 3) Currency check
	if not _is_whole_number(data["skull_scraps"]):
		return {"ok": false, "error": "Invalid save string: invalid currency value."}
	var scraps: int = int(round(float(data["skull_scraps"])))
	if scraps < 0 or scraps > MAX_SCRAPS:
		return {"ok": false, "error": "Invalid save string: currency value out of valid range."}

	# 4) Upgrades dictionary check (all expected upgrade keys must exist and be in bounds)
	if not (data["upgrades"] is Dictionary):
		return {"ok": false, "error": "Invalid save string: upgrades field must be a dictionary."}
	var raw_upgrades: Dictionary = data["upgrades"]
	var validated_upgrades: Dictionary = {}
	for upg_key in MetaProgression.UPGRADE_ORDER:
		if not raw_upgrades.has(upg_key):
			return {"ok": false, "error": "Invalid save string: missing upgrade key '%s'." % upg_key}
		var tier_var: Variant = raw_upgrades[upg_key]
		if not _is_whole_number(tier_var):
			return {"ok": false, "error": "Invalid save string: invalid tier value for '%s'." % upg_key}
		var tier: int = int(round(float(tier_var)))
		var max_tier: int = MetaProgression.get_upgrade_max_tier(upg_key)
		if tier < 0 or tier > max_tier:
			return {"ok": false, "error": "Invalid save string: tier for '%s' out of range (0..%d)." % [upg_key, max_tier]}
		validated_upgrades[upg_key] = tier

	# 5) Selected starter weapon sanity check
	if not (data["selected_starter_weapon"] is String):
		return {"ok": false, "error": "Invalid save string: invalid starter weapon field."}
	var selected_weapon: String = String(data["selected_starter_weapon"])
	if not MetaProgression.VALID_STARTER_WEAPONS.has(selected_weapon):
		return {"ok": false, "error": "Invalid save string: unknown starter weapon '%s'." % selected_weapon}
	if selected_weapon == MetaProgression.WEAPON_HEAVY_REVOLVER and int(validated_upgrades[MetaProgression.UPGRADE_STARTER_ARSENAL]) < 1:
		return {"ok": false, "error": "Invalid save string: selected weapon is not unlocked."}

	# 6) Stats dictionary check
	if not (data["stats"] is Dictionary):
		return {"ok": false, "error": "Invalid save string: stats field must be a dictionary."}
	var raw_stats: Dictionary = data["stats"]
	var validated_stats: Dictionary = {}
	for stat_key in ["runs_completed", "total_kills", "best_wave"]:
		if not raw_stats.has(stat_key):
			return {"ok": false, "error": "Invalid save string: missing stat field '%s'." % stat_key}
		var stat_var: Variant = raw_stats[stat_key]
		if not _is_whole_number(stat_var):
			return {"ok": false, "error": "Invalid save string: invalid stat value for '%s'." % stat_key}
		var stat_val: int = int(round(float(stat_var)))
		if stat_val < 0 or stat_val > MAX_SCRAPS:
			return {"ok": false, "error": "Invalid save string: stat '%s' out of valid range." % stat_key}
		validated_stats[stat_key] = stat_val

	# 7) Checksum verification
	if not (data["checksum"] is String):
		return {"ok": false, "error": "Invalid save string: missing or invalid checksum."}
	var provided_checksum: String = String(data["checksum"]).strip_edges().to_lower()
	if provided_checksum.length() != 64:
		return {"ok": false, "error": "Invalid save string: malformed checksum."}

	var normalized_payload: Dictionary = {
		"version": version,
		"skull_scraps": scraps,
		"upgrades": validated_upgrades,
		"selected_starter_weapon": selected_weapon,
		"stats": validated_stats,
	}
	var expected_checksum: String = _compute_checksum(normalized_payload)
	if provided_checksum != expected_checksum:
		return {"ok": false, "error": "Invalid save string: checksum verification failed."}

	return {
		"ok": true,
		"profile": {
			"skull_scraps": scraps,
			"upgrades": validated_upgrades,
			"selected_starter_weapon": selected_weapon,
			"stats": validated_stats,
		},
	}


func _is_whole_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return false
		return is_equal_approx(f, round(f))
	return false


func _is_valid_base64_format(text: String) -> bool:
	if text.length() < 4 or (text.length() % 4) != 0:
		return false
	var padding_started: bool = false
	var pad_count: int = 0
	for i in range(text.length()):
		var c: int = text.unicode_at(i)
		if c == 61: # '='
			padding_started = true
			pad_count += 1
			if pad_count > 2:
				return false
		else:
			if padding_started:
				return false
			var is_upper: bool = c >= 65 and c <= 90
			var is_lower: bool = c >= 97 and c <= 122
			var is_digit: bool = c >= 48 and c <= 57
			var is_sym: bool = c == 43 or c == 47 # '+' or '/'
			if not (is_upper or is_lower or is_digit or is_sym):
				return false
	return true
