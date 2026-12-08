class_name ZombieEnemy
extends CharacterBody3D

## Articulated low-poly zombie with separate Head and Body hitboxes, NavigationAgent3D pathing,
## obstacle avoidance, hit flash feedback, procedural shambling/attack animation, melee cooldowns,
## and Milestone 5 host-authoritative multiplayer AI + MultiplayerSynchronizer replication.

signal died(zombie: ZombieEnemy, was_headshot: bool)

const HEADSHOT_MULTIPLIER: float = 2.5
const GRAVITY: float = 22.0

var max_health: float = 100.0
var current_health: float = 100.0
var move_speed: float = 3.2
var attack_damage: float = 20.0
var attack_range: float = 1.9
var attack_hit_reach: float = 2.35
var attack_cooldown: float = 1.15

var target_player: Node3D
var last_attacker_peer_id: int = 1

# Synchronized network state (Authority = Peer 1 / Host)
var sync_position: Vector3 = Vector3.ZERO
var sync_yaw: float = 0.0
var sync_speed_ratio: float = 0.0
var sync_attacking: bool = false
var sync_is_dead: bool = false
var sync_death_fall_dir: float = 1.0
var sync_health: float = 100.0
var sync_status_mask: int = 0 # Bit 1 = Burn, Bit 2 = Shock, Bit 4 = Cryo

var _is_dead: bool = false
var _death_timer: float = 0.0
var _death_fall_dir: float = 1.0
var _remote_initialized: bool = false
var _remote_death_applied: bool = false
var _target_scan_timer: float = 0.0

var _nav_agent: NavigationAgent3D
var _synchronizer: MultiplayerSynchronizer
var _repath_timer: float = 0.0
var _has_safe_velocity: bool = false
var _safe_velocity: Vector3 = Vector3.ZERO

var _attack_cd_timer: float = 0.0
var _attack_anim_timer: float = 0.0
var _attack_windup_pending: bool = false
var _attack_windup_timer: float = 0.0

var _hit_flash_timer: float = 0.0
var _hit_flash_headshot: bool = false
var _stagger_timer: float = 0.0
var _knockback_velocity: Vector3 = Vector3.ZERO

# Milestone 4 Elemental Ammo status effects (Fire/Burn, Shock/Stun, Cryo/Slow)
var _burn_timer: float = 0.0
var _burn_dps: float = 0.0
var _burn_tick_accum: float = 0.0
var _shock_stun_timer: float = 0.0
var _cryo_timer: float = 0.0
var _cryo_slow_factor: float = 0.0

var _groan_timer: float = 3.0
var _anim_phase: float = 0.0
var _rng := RandomNumberGenerator.new()

# Articulated rig nodes
var _visual_rig: Node3D
var _torso_pivot: Node3D
var _head_pivot: Node3D
var _left_arm_pivot: Node3D
var _right_arm_pivot: Node3D
var _left_leg_pivot: Node3D
var _right_leg_pivot: Node3D

var _body_hitbox: ZombieHitbox
var _head_hitbox: ZombieHitbox
var _body_collider: CollisionShape3D

# Materials cached for hit-flash feedback
var _flashable_materials: Array[StandardMaterial3D] = []
var _base_colors: Array[Color] = []


func _enter_tree() -> void:
	set_multiplayer_authority(1)


func configure_stats(health_val: float, speed_val: float, damage_val: float, player_ref: Node3D) -> void:
	max_health = health_val
	current_health = health_val
	sync_health = health_val
	move_speed = speed_val
	attack_damage = damage_val
	target_player = player_ref
	if _nav_agent != null:
		_nav_agent.max_speed = move_speed


func _ready() -> void:
	add_to_group(&"zombies")
	_rng.randomize()
	_anim_phase = _rng.randf_range(0.0, TAU)
	_groan_timer = _rng.randf_range(2.2, 6.5)

	collision_layer = 4 # Layer 3: EnemyBody
	collision_mask = 1 | 4 # World + other EnemyBodies

	_build_collision()
	_build_navigation_agent()
	_build_articulated_rig()
	_build_hitboxes()
	_ensure_synchronizer()

	if _is_authoritative():
		sync_position = global_position
		sync_yaw = rotation.y
		sync_health = current_health
	else:
		if _nav_agent != null:
			_nav_agent.avoidance_enabled = false


func _is_authoritative() -> bool:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		return NetworkManager.is_host()
	return true


func _physics_process(delta: float) -> void:
	_update_hit_flash(delta)

	if not _is_authoritative():
		_process_client_proxy(delta)
		return

	if _is_dead:
		_update_death_animation(delta)
		sync_is_dead = true
		sync_death_fall_dir = _death_fall_dir
		return

	_update_elemental_statuses(delta)
	if _is_dead:
		sync_is_dead = true
		return

	_update_groan(delta)
	_update_attack_timers(delta)
	_refresh_nearest_player_target(delta)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0

	# Shock stun freezes locomotion and attacks while jittering the rig
	if _shock_stun_timer > 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
		if _nav_agent != null:
			_nav_agent.set_velocity(Vector3.ZERO)
		if _visual_rig != null:
			_visual_rig.position.x = sin(Time.get_ticks_msec() * 0.065) * 0.06
		move_and_slide()
		_push_host_sync(0.0)
		return
	elif _visual_rig != null and not is_zero_approx(_visual_rig.position.x):
		_visual_rig.position.x = 0.0

	if _stagger_timer > 0.0:
		_stagger_timer = maxf(0.0, _stagger_timer - delta)
		_knockback_velocity = _knockback_velocity.lerp(Vector3.ZERO, minf(delta * 10.0, 1.0))
		velocity.x = _knockback_velocity.x
		velocity.z = _knockback_velocity.z
		move_and_slide()
		_update_locomotion_animation(delta, 0.25)
		_push_host_sync(0.25)
		return

	var effective_speed: float = get_effective_move_speed()
	var horizontal_vel: Vector3 = Vector3.ZERO
	if target_player != null and is_instance_valid(target_player):
		var to_player: Vector3 = target_player.global_position - global_position
		var flat_to_player := Vector3(to_player.x, 0.0, to_player.z)
		var dist_to_player: float = flat_to_player.length()

		if dist_to_player <= attack_range:
			_face_direction(flat_to_player, delta)
			_try_start_attack()
			horizontal_vel = Vector3.ZERO
			_nav_agent.set_velocity(Vector3.ZERO)
		else:
			_repath_timer -= delta
			if _repath_timer <= 0.0:
				_repath_timer = 0.20
				_nav_agent.target_position = target_player.global_position

			var desired_dir: Vector3 = _compute_navigation_direction(flat_to_player)
			var desired_vel: Vector3 = desired_dir * effective_speed
			if _nav_agent != null:
				_nav_agent.max_speed = effective_speed
				_nav_agent.set_velocity(desired_vel)

			if _has_safe_velocity:
				horizontal_vel = Vector3(_safe_velocity.x, 0.0, _safe_velocity.z)
			else:
				horizontal_vel = desired_vel

			if horizontal_vel.length_squared() > 0.04:
				_face_direction(horizontal_vel, delta)
			elif flat_to_player.length_squared() > 0.01:
				_face_direction(flat_to_player, delta)

	velocity.x = horizontal_vel.x
	velocity.z = horizontal_vel.z
	move_and_slide()

	var speed_ratio: float = clampf(Vector2(velocity.x, velocity.z).length() / maxf(move_speed, 0.1), 0.0, 1.35)
	_update_locomotion_animation(delta, speed_ratio)
	_push_host_sync(speed_ratio)


func _push_host_sync(speed_ratio: float) -> void:
	sync_position = global_position
	sync_yaw = rotation.y
	sync_speed_ratio = speed_ratio
	sync_attacking = _attack_anim_timer > 0.0
	sync_is_dead = _is_dead
	sync_death_fall_dir = _death_fall_dir
	sync_health = current_health
	var mask: int = 0
	if _burn_timer > 0.0:
		mask |= 1
	if _shock_stun_timer > 0.0:
		mask |= 2
	if _cryo_timer > 0.0:
		mask |= 4
	sync_status_mask = mask


func _process_client_proxy(delta: float) -> void:
	current_health = sync_health

	if sync_is_dead:
		if not _remote_death_applied:
			_remote_death_applied = true
			_is_dead = true
			_death_timer = 0.0
			_death_fall_dir = sync_death_fall_dir
			_disable_dead_collisions()
			AudioManager.play_zombie_death(global_position + Vector3(0.0, 1.2, 0.0))
		_update_death_animation(delta, false)
		return

	if not _remote_initialized:
		if sync_position != Vector3.ZERO:
			global_position = sync_position
			rotation.y = sync_yaw
			_remote_initialized = true
	else:
		if global_position.distance_to(sync_position) > 8.0:
			global_position = sync_position
		else:
			global_position = global_position.lerp(sync_position, minf(delta * 16.0, 1.0))
		rotation.y = lerp_angle(rotation.y, sync_yaw, minf(delta * 16.0, 1.0))

	# Mirror status mask visuals on client
	_burn_timer = 1.0 if (sync_status_mask & 1) != 0 else 0.0
	_shock_stun_timer = 1.0 if (sync_status_mask & 2) != 0 else 0.0
	_cryo_timer = 1.0 if (sync_status_mask & 4) != 0 else 0.0
	if _hit_flash_timer <= 0.0:
		_refresh_status_tint()

	if _shock_stun_timer > 0.0 and _visual_rig != null:
		_visual_rig.position.x = sin(Time.get_ticks_msec() * 0.065) * 0.06
		return
	elif _visual_rig != null and not is_zero_approx(_visual_rig.position.x):
		_visual_rig.position.x = 0.0

	if sync_attacking:
		_attack_anim_timer = maxf(_attack_anim_timer, 0.25)
	elif _attack_anim_timer > 0.0:
		_attack_anim_timer = maxf(0.0, _attack_anim_timer - delta)

	_update_locomotion_animation(delta, sync_speed_ratio)


## Dynamically selects the closest standing (alive, non-downed) player across all connected peers
## so zombies reliably target and attack non-host clients as well as the host.
func _refresh_nearest_player_target(delta: float) -> void:
	_target_scan_timer -= delta
	if _target_scan_timer > 0.0 and target_player != null and is_instance_valid(target_player):
		if not (target_player is PlayerController) or (target_player as PlayerController).is_standing():
			return
	_target_scan_timer = 0.35

	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var players_nodes: Array[Node] = tree.get_nodes_in_group(&"players")
	if players_nodes.is_empty():
		return

	var best_standing: Node3D = null
	var best_standing_d2: float = INF
	var best_any: Node3D = null
	var best_any_d2: float = INF

	for node in players_nodes:
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var p3d := node as Node3D
		var d2: float = global_position.distance_squared_to(p3d.global_position)
		if p3d is PlayerController:
			var pc := p3d as PlayerController
			if pc.is_dead:
				continue
			if pc.is_standing():
				if d2 < best_standing_d2:
					best_standing_d2 = d2
					best_standing = pc
			elif d2 < best_any_d2:
				best_any_d2 = d2
				best_any = pc
		else:
			if d2 < best_standing_d2:
				best_standing_d2 = d2
				best_standing = p3d

	if best_standing != null:
		target_player = best_standing
	elif best_any != null:
		target_player = best_any


func get_effective_move_speed() -> float:
	if _cryo_timer > 0.0:
		return maxf(0.85, move_speed * (1.0 - clampf(_cryo_slow_factor, 0.0, 0.75)))
	return move_speed


func apply_burn(dps: float = 20.0, duration: float = 4.0) -> void:
	if _is_dead or not _is_authoritative():
		return
	_burn_dps = maxf(_burn_dps, dps)
	_burn_timer = maxf(_burn_timer, duration)
	_refresh_status_tint()


func apply_shock(stun_duration: float = 1.8, arc_damage: float = 0.0) -> void:
	if _is_dead or not _is_authoritative():
		return
	_shock_stun_timer = maxf(_shock_stun_timer, stun_duration)
	_attack_windup_pending = false
	_refresh_status_tint()
	if arc_damage > 0.0:
		receive_damage(arc_damage, 1.0, false, global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP, last_attacker_peer_id)


func apply_cryo(slow_factor: float = 0.55, duration: float = 4.5) -> void:
	if _is_dead or not _is_authoritative():
		return
	_cryo_slow_factor = maxf(_cryo_slow_factor, slow_factor)
	_cryo_timer = maxf(_cryo_timer, duration)
	_refresh_status_tint()


func is_burning() -> bool:
	return _burn_timer > 0.0


func is_shocked() -> bool:
	return _shock_stun_timer > 0.0


func is_chilled() -> bool:
	return _cryo_timer > 0.0


func receive_damage(
	base_damage: float,
	zone_multiplier: float,
	was_headshot: bool,
	hit_point: Vector3,
	hit_normal: Vector3,
	attacker_peer_id: int = 1
) -> Dictionary:
	if _is_dead or not _is_authoritative():
		return {"hit": false, "is_headshot": false, "is_kill": false, "damage": 0.0}

	last_attacker_peer_id = attacker_peer_id
	var cryo_mult: float = 1.25 if _cryo_timer > 0.0 else 1.0
	var total_damage: float = base_damage * zone_multiplier * cryo_mult
	if PowerUpManager.is_insta_kill_active:
		total_damage = maxf(total_damage, current_health + 10.0)
	current_health -= total_damage
	sync_health = current_health

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_hit_flash.rpc(was_headshot)
	else:
		_trigger_hit_flash(was_headshot)

	# Slight physical stagger on headshots so precision shots feel impactful
	if was_headshot and current_health > 0.0:
		_stagger_timer = 0.14
		var push_dir := Vector3(-hit_normal.x, 0.0, -hit_normal.z)
		if push_dir.length_squared() < 0.01:
			push_dir = (global_position - hit_point)
			push_dir.y = 0.0
		_knockback_velocity = push_dir.normalized() * 3.8

	var killed: bool = current_health <= 0.0
	if killed:
		_enter_death_state(was_headshot, hit_normal)

	return {
		"hit": true,
		"is_headshot": was_headshot,
		"is_kill": killed,
		"damage": total_damage,
	}


func kill_by_nuke() -> bool:
	if _is_dead or not _is_authoritative():
		return false
	current_health = 0.0
	sync_health = 0.0
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_hit_flash.rpc(true)
	else:
		_trigger_hit_flash(true)
	_enter_death_state(false, Vector3.UP)
	return true


@rpc("authority", "call_local", "unreliable")
func rpc_play_hit_flash(was_headshot: bool) -> void:
	_trigger_hit_flash(was_headshot)


func is_alive() -> bool:
	return not _is_dead


func _compute_navigation_direction(fallback_flat: Vector3) -> Vector3:
	if _nav_agent != null and not _nav_agent.is_navigation_finished():
		var next_pos: Vector3 = _nav_agent.get_next_path_position()
		var to_next := Vector3(next_pos.x - global_position.x, 0.0, next_pos.z - global_position.z)
		if to_next.length_squared() > 0.02:
			return to_next.normalized()
	if fallback_flat.length_squared() > 0.01:
		return fallback_flat.normalized()
	return Vector3.ZERO


func _on_velocity_computed(safe_vel: Vector3) -> void:
	_safe_velocity = safe_vel
	_has_safe_velocity = true


func _face_direction(dir: Vector3, delta: float) -> void:
	if dir.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(delta * 9.0, 1.0))


func _try_start_attack() -> void:
	if _attack_cd_timer > 0.0 or _attack_windup_pending:
		return
	_attack_windup_pending = true
	_attack_windup_timer = 0.20
	_attack_anim_timer = 0.48
	_attack_cd_timer = attack_cooldown
	AudioManager.play_zombie_groan(global_position + Vector3(0.0, 1.5, 0.0))


func _update_attack_timers(delta: float) -> void:
	if _attack_cd_timer > 0.0:
		_attack_cd_timer = maxf(0.0, _attack_cd_timer - delta)
	if _attack_anim_timer > 0.0:
		_attack_anim_timer = maxf(0.0, _attack_anim_timer - delta)
	if _attack_windup_pending:
		_attack_windup_timer -= delta
		if _attack_windup_timer <= 0.0:
			_attack_windup_pending = false
			_deliver_melee_hit()


func _deliver_melee_hit() -> void:
	if _is_dead or target_player == null or not is_instance_valid(target_player):
		return
	var to_player: Vector3 = target_player.global_position - global_position
	var flat_dist: float = Vector2(to_player.x, to_player.z).length()
	if flat_dist <= attack_hit_reach and absf(to_player.y) < 1.8:
		if target_player.has_method("apply_server_damage"):
			target_player.call("apply_server_damage", attack_damage, global_position)
		elif target_player.has_method("take_damage"):
			target_player.call("take_damage", attack_damage, global_position)


func _update_groan(delta: float) -> void:
	_groan_timer -= delta
	if _groan_timer <= 0.0:
		_groan_timer = _rng.randf_range(5.5, 11.5)
		if target_player != null and is_instance_valid(target_player):
			if global_position.distance_to(target_player.global_position) < 26.0:
				AudioManager.play_zombie_groan(global_position + Vector3(0.0, 1.6, 0.0))


func _enter_death_state(was_headshot: bool, hit_normal: Vector3) -> void:
	_is_dead = true
	sync_is_dead = true
	_death_timer = 0.0
	_attack_windup_pending = false

	var forward: Vector3 = global_transform.basis.z
	_death_fall_dir = -1.0 if hit_normal.dot(forward) >= 0.0 else 1.0
	sync_death_fall_dir = _death_fall_dir

	_disable_dead_collisions()
	AudioManager.play_zombie_death(global_position + Vector3(0.0, 1.2, 0.0))
	died.emit(self, was_headshot)


func _disable_dead_collisions() -> void:
	collision_layer = 0
	collision_mask = 0
	if _body_collider != null:
		_body_collider.set_deferred("disabled", true)
	if _body_hitbox != null:
		_body_hitbox.collision_layer = 0
		_body_hitbox.monitorable = false
	if _head_hitbox != null:
		_head_hitbox.collision_layer = 0
		_head_hitbox.monitorable = false
	if _nav_agent != null:
		_nav_agent.avoidance_enabled = false


func _update_death_animation(delta: float, allow_queue_free: bool = true) -> void:
	_death_timer += delta
	var collapse_t: float = clampf(_death_timer / 0.38, 0.0, 1.0)
	var eased: float = collapse_t * collapse_t
	_visual_rig.rotation.x = lerpf(0.0, _death_fall_dir * deg_to_rad(86.0), eased)
	_visual_rig.position.y = lerpf(0.0, 0.16, eased)

	if _death_timer > 1.35:
		var sink_t: float = clampf((_death_timer - 1.35) / 0.55, 0.0, 1.0)
		_visual_rig.position.y = lerpf(0.16, -0.95, sink_t)
	if allow_queue_free and _death_timer >= 1.95:
		queue_free()


func _trigger_hit_flash(was_headshot: bool) -> void:
	_hit_flash_timer = 0.13 if was_headshot else 0.09
	_hit_flash_headshot = was_headshot
	var flash_color: Color = Color(1.0, 0.72, 0.25) if was_headshot else Color(0.95, 0.28, 0.22)
	for mat in _flashable_materials:
		mat.emission_enabled = true
		mat.emission = flash_color
		mat.emission_energy_multiplier = 2.0 if was_headshot else 1.25


func _update_hit_flash(delta: float) -> void:
	if _hit_flash_timer <= 0.0:
		return
	_hit_flash_timer -= delta
	if _hit_flash_timer <= 0.0:
		_refresh_status_tint()


func _update_elemental_statuses(delta: float) -> void:
	var status_changed: bool = false
	if _shock_stun_timer > 0.0:
		_shock_stun_timer = maxf(0.0, _shock_stun_timer - delta)
		if _shock_stun_timer <= 0.0:
			status_changed = true

	if _cryo_timer > 0.0:
		_cryo_timer = maxf(0.0, _cryo_timer - delta)
		if _cryo_timer <= 0.0:
			_cryo_slow_factor = 0.0
			status_changed = true

	if _burn_timer > 0.0:
		_burn_timer = maxf(0.0, _burn_timer - delta)
		_burn_tick_accum += delta
		if _burn_tick_accum >= 0.45:
			var tick_dmg: float = _burn_dps * _burn_tick_accum
			_burn_tick_accum = 0.0
			var res: Dictionary = receive_damage(tick_dmg, 1.0, false, global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP, last_attacker_peer_id)
			if bool(res.get("is_kill", false)):
				var eco: Node = get_node_or_null("/root/EconomyManager")
				if eco != null and eco.has_method("award_body_kill"):
					eco.call("award_body_kill", last_attacker_peer_id)
				return
		if _burn_timer <= 0.0:
			_burn_dps = 0.0
			_burn_tick_accum = 0.0
			status_changed = true

	if status_changed and _hit_flash_timer <= 0.0:
		_refresh_status_tint()


func _refresh_status_tint() -> void:
	if _hit_flash_timer > 0.0:
		return
	if _shock_stun_timer > 0.0:
		for mat in _flashable_materials:
			mat.emission_enabled = true
			mat.emission = Color(0.24, 0.86, 1.0)
			mat.emission_energy_multiplier = 1.65
	elif _burn_timer > 0.0:
		for mat in _flashable_materials:
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.36, 0.08)
			mat.emission_energy_multiplier = 1.35
	elif _cryo_timer > 0.0:
		for mat in _flashable_materials:
			mat.emission_enabled = true
			mat.emission = Color(0.32, 0.78, 1.0)
			mat.emission_energy_multiplier = 0.95
	else:
		for mat in _flashable_materials:
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0


func _update_locomotion_animation(delta: float, speed_ratio: float) -> void:
	var stride_rate: float = 5.5 + move_speed * 1.15
	_anim_phase += delta * stride_rate * maxf(speed_ratio, 0.18)

	var leg_swing: float = sin(_anim_phase) * 0.62 * speed_ratio
	_left_leg_pivot.rotation.x = leg_swing
	_right_leg_pivot.rotation.x = -leg_swing

	_torso_pivot.rotation.z = sin(_anim_phase) * 0.085 * speed_ratio
	_torso_pivot.rotation.x = 0.16 + absf(cos(_anim_phase)) * 0.06 * speed_ratio
	_head_pivot.rotation.z = -sin(_anim_phase) * 0.11
	_head_pivot.rotation.x = -0.10 + sin(_anim_phase * 2.0) * 0.04

	var base_arm_pitch: float = -1.28 + sin(_anim_phase) * 0.16 * speed_ratio
	if _attack_anim_timer > 0.0:
		var swipe_u: float = 1.0 - (_attack_anim_timer / 0.48)
		var swipe_arc: float = sin(swipe_u * PI) * 1.15
		_left_arm_pivot.rotation.x = base_arm_pitch - swipe_arc * 0.75
		_right_arm_pivot.rotation.x = base_arm_pitch - swipe_arc * 1.05
		_torso_pivot.rotation.x += swipe_arc * 0.26
	else:
		_left_arm_pivot.rotation.x = base_arm_pitch
		_right_arm_pivot.rotation.x = base_arm_pitch + 0.12


func _ensure_synchronizer() -> void:
	_synchronizer = get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if _synchronizer == null:
		_synchronizer = MultiplayerSynchronizer.new()
		_synchronizer.name = "MultiplayerSynchronizer"
		_synchronizer.root_path = NodePath("..")
		_synchronizer.replication_interval = 0.05
		_synchronizer.delta_interval = 0.05
		var config := SceneReplicationConfig.new()
		for prop in [
			NodePath(":sync_position"),
			NodePath(":sync_yaw"),
			NodePath(":sync_speed_ratio"),
			NodePath(":sync_attacking"),
			NodePath(":sync_is_dead"),
			NodePath(":sync_death_fall_dir"),
			NodePath(":sync_health"),
			NodePath(":sync_status_mask"),
		]:
			config.add_property(prop)
			config.property_set_replication_mode(prop, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
		_synchronizer.replication_config = config
		add_child(_synchronizer)
	_synchronizer.set_multiplayer_authority(1)


func _build_collision() -> void:
	_body_collider = CollisionShape3D.new()
	_body_collider.name = "BodyCollider"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.78
	_body_collider.shape = capsule
	_body_collider.position = Vector3(0.0, 0.89, 0.0)
	add_child(_body_collider)


func _build_navigation_agent() -> void:
	_nav_agent = NavigationAgent3D.new()
	_nav_agent.name = "NavigationAgent3D"
	_nav_agent.path_desired_distance = 0.65
	_nav_agent.target_desired_distance = 1.45
	_nav_agent.path_max_distance = 2.0
	_nav_agent.avoidance_enabled = true
	_nav_agent.radius = 0.48
	_nav_agent.neighbor_distance = 3.2
	_nav_agent.max_neighbors = 10
	_nav_agent.time_horizon_agents = 0.8
	_nav_agent.max_speed = move_speed
	_nav_agent.velocity_computed.connect(_on_velocity_computed)
	add_child(_nav_agent)


func _build_articulated_rig() -> void:
	_visual_rig = Node3D.new()
	_visual_rig.name = "VisualRig"
	add_child(_visual_rig)

	var skin_hue_shift: float = _rng.randf_range(-0.04, 0.04)
	var mat_skin := MeshBuilder.create_flat_material(Color(0.44 + skin_hue_shift, 0.54, 0.40), 0.90, 0.02)
	var coat_choices: Array[Color] = [
		Color(0.24, 0.28, 0.22),
		Color(0.26, 0.22, 0.21),
		Color(0.21, 0.24, 0.29),
		Color(0.32, 0.25, 0.19),
	]
	var mat_coat := MeshBuilder.create_flat_material(coat_choices[_rng.randi() % coat_choices.size()], 0.92, 0.04)
	var mat_pants := MeshBuilder.create_flat_material(Color(0.16, 0.17, 0.20), 0.94, 0.02)
	var mat_eyes := MeshBuilder.create_flat_material(
		Color(1.0, 0.48, 0.12), 0.25, 0.0, Color(1.0, 0.35, 0.08), 3.0
	)
	_register_flash_mat(mat_skin)
	_register_flash_mat(mat_coat)
	_register_flash_mat(mat_pants)

	MeshBuilder.add_mesh_part(
		_visual_rig, "Pelvis",
		MeshBuilder.create_faceted_box(Vector3(0.48, 0.22, 0.28)),
		mat_pants, Vector3(0.0, 0.84, 0.0)
	)

	_left_leg_pivot = Node3D.new()
	_left_leg_pivot.name = "LeftLegPivot"
	_left_leg_pivot.position = Vector3(-0.15, 0.78, 0.0)
	_visual_rig.add_child(_left_leg_pivot)
	MeshBuilder.add_mesh_part(_left_leg_pivot, "LeftLeg", MeshBuilder.create_faceted_box(Vector3(0.18, 0.78, 0.20)), mat_pants, Vector3(0.0, -0.39, 0.0))

	_right_leg_pivot = Node3D.new()
	_right_leg_pivot.name = "RightLegPivot"
	_right_leg_pivot.position = Vector3(0.15, 0.78, 0.0)
	_visual_rig.add_child(_right_leg_pivot)
	MeshBuilder.add_mesh_part(_right_leg_pivot, "RightLeg", MeshBuilder.create_faceted_box(Vector3(0.18, 0.78, 0.20)), mat_pants, Vector3(0.0, -0.39, 0.0))

	_torso_pivot = Node3D.new()
	_torso_pivot.name = "TorsoPivot"
	_torso_pivot.position = Vector3(0.0, 0.92, 0.0)
	_visual_rig.add_child(_torso_pivot)

	MeshBuilder.add_mesh_part(_torso_pivot, "Chest", MeshBuilder.create_faceted_box(Vector3(0.56, 0.56, 0.30)), mat_coat, Vector3(0.0, 0.28, 0.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "Shoulders", MeshBuilder.create_faceted_box(Vector3(0.68, 0.16, 0.32)), mat_coat, Vector3(0.0, 0.50, 0.0))

	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 0.60, 0.03)
	_torso_pivot.add_child(_head_pivot)

	MeshBuilder.add_mesh_part(_head_pivot, "Cranium", MeshBuilder.create_faceted_box(Vector3(0.36, 0.36, 0.36)), mat_skin, Vector3(0.0, 0.20, 0.0))
	MeshBuilder.add_mesh_part(_head_pivot, "Jaw", MeshBuilder.create_faceted_box(Vector3(0.28, 0.12, 0.28)), mat_skin, Vector3(0.0, 0.04, 0.05))
	var eye_mesh := MeshBuilder.create_faceted_box(Vector3(0.075, 0.055, 0.04))
	MeshBuilder.add_mesh_part(_head_pivot, "EyeL", eye_mesh, mat_eyes, Vector3(-0.085, 0.22, 0.18), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_head_pivot, "EyeR", eye_mesh, mat_eyes, Vector3(0.085, 0.22, 0.18), Vector3.ZERO, false)

	_left_arm_pivot = Node3D.new()
	_left_arm_pivot.name = "LeftArmPivot"
	_left_arm_pivot.position = Vector3(-0.39, 0.48, 0.0)
	_torso_pivot.add_child(_left_arm_pivot)
	MeshBuilder.add_mesh_part(_left_arm_pivot, "UpperArmL", MeshBuilder.create_faceted_box(Vector3(0.15, 0.36, 0.15)), mat_coat, Vector3(0.0, -0.16, 0.0))
	MeshBuilder.add_mesh_part(_left_arm_pivot, "ForeArmL", MeshBuilder.create_faceted_box(Vector3(0.13, 0.36, 0.13)), mat_skin, Vector3(0.0, -0.48, 0.03))

	_right_arm_pivot = Node3D.new()
	_right_arm_pivot.name = "RightArmPivot"
	_right_arm_pivot.position = Vector3(0.39, 0.48, 0.0)
	_torso_pivot.add_child(_right_arm_pivot)
	MeshBuilder.add_mesh_part(_right_arm_pivot, "UpperArmR", MeshBuilder.create_faceted_box(Vector3(0.15, 0.36, 0.15)), mat_coat, Vector3(0.0, -0.16, 0.0))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "ForeArmR", MeshBuilder.create_faceted_box(Vector3(0.13, 0.36, 0.13)), mat_skin, Vector3(0.0, -0.48, 0.03))


func _build_hitboxes() -> void:
	_head_hitbox = ZombieHitbox.new()
	_head_hitbox.name = "HeadHitbox"
	_head_hitbox.configure(self, ZombieHitbox.HitZone.HEAD, HEADSHOT_MULTIPLIER)
	var head_col := CollisionShape3D.new()
	var head_shape := SphereShape3D.new()
	head_shape.radius = 0.27
	head_col.shape = head_shape
	head_col.position = Vector3(0.0, 0.20, 0.02)
	_head_hitbox.add_child(head_col)
	_head_pivot.add_child(_head_hitbox)

	_body_hitbox = ZombieHitbox.new()
	_body_hitbox.name = "BodyHitbox"
	_body_hitbox.configure(self, ZombieHitbox.HitZone.BODY, 1.0)
	var body_col := CollisionShape3D.new()
	var body_shape := BoxShape3D.new()
	body_shape.size = Vector3(0.74, 1.40, 0.52)
	body_col.shape = body_shape
	body_col.position = Vector3(0.0, 0.78, 0.0)
	_body_hitbox.add_child(body_col)
	add_child(_body_hitbox)


func _register_flash_mat(mat: StandardMaterial3D) -> void:
	_flashable_materials.append(mat)
	_base_colors.append(mat.albedo_color)
