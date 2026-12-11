class_name ZombieEnemy
extends CharacterBody3D

## Articulated low-poly zombie with separate Head and Body hitboxes, NavigationAgent3D pathing,
## obstacle avoidance, hit flash feedback, procedural shambling/attack animation, melee cooldowns,
## Milestone 5 host-authoritative multiplayer AI + MultiplayerSynchronizer replication,
## and Milestone 6 Special Enemy Archetypes (Volatile Runner, Armored Brute, Acid Spitter).

signal died(zombie: ZombieEnemy, was_headshot: bool)

enum Archetype {
	WALKER = 0,
	VOLATILE_RUNNER = 1,
	ARMORED_BRUTE = 2,
	ACID_SPITTER = 3,
}

enum SpecialState {
	NONE = 0,
	VOLATILE_FUSING = 1,
	BRUTE_SLAM_WINDUP = 2,
	SPITTER_WINDUP = 3,
	BRUTE_CHARGING = 4,
}

const HEADSHOT_MULTIPLIER: float = 2.5
const GRAVITY: float = 22.0

# Volatile Runner constants
const VOLATILE_TRIGGER_RANGE: float = 1.65
const VOLATILE_FUSE_DURATION: float = 0.65
const VOLATILE_DEATH_FUSE_DURATION: float = 0.42
const VOLATILE_BLAST_RADIUS: float = 4.3
const VOLATILE_MAX_PLAYER_DMG: float = 36.0
const VOLATILE_MIN_PLAYER_DMG: float = 12.0
const VOLATILE_ZOMBIE_KNOCKBACK: float = 7.8

# Armored Brute constants
const ARMOR_BODY_DAMAGE_MULT: float = 0.40
const ARMOR_PAP_BONUS_MULT: float = 1.35
const BRUTE_SLAM_RANGE: float = 2.95
const BRUTE_SLAM_RADIUS: float = 3.55
const BRUTE_SLAM_WINDUP: float = 0.44
const BRUTE_SLAM_COOLDOWN: float = 4.6
const BRUTE_CHARGE_COOLDOWN: float = 6.5
const BRUTE_CHARGE_DURATION: float = 1.25

# Acid Spitter constants
const SPITTER_MIN_RANGE: float = 7.2
const SPITTER_MAX_RANGE: float = 13.0
const SPITTER_FIRE_MAX_RANGE: float = 14.5
const SPITTER_WINDUP_DURATION: float = 0.40
const SPITTER_COOLDOWN: float = 3.6

var archetype: Archetype = Archetype.WALKER
var max_health: float = 100.0
var current_health: float = 100.0
var move_speed: float = 3.2
var attack_damage: float = 20.0
var attack_range: float = 1.9
var attack_hit_reach: float = 2.35
var attack_cooldown: float = 1.15

# Armored Brute armor pool
var armor_max_health: float = 0.0
var armor_health: float = 0.0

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
var sync_archetype: int = Archetype.WALKER
var sync_armor_intact: bool = false
var sync_fuse_ratio: float = 0.0
var sync_special_state: int = SpecialState.NONE

var _is_dead: bool = false
var _death_timer: float = 0.0
var _death_fall_dir: float = 1.0
var _remote_initialized: bool = false
var _remote_death_applied: bool = false
var _applied_archetype: int = -1
var _remote_armor_shown: bool = true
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

# Archetype special state timers
var _special_state: SpecialState = SpecialState.NONE
var _special_cd_timer: float = 1.2
var _slam_cd_timer: float = 1.5
var _special_action_timer: float = 0.0
var _volatile_fusing: bool = false
var _volatile_fuse_elapsed: float = 0.0
var _volatile_fuse_total: float = VOLATILE_FUSE_DURATION
var _volatile_detonated: bool = false
var _pending_death_detonation: bool = false
var _suppress_volatile_blast: bool = false
var _alert_played: bool = false
var _strafe_sign: float = 1.0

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
var _armor_plate_nodes: Array[Node3D] = []
var _accent_light: OmniLight3D

var _body_hitbox: ZombieHitbox
var _head_hitbox: ZombieHitbox
var _body_collider: CollisionShape3D

# Materials & meshes cached for hit-flash / status-tint feedback
var _flashable_materials: Array[StandardMaterial3D] = []
var _base_colors: Array[Color] = []
var _tinted_meshes: Array[MeshInstance3D] = []
var _base_instance_tints: Array[Color] = []

# Visual-only per-zombie spawn variation (does not affect hitboxes or network sync)
var _visual_height_scale: float = 1.0
var _visual_width_scale: float = 1.0
var _head_tilt_offset: float = 0.0
var _head_yaw_offset: float = 0.0
var _limp_bias: float = 0.0
var _arm_asym: float = 0.0

static var _mesh_cache: Dictionary = {}


static func get_archetype_display_name(arch: int) -> String:
	match arch:
		Archetype.VOLATILE_RUNNER:
			return "VOLATILE RUNNER"
		Archetype.ARMORED_BRUTE:
			return "ARMORED BRUTE"
		Archetype.ACID_SPITTER:
			return "ACID SPITTER"
		_:
			return "WALKER"


func _enter_tree() -> void:
	set_multiplayer_authority(1)


func configure_archetype(new_archetype: Archetype) -> void:
	archetype = new_archetype
	sync_archetype = int(new_archetype)
	if archetype == Archetype.ARMORED_BRUTE:
		attack_range = 2.35
		attack_hit_reach = 3.0
		attack_cooldown = 1.45
		sync_armor_intact = true
	elif archetype == Archetype.VOLATILE_RUNNER:
		attack_range = 1.65
		attack_hit_reach = 2.1
		attack_cooldown = 0.95
	elif archetype == Archetype.ACID_SPITTER:
		attack_range = 1.85
		attack_hit_reach = 2.2
		attack_cooldown = 1.25


func configure_stats(health_val: float, speed_val: float, damage_val: float, player_ref: Node3D) -> void:
	max_health = health_val
	current_health = health_val
	sync_health = health_val
	move_speed = speed_val
	attack_damage = damage_val
	target_player = player_ref
	if archetype == Archetype.ARMORED_BRUTE:
		armor_max_health = max_health * 0.45
		armor_health = armor_max_health
		sync_armor_intact = true
	else:
		armor_max_health = 0.0
		armor_health = 0.0
		sync_armor_intact = false
	if _nav_agent != null:
		_nav_agent.max_speed = move_speed


func is_elite() -> bool:
	return archetype != Archetype.WALKER


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _ready() -> void:
	add_to_group(&"zombies")
	_rng.randomize()
	_anim_phase = _rng.randf_range(0.0, TAU)
	_groan_timer = _rng.randf_range(2.2, 6.5)
	_strafe_sign = 1.0 if _rng.randf() > 0.5 else -1.0
	_visual_height_scale = _rng.randf_range(0.94, 1.07)
	_visual_width_scale = _rng.randf_range(0.94, 1.04)
	_head_tilt_offset = _rng.randf_range(-0.22, 0.22)
	_head_yaw_offset = _rng.randf_range(-0.14, 0.14)
	_limp_bias = _rng.randf_range(-0.24, 0.24)
	_arm_asym = _rng.randf_range(-0.20, 0.20)

	# Respect replicated sync_archetype on client spawns
	archetype = _int_to_archetype(sync_archetype)

	collision_layer = 4 # Layer 3: EnemyBody
	collision_mask = 1 | 4 # World + other EnemyBodies

	_build_collision()
	_build_navigation_agent()
	_build_articulated_rig()
	_build_hitboxes()
	_apply_archetype_scale()
	_ensure_synchronizer()

	if _is_authoritative():
		sync_position = global_position
		sync_yaw = rotation.y
		sync_health = current_health
		sync_archetype = int(archetype)
		sync_armor_intact = (archetype == Archetype.ARMORED_BRUTE and armor_health > 0.0)
	else:
		if _nav_agent != null:
			_nav_agent.avoidance_enabled = false
		_apply_armor_visual_state(sync_armor_intact)


func _is_authoritative() -> bool:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		return NetworkManager.is_host()
	return true


func _int_to_archetype(val: int) -> Archetype:
	match val:
		Archetype.VOLATILE_RUNNER:
			return Archetype.VOLATILE_RUNNER
		Archetype.ARMORED_BRUTE:
			return Archetype.ARMORED_BRUTE
		Archetype.ACID_SPITTER:
			return Archetype.ACID_SPITTER
		_:
			return Archetype.WALKER


func _physics_process(delta: float) -> void:
	_update_hit_flash(delta)

	if not _is_authoritative():
		_process_client_proxy(delta)
		return

	if _is_dead:
		if _pending_death_detonation:
			_volatile_fuse_elapsed += delta
			var ratio: float = clampf(_volatile_fuse_elapsed / maxf(_volatile_fuse_total, 0.1), 0.0, 1.0)
			sync_fuse_ratio = ratio
			_apply_volatile_swell_visual(ratio)
			if _volatile_fuse_elapsed >= _volatile_fuse_total:
				_pending_death_detonation = false
				_detonate_volatile()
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

	if _special_cd_timer > 0.0:
		_special_cd_timer = maxf(0.0, _special_cd_timer - delta)
	if _slam_cd_timer > 0.0:
		_slam_cd_timer = maxf(0.0, _slam_cd_timer - delta)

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

	# Handle Volatile Runner active proximity fuse
	if _volatile_fusing:
		_volatile_fuse_elapsed += delta
		var ratio: float = clampf(_volatile_fuse_elapsed / maxf(_volatile_fuse_total, 0.1), 0.0, 1.0)
		sync_fuse_ratio = ratio
		_apply_volatile_swell_visual(ratio)
		velocity.x = lerpf(velocity.x, 0.0, minf(delta * 8.0, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, minf(delta * 8.0, 1.0))
		if _nav_agent != null:
			_nav_agent.set_velocity(Vector3.ZERO)
		move_and_slide()
		if _volatile_fuse_elapsed >= _volatile_fuse_total:
			_volatile_fusing = false
			_detonate_volatile()
			_enter_death_state(false, Vector3.UP)
			return
		_push_host_sync(0.0)
		return

	# Handle Armored Brute slam windup
	if _special_state == SpecialState.BRUTE_SLAM_WINDUP:
		_special_action_timer -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		if _nav_agent != null:
			_nav_agent.set_velocity(Vector3.ZERO)
		if target_player != null and is_instance_valid(target_player):
			var flat_t := Vector3(target_player.global_position.x - global_position.x, 0.0, target_player.global_position.z - global_position.z)
			_face_direction(flat_t, delta)
		move_and_slide()
		_update_locomotion_animation(delta, 0.15)
		if _special_action_timer <= 0.0:
			_special_state = SpecialState.NONE
			_execute_brute_slam()
		_push_host_sync(0.15)
		return

	# Handle Acid Spitter spit windup
	if _special_state == SpecialState.SPITTER_WINDUP:
		_special_action_timer -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		if _nav_agent != null:
			_nav_agent.set_velocity(Vector3.ZERO)
		if target_player != null and is_instance_valid(target_player):
			var flat_s := Vector3(target_player.global_position.x - global_position.x, 0.0, target_player.global_position.z - global_position.z)
			_face_direction(flat_s, delta)
		move_and_slide()
		_update_locomotion_animation(delta, 0.12)
		if _special_action_timer <= 0.0:
			_special_state = SpecialState.NONE
			_execute_acid_spit()
		_push_host_sync(0.12)
		return

	# Brute charge countdown
	if _special_state == SpecialState.BRUTE_CHARGING:
		_special_action_timer -= delta
		if _special_action_timer <= 0.0:
			_special_state = SpecialState.NONE

	var effective_speed: float = get_effective_move_speed()
	if _special_state == SpecialState.BRUTE_CHARGING:
		effective_speed *= 1.55

	var horizontal_vel: Vector3 = Vector3.ZERO
	if target_player != null and is_instance_valid(target_player):
		var to_player: Vector3 = target_player.global_position - global_position
		var flat_to_player := Vector3(to_player.x, 0.0, to_player.z)
		var dist_to_player: float = flat_to_player.length()

		# Elite arrival alert cue when closing into audible engagement range
		if is_elite() and not _alert_played and dist_to_player <= 18.0:
			_alert_played = true
			_broadcast_alert_sfx()

		match archetype:
			Archetype.VOLATILE_RUNNER:
				if dist_to_player <= VOLATILE_TRIGGER_RANGE and _is_target_standing():
					_face_direction(flat_to_player, delta)
					_start_volatile_fuse(VOLATILE_FUSE_DURATION)
					horizontal_vel = Vector3.ZERO
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				else:
					horizontal_vel = _steer_toward_target(flat_to_player, effective_speed, delta)

			Archetype.ARMORED_BRUTE:
				if dist_to_player <= BRUTE_SLAM_RANGE and _slam_cd_timer <= 0.0 and _is_target_standing():
					_special_state = SpecialState.BRUTE_SLAM_WINDUP
					_special_action_timer = BRUTE_SLAM_WINDUP
					_slam_cd_timer = BRUTE_SLAM_COOLDOWN
					_attack_anim_timer = BRUTE_SLAM_WINDUP + 0.25
					_broadcast_alert_sfx()
					horizontal_vel = Vector3.ZERO
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				elif dist_to_player <= attack_range:
					_special_state = SpecialState.NONE
					_face_direction(flat_to_player, delta)
					_try_start_attack()
					horizontal_vel = Vector3.ZERO
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				else:
					if _special_state == SpecialState.NONE and _special_cd_timer <= 0.0 and dist_to_player >= 4.2 and dist_to_player <= 9.8:
						_special_state = SpecialState.BRUTE_CHARGING
						_special_action_timer = BRUTE_CHARGE_DURATION
						_special_cd_timer = BRUTE_CHARGE_COOLDOWN
						_broadcast_alert_sfx()
					horizontal_vel = _steer_toward_target(flat_to_player, effective_speed, delta)

			Archetype.ACID_SPITTER:
				if dist_to_player <= attack_range:
					_face_direction(flat_to_player, delta)
					_try_start_attack()
					horizontal_vel = Vector3.ZERO
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				elif dist_to_player <= SPITTER_FIRE_MAX_RANGE and dist_to_player >= 4.2 and _special_cd_timer <= 0.0 and _is_target_standing() and _has_line_of_sight_to_target():
					_special_state = SpecialState.SPITTER_WINDUP
					_special_action_timer = SPITTER_WINDUP_DURATION
					_special_cd_timer = SPITTER_COOLDOWN * _rng.randf_range(0.90, 1.15)
					_face_direction(flat_to_player, delta)
					horizontal_vel = Vector3.ZERO
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				elif dist_to_player < SPITTER_MIN_RANGE:
					# Maintain mid-range spacing by backpedaling/strafing laterally while watching player
					var away_dir: Vector3 = -flat_to_player.normalized()
					var side_dir := Vector3(-away_dir.z, 0.0, away_dir.x) * _strafe_sign
					var kite_dir: Vector3 = (away_dir * 0.72 + side_dir * 0.55).normalized()
					horizontal_vel = kite_dir * (effective_speed * 0.85)
					_face_direction(flat_to_player, delta)
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				elif dist_to_player <= SPITTER_MAX_RANGE:
					# Ideal mid-range zone: strafe subtly while waiting for spit cooldown
					var to_dir: Vector3 = flat_to_player.normalized()
					var strafe_dir := Vector3(-to_dir.z, 0.0, to_dir.x) * _strafe_sign
					horizontal_vel = strafe_dir * (effective_speed * 0.58)
					_face_direction(flat_to_player, delta)
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				else:
					horizontal_vel = _steer_toward_target(flat_to_player, effective_speed, delta)

			_:
				if dist_to_player <= attack_range:
					_face_direction(flat_to_player, delta)
					_try_start_attack()
					horizontal_vel = Vector3.ZERO
					if _nav_agent != null:
						_nav_agent.set_velocity(Vector3.ZERO)
				else:
					horizontal_vel = _steer_toward_target(flat_to_player, effective_speed, delta)

	velocity.x = horizontal_vel.x
	velocity.z = horizontal_vel.z
	move_and_slide()

	var speed_ratio: float = clampf(Vector2(velocity.x, velocity.z).length() / maxf(move_speed, 0.1), 0.0, 1.45)
	_update_locomotion_animation(delta, speed_ratio)
	_push_host_sync(speed_ratio)


func _steer_toward_target(flat_to_player: Vector3, effective_speed: float, delta: float) -> Vector3:
	_repath_timer -= delta
	if _repath_timer <= 0.0:
		_repath_timer = 0.20
		if _nav_agent != null and target_player != null:
			_nav_agent.target_position = target_player.global_position

	var desired_dir: Vector3 = _compute_navigation_direction(flat_to_player)
	var desired_vel: Vector3 = desired_dir * effective_speed
	if _nav_agent != null:
		_nav_agent.max_speed = effective_speed
		_nav_agent.set_velocity(desired_vel)

	var horiz: Vector3 = Vector3(_safe_velocity.x, 0.0, _safe_velocity.z) if _has_safe_velocity else desired_vel
	if horiz.length_squared() > 0.04:
		_face_direction(horiz, delta)
	elif flat_to_player.length_squared() > 0.01:
		_face_direction(flat_to_player, delta)
	return horiz


func _is_target_standing() -> bool:
	if target_player == null or not is_instance_valid(target_player):
		return false
	if target_player is PlayerController:
		return (target_player as PlayerController).is_standing()
	return true


func _has_line_of_sight_to_target() -> bool:
	if target_player == null or not is_instance_valid(target_player):
		return false
	var world_3d: World3D = get_world_3d()
	if world_3d == null:
		return true
	var from_pos: Vector3 = global_position + Vector3(0.0, 1.45, 0.0)
	var to_pos: Vector3 = target_player.global_position + Vector3(0.0, 1.25, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos)
	query.collision_mask = 1 # World obstacles
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var hit: Dictionary = world_3d.direct_space_state.intersect_ray(query)
	return hit.is_empty()


func _push_host_sync(speed_ratio: float) -> void:
	sync_position = global_position
	sync_yaw = rotation.y
	sync_speed_ratio = speed_ratio
	sync_attacking = _attack_anim_timer > 0.0
	sync_is_dead = _is_dead
	sync_death_fall_dir = _death_fall_dir
	sync_health = current_health
	sync_archetype = int(archetype)
	sync_armor_intact = (archetype == Archetype.ARMORED_BRUTE and armor_health > 0.0)
	sync_special_state = int(_special_state)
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

	if sync_archetype != _applied_archetype:
		archetype = _int_to_archetype(sync_archetype)
		_rebuild_visual_rig_for_archetype()
		_apply_archetype_scale()
		_apply_armor_visual_state(sync_armor_intact)

	if archetype == Archetype.ARMORED_BRUTE and sync_armor_intact != _remote_armor_shown:
		_apply_armor_visual_state(sync_armor_intact)

	if sync_fuse_ratio > 0.01:
		_apply_volatile_swell_visual(sync_fuse_ratio)

	if sync_is_dead:
		if not _remote_death_applied:
			_remote_death_applied = true
			_is_dead = true
			_death_timer = 0.0
			_death_fall_dir = sync_death_fall_dir
			_disable_dead_collisions()
			AudioManager.play_zombie_death(global_position + Vector3(0.0, 1.2, 0.0), int(archetype))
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

	# Mirror status mask & special state visuals on client
	_special_state = _int_to_special_state(sync_special_state)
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


func _int_to_special_state(val: int) -> SpecialState:
	match val:
		SpecialState.VOLATILE_FUSING:
			return SpecialState.VOLATILE_FUSING
		SpecialState.BRUTE_SLAM_WINDUP:
			return SpecialState.BRUTE_SLAM_WINDUP
		SpecialState.SPITTER_WINDUP:
			return SpecialState.SPITTER_WINDUP
		SpecialState.BRUTE_CHARGING:
			return SpecialState.BRUTE_CHARGING
		_:
			return SpecialState.NONE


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


func apply_knockback_stagger(impulse_velocity: Vector3, duration: float = 0.45) -> void:
	if _is_dead or not _is_authoritative():
		return
	var resist: float = 0.45 if archetype == Archetype.ARMORED_BRUTE else 1.0
	_stagger_timer = maxf(_stagger_timer, duration * resist)
	_knockback_velocity = Vector3(impulse_velocity.x, 0.0, impulse_velocity.z) * resist
	if _special_state == SpecialState.SPITTER_WINDUP:
		_special_state = SpecialState.NONE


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


func has_intact_armor() -> bool:
	return archetype == Archetype.ARMORED_BRUTE and armor_health > 0.0


func receive_damage(
	base_damage: float,
	zone_multiplier: float,
	was_headshot: bool,
	hit_point: Vector3,
	hit_normal: Vector3,
	attacker_peer_id: int = 1,
	pap_tier: int = 0
) -> Dictionary:
	if _is_dead or not _is_authoritative():
		return {"hit": false, "is_headshot": false, "is_kill": false, "damage": 0.0, "armor_hit": false, "armor_broken": false}

	last_attacker_peer_id = attacker_peer_id
	var cryo_mult: float = 1.25 if _cryo_timer > 0.0 else 1.0
	var total_damage: float = base_damage * zone_multiplier * cryo_mult
	var armor_hit: bool = false
	var armor_broken: bool = false

	if PowerUpManager.is_insta_kill_active:
		total_damage = maxf(total_damage, current_health + 10.0)
	elif archetype == Archetype.ARMORED_BRUTE and armor_health > 0.0:
		armor_hit = true
		var armor_chip: float = base_damage
		if pap_tier > 0:
			# Pack-a-Punched weapons bypass armor reduction and shred armor faster
			armor_chip = base_damage * ARMOR_PAP_BONUS_MULT
			total_damage *= 1.15
		elif was_headshot:
			# Headshots bypass body-plate reduction and crack armor faster
			armor_chip = base_damage * 1.25
		else:
			# Standard body shots against intact armor deal reduced damage
			total_damage *= ARMOR_BODY_DAMAGE_MULT

		armor_health = maxf(0.0, armor_health - armor_chip)
		if armor_health <= 0.0:
			armor_broken = true
			sync_armor_intact = false
			_stagger_timer = maxf(_stagger_timer, 0.45)
			if NetworkManager != null and NetworkManager.is_multiplayer_active():
				rpc_play_armor_break.rpc()
			else:
				_apply_armor_break_fx()

	current_health -= total_damage
	sync_health = current_health

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_hit_flash.rpc(was_headshot, armor_hit and not was_headshot and pap_tier <= 0)
	else:
		_trigger_hit_flash(was_headshot, armor_hit and not was_headshot and pap_tier <= 0)

	# Slight physical stagger on headshots so precision shots feel impactful
	if was_headshot and current_health > 0.0:
		var stagger_scale: float = 0.55 if archetype == Archetype.ARMORED_BRUTE else 1.0
		_stagger_timer = maxf(_stagger_timer, 0.14 * stagger_scale)
		var push_dir := Vector3(-hit_normal.x, 0.0, -hit_normal.z)
		if push_dir.length_squared() < 0.01:
			push_dir = (global_position - hit_point)
			push_dir.y = 0.0
		_knockback_velocity = push_dir.normalized() * (3.8 * stagger_scale)

	var killed: bool = current_health <= 0.0
	if killed:
		_enter_death_state(was_headshot, hit_normal)

	return {
		"hit": true,
		"is_headshot": was_headshot,
		"is_kill": killed,
		"damage": total_damage,
		"armor_hit": armor_hit and not was_headshot and pap_tier <= 0,
		"armor_broken": armor_broken,
	}


func kill_by_nuke() -> bool:
	if _is_dead or not _is_authoritative():
		return false
	_suppress_volatile_blast = true
	_volatile_fusing = false
	current_health = 0.0
	sync_health = 0.0
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_hit_flash.rpc(true, false)
	else:
		_trigger_hit_flash(true, false)
	_enter_death_state(false, Vector3.UP)
	return true


@rpc("authority", "call_local", "unreliable")
func rpc_play_hit_flash(was_headshot: bool, is_armor_clang: bool = false) -> void:
	_trigger_hit_flash(was_headshot, is_armor_clang)


@rpc("authority", "call_local", "unreliable")
func rpc_play_alert_sfx(arch: int) -> void:
	AudioManager.play_zombie_alert(global_position + Vector3(0.0, 1.5, 0.0), arch)


@rpc("authority", "call_local", "unreliable")
func rpc_play_attack_sfx(arch: int) -> void:
	AudioManager.play_zombie_attack(global_position + Vector3(0.0, 1.4, 0.0), arch)


@rpc("authority", "call_local", "reliable")
func rpc_play_volatile_fuse() -> void:
	AudioManager.play_volatile_fuse(global_position + Vector3(0.0, 1.2, 0.0))


@rpc("authority", "call_local", "reliable")
func rpc_play_volatile_explosion(blast_pos: Vector3) -> void:
	AudioManager.play_volatile_explosion(blast_pos)
	if not _is_headless():
		_spawn_volatile_explosion_fx(blast_pos)
		_apply_local_camera_shake(blast_pos, 11.5, 0.55)


@rpc("authority", "call_local", "reliable")
func rpc_play_armor_break() -> void:
	_apply_armor_break_fx()


@rpc("authority", "call_local", "reliable")
func rpc_play_brute_slam(slam_pos: Vector3) -> void:
	AudioManager.play_brute_slam(slam_pos)
	if not _is_headless():
		_spawn_brute_slam_fx(slam_pos)
		_apply_local_camera_shake(slam_pos, 13.5, 0.65)


@rpc("authority", "call_local", "reliable")
func rpc_spawn_acid_spit(start_pos: Vector3, target_pos: Vector3) -> void:
	_spawn_acid_projectile_local(start_pos, target_pos, _is_authoritative())


func is_alive() -> bool:
	return not _is_dead


# ------------------------------------------------------------------------------
# Special Archetype Ability Implementations
# ------------------------------------------------------------------------------

func _broadcast_alert_sfx() -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_alert_sfx.rpc(int(archetype))
	else:
		AudioManager.play_zombie_alert(global_position + Vector3(0.0, 1.5, 0.0), int(archetype))


func _start_volatile_fuse(fuse_duration: float) -> void:
	if _volatile_fusing or _volatile_detonated:
		return
	_volatile_fusing = true
	_special_state = SpecialState.VOLATILE_FUSING
	_volatile_fuse_elapsed = 0.0
	_volatile_fuse_total = maxf(fuse_duration, 0.2)
	sync_fuse_ratio = 0.05
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_volatile_fuse.rpc()
	else:
		AudioManager.play_volatile_fuse(global_position + Vector3(0.0, 1.2, 0.0))


func _detonate_volatile() -> void:
	if _volatile_detonated:
		return
	_volatile_detonated = true
	_volatile_fusing = false
	_pending_death_detonation = false
	sync_fuse_ratio = 1.0

	var blast_pos: Vector3 = global_position + Vector3(0.0, 1.0, 0.0)

	# Authoritative AOE splash to nearby standing players + knockback/stagger to nearby zombies
	if _is_authoritative():
		var tree: SceneTree = get_tree()
		if tree != null:
			for p_node in tree.get_nodes_in_group(&"players"):
				if not is_instance_valid(p_node) or not (p_node is PlayerController):
					continue
				var p := p_node as PlayerController
				if not p.is_standing():
					continue
				var dist: float = blast_pos.distance_to(p.global_position + Vector3(0.0, 0.9, 0.0))
				if dist <= VOLATILE_BLAST_RADIUS:
					var falloff: float = clampf(dist / VOLATILE_BLAST_RADIUS, 0.0, 1.0)
					var dmg: float = lerpf(VOLATILE_MAX_PLAYER_DMG, VOLATILE_MIN_PLAYER_DMG, falloff)
					p.apply_server_damage(dmg, blast_pos)

			for z_node in tree.get_nodes_in_group(&"zombies"):
				if not is_instance_valid(z_node) or not (z_node is ZombieEnemy) or z_node == self:
					continue
				var other := z_node as ZombieEnemy
				if not other.is_alive():
					continue
				var to_other: Vector3 = other.global_position - global_position
				var flat_dist: float = Vector2(to_other.x, to_other.z).length()
				if flat_dist <= VOLATILE_BLAST_RADIUS:
					var push_dir := Vector3(to_other.x, 0.0, to_other.z)
					if push_dir.length_squared() < 0.001:
						push_dir = Vector3.FORWARD
					else:
						push_dir = push_dir.normalized()
					other.apply_knockback_stagger(push_dir * VOLATILE_ZOMBIE_KNOCKBACK, 0.72)

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_volatile_explosion.rpc(blast_pos)
	else:
		AudioManager.play_volatile_explosion(blast_pos)
		if not _is_headless():
			_spawn_volatile_explosion_fx(blast_pos)
			_apply_local_camera_shake(blast_pos, 11.5, 0.55)

	if _visual_rig != null:
		_visual_rig.visible = false


func _execute_brute_slam() -> void:
	if _is_dead:
		return
	var slam_pos: Vector3 = global_position + global_transform.basis.z * 0.95
	slam_pos.y = maxf(global_position.y, 0.04)

	var tree: SceneTree = get_tree()
	if tree != null:
		var slam_dmg: float = attack_damage * 1.25
		for p_node in tree.get_nodes_in_group(&"players"):
			if not is_instance_valid(p_node) or not (p_node is PlayerController):
				continue
			var p := p_node as PlayerController
			if not p.is_standing():
				continue
			var to_p: Vector3 = p.global_position - slam_pos
			var flat_d: float = Vector2(to_p.x, to_p.z).length()
			if flat_d <= BRUTE_SLAM_RADIUS and absf(to_p.y) < 1.9:
				var falloff: float = lerpf(1.0, 0.55, clampf(flat_d / BRUTE_SLAM_RADIUS, 0.0, 1.0))
				p.apply_server_damage(slam_dmg * falloff, slam_pos)

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_brute_slam.rpc(slam_pos)
	else:
		AudioManager.play_brute_slam(slam_pos)
		if not _is_headless():
			_spawn_brute_slam_fx(slam_pos)
			_apply_local_camera_shake(slam_pos, 13.5, 0.65)


func _execute_acid_spit() -> void:
	if _is_dead or target_player == null or not is_instance_valid(target_player):
		return
	var start_pos: Vector3 = global_position + Vector3(0.0, 1.55, 0.0) + global_transform.basis.z * 0.42
	var target_pos: Vector3 = target_player.global_position
	if target_player is CharacterBody3D:
		var vel: Vector3 = (target_player as CharacterBody3D).velocity
		target_pos += Vector3(vel.x, 0.0, vel.z) * 0.30
	target_pos.y = maxf(target_pos.y, 0.05)

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_spawn_acid_spit.rpc(start_pos, target_pos)
	else:
		_spawn_acid_projectile_local(start_pos, target_pos, true)


func _spawn_acid_projectile_local(start_pos: Vector3, target_pos: Vector3, authoritative: bool) -> void:
	AudioManager.play_acid_spit(start_pos)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var container: Node = tree.get_first_node_in_group(&"projectile_container")
	if container == null or not is_instance_valid(container):
		container = get_parent()
	if container == null or not is_instance_valid(container):
		return
	var proj := AcidSpitProjectile.new()
	proj.name = "AcidSpitProjectile"
	container.add_child(proj)
	proj.launch(start_pos, target_pos, authoritative)


func _apply_local_camera_shake(source_pos: Vector3, max_range: float, peak_intensity: float) -> void:
	if _is_headless():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group(&"players"):
		if not is_instance_valid(node) or not (node is PlayerController):
			continue
		var p := node as PlayerController
		if not p.is_local_player() or p.is_dead:
			continue
		var dist: float = p.global_position.distance_to(source_pos)
		if dist <= max_range and p.has_method("add_camera_shake"):
			var falloff: float = 1.0 - clampf(dist / max_range, 0.0, 1.0)
			p.call("add_camera_shake", peak_intensity * falloff * falloff, 0.34)


func _apply_volatile_swell_visual(ratio: float) -> void:
	if _visual_rig == null:
		return
	var base: Vector3 = _get_archetype_base_scale()
	var swell: float = 1.0 + ratio * 0.42
	_visual_rig.scale = Vector3(
		base.x * _visual_width_scale * swell,
		base.y * _visual_height_scale * (1.0 + ratio * 0.24),
		base.z * _visual_width_scale * swell
	)
	var pulse: float = 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.045)
	var glow_col: Color = Color(1.0, 0.42, 0.08).lerp(Color(1.0, 0.94, 0.55), ratio)
	for mat in _flashable_materials:
		mat.emission_enabled = true
		mat.emission = glow_col
		mat.emission_energy_multiplier = 1.2 + ratio * 3.0 * pulse
	var tint_boost: Color = Color.WHITE.lerp(glow_col * (1.8 + ratio * 1.4 * pulse), 0.35 + ratio * 0.55)
	for i in range(_tinted_meshes.size()):
		var mi := _tinted_meshes[i]
		if mi != null and is_instance_valid(mi):
			mi.set_instance_shader_parameter("instance_tint", _base_instance_tints[i] * tint_boost)
	if _accent_light != null and is_instance_valid(_accent_light):
		_accent_light.light_energy = 1.8 + ratio * 4.5 * pulse


func _apply_armor_break_fx() -> void:
	_apply_armor_visual_state(false)
	AudioManager.play_armor_break(global_position + Vector3(0.0, 1.35, 0.0))
	if not _is_headless():
		_spawn_armor_shards_fx(global_position + Vector3(0.0, 1.35, 0.0))


func _apply_armor_visual_state(intact: bool) -> void:
	_remote_armor_shown = intact
	for plate in _armor_plate_nodes:
		if plate != null and is_instance_valid(plate):
			plate.visible = intact


func _spawn_volatile_explosion_fx(blast_pos: Vector3) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var fx_root := Node3D.new()
	fx_root.name = "VolatileExplosionFX"
	scene_root.add_child(fx_root)
	fx_root.global_position = blast_pos

	var core := MeshInstance3D.new()
	core.mesh = MeshBuilder.create_faceted_sphere(0.65, 8, 5)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_core := MeshBuilder.create_unshaded_material(Color(1.0, 0.45, 0.10), 0.95)
	core.material_override = mat_core
	fx_root.add_child(core)

	var ring := MeshInstance3D.new()
	ring.mesh = MeshBuilder.create_faceted_cylinder(0.9, 1.1, 0.22, 10)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_ring := MeshBuilder.create_unshaded_material(Color(1.0, 0.80, 0.28), 0.72)
	ring.material_override = mat_ring
	fx_root.add_child(ring)

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.50, 0.14)
	flash.light_energy = 8.5
	flash.omni_range = 14.0
	flash.shadow_enabled = false
	fx_root.add_child(flash)

	var tween: Tween = fx_root.create_tween()
	tween.set_parallel(true)
	tween.tween_property(core, "scale", Vector3(5.2, 5.2, 5.2), 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat_core, "albedo_color:a", 0.0, 0.32)
	tween.tween_property(ring, "scale", Vector3(4.2, 1.0, 4.2), 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat_ring, "albedo_color:a", 0.0, 0.30)
	tween.tween_property(flash, "light_energy", 0.0, 0.28)
	tween.chain().tween_callback(fx_root.queue_free)


func _spawn_brute_slam_fx(slam_pos: Vector3) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var fx_root := Node3D.new()
	fx_root.name = "BruteSlamFX"
	scene_root.add_child(fx_root)
	fx_root.global_position = slam_pos

	var ring := MeshInstance3D.new()
	ring.mesh = MeshBuilder.create_faceted_cylinder(0.95, 1.15, 0.16, 10)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_ring := MeshBuilder.create_unshaded_material(Color(0.95, 0.72, 0.30), 0.80)
	ring.material_override = mat_ring
	fx_root.add_child(ring)

	var dust := MeshInstance3D.new()
	dust.mesh = MeshBuilder.create_faceted_sphere(0.55, 7, 4)
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_dust := MeshBuilder.create_unshaded_material(Color(0.62, 0.58, 0.50), 0.55)
	dust.material_override = mat_dust
	fx_root.add_child(dust)

	var tween: Tween = fx_root.create_tween()
	tween.set_parallel(true)
	tween.tween_property(ring, "scale", Vector3(3.4, 1.0, 3.4), 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat_ring, "albedo_color:a", 0.0, 0.32)
	tween.tween_property(dust, "scale", Vector3(4.2, 2.2, 4.2), 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat_dust, "albedo_color:a", 0.0, 0.36)
	tween.chain().tween_callback(fx_root.queue_free)


func _spawn_armor_shards_fx(origin_pos: Vector3) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var fx_root := Node3D.new()
	fx_root.name = "ArmorBreakFX"
	scene_root.add_child(fx_root)
	fx_root.global_position = origin_pos

	var mat_steel := MeshBuilder.create_unshaded_material(Color(0.75, 0.82, 0.90), 0.95)
	var shard_mesh := MeshBuilder.create_faceted_box(Vector3(0.24, 0.16, 0.08))
	var tween: Tween = fx_root.create_tween()
	tween.set_parallel(true)
	for i in range(6):
		var ang: float = float(i) * TAU / 6.0 + _rng.randf_range(-0.2, 0.2)
		var shard := MeshInstance3D.new()
		shard.mesh = shard_mesh
		shard.material_override = mat_steel
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx_root.add_child(shard)
		var dest := Vector3(cos(ang) * 1.65, _rng.randf_range(-0.6, 0.9), sin(ang) * 1.65)
		tween.tween_property(shard, "position", dest, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(shard, "rotation", Vector3(4.0, 5.0, 3.0), 0.38)
	tween.tween_property(mat_steel, "albedo_color:a", 0.0, 0.38)
	tween.chain().tween_callback(fx_root.queue_free)


# ------------------------------------------------------------------------------
# Core Navigation, Attack, Death & Animation
# ------------------------------------------------------------------------------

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
	_attack_windup_timer = 0.24 if archetype == Archetype.ARMORED_BRUTE else 0.20
	_attack_anim_timer = 0.56 if archetype == Archetype.ARMORED_BRUTE else 0.48
	_attack_cd_timer = attack_cooldown
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_play_attack_sfx.rpc(int(archetype))
	else:
		AudioManager.play_zombie_attack(global_position + Vector3(0.0, 1.4, 0.0), int(archetype))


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
				if is_elite():
					_broadcast_alert_sfx()
				else:
					AudioManager.play_zombie_groan(global_position + Vector3(0.0, 1.6, 0.0))


func _enter_death_state(was_headshot: bool, hit_normal: Vector3) -> void:
	_is_dead = true
	sync_is_dead = true
	_death_timer = 0.0
	_attack_windup_pending = false
	_special_state = SpecialState.NONE
	_volatile_fusing = false

	var forward: Vector3 = global_transform.basis.z
	_death_fall_dir = -1.0 if hit_normal.dot(forward) >= 0.0 else 1.0
	sync_death_fall_dir = _death_fall_dir

	_disable_dead_collisions()

	# Volatile Runner detonates on non-headshot death (unless killed by Nuke or already detonated)
	if archetype == Archetype.VOLATILE_RUNNER and (not was_headshot) and (not _suppress_volatile_blast) and (not _volatile_detonated):
		_pending_death_detonation = true
		_volatile_fuse_elapsed = 0.0
		_volatile_fuse_total = VOLATILE_DEATH_FUSE_DURATION
		sync_fuse_ratio = 0.15
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			rpc_play_volatile_fuse.rpc()
		else:
			AudioManager.play_volatile_fuse(global_position + Vector3(0.0, 1.2, 0.0))
	else:
		AudioManager.play_zombie_death(global_position + Vector3(0.0, 1.2, 0.0), int(archetype))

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
	if _visual_rig != null and not _pending_death_detonation:
		var collapse_t: float = clampf(_death_timer / 0.38, 0.0, 1.0)
		var eased: float = collapse_t * collapse_t
		_visual_rig.rotation.x = lerpf(0.0, _death_fall_dir * deg_to_rad(86.0), eased)
		_visual_rig.position.y = lerpf(0.0, 0.16, eased)

		if _death_timer > 1.35:
			var sink_t: float = clampf((_death_timer - 1.35) / 0.55, 0.0, 1.0)
			_visual_rig.position.y = lerpf(0.16, -0.95, sink_t)
	if allow_queue_free and _death_timer >= 1.95:
		queue_free()


func _trigger_hit_flash(was_headshot: bool, is_armor_clang: bool = false) -> void:
	_hit_flash_timer = 0.13 if was_headshot else 0.09
	_hit_flash_headshot = was_headshot
	var flash_color: Color
	if was_headshot:
		flash_color = Color(1.0, 0.72, 0.25)
	elif is_armor_clang:
		flash_color = Color(0.55, 0.78, 1.0)
	else:
		flash_color = Color(0.95, 0.28, 0.22)
	for mat in _flashable_materials:
		mat.emission_enabled = true
		mat.emission = flash_color
		mat.emission_energy_multiplier = 2.0 if was_headshot else 1.25
	var boost: float = 2.6 if was_headshot else 2.1
	var tint_mult := Color(
		1.0 + flash_color.r * boost,
		1.0 + flash_color.g * boost,
		1.0 + flash_color.b * boost,
		1.0
	)
	for i in range(_tinted_meshes.size()):
		var mi := _tinted_meshes[i]
		if mi != null and is_instance_valid(mi):
			mi.set_instance_shader_parameter("instance_tint", _base_instance_tints[i] * tint_mult)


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
	if _hit_flash_timer > 0.0 or _volatile_fusing or _pending_death_detonation:
		return
	if _shock_stun_timer > 0.0:
		for mat in _flashable_materials:
			mat.emission_enabled = true
			mat.emission = Color(0.24, 0.86, 1.0)
			mat.emission_energy_multiplier = 1.65
		_apply_instance_tint_mult(Color(0.65, 1.45, 1.75, 1.0))
	elif _burn_timer > 0.0:
		for mat in _flashable_materials:
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.36, 0.08)
			mat.emission_energy_multiplier = 1.35
		_apply_instance_tint_mult(Color(1.65, 0.85, 0.45, 1.0))
	elif _cryo_timer > 0.0:
		for mat in _flashable_materials:
			mat.emission_enabled = true
			mat.emission = Color(0.32, 0.78, 1.0)
			mat.emission_energy_multiplier = 0.95
		_apply_instance_tint_mult(Color(0.70, 1.15, 1.55, 1.0))
	else:
		for mat in _flashable_materials:
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0
		_apply_instance_tint_mult(Color.WHITE)


func _apply_instance_tint_mult(mult: Color) -> void:
	for i in range(_tinted_meshes.size()):
		var mi := _tinted_meshes[i]
		if mi != null and is_instance_valid(mi):
			mi.set_instance_shader_parameter("instance_tint", _base_instance_tints[i] * mult)


func _update_locomotion_animation(delta: float, speed_ratio: float) -> void:
	if _left_leg_pivot == null or _torso_pivot == null:
		return
	var stride_rate: float = 5.5 + move_speed * 1.15
	if archetype == Archetype.VOLATILE_RUNNER:
		stride_rate *= 1.25
	elif archetype == Archetype.ARMORED_BRUTE:
		stride_rate *= 0.82
	_anim_phase += delta * stride_rate * maxf(speed_ratio, 0.18)

	var leg_swing: float = sin(_anim_phase) * (0.76 if archetype == Archetype.VOLATILE_RUNNER else 0.62) * speed_ratio
	_left_leg_pivot.rotation.x = leg_swing * (1.0 + _limp_bias)
	_right_leg_pivot.rotation.x = -leg_swing * (1.0 - _limp_bias)

	var hunch: float = 0.22
	if archetype == Archetype.VOLATILE_RUNNER:
		hunch = 0.36
	elif archetype == Archetype.ACID_SPITTER:
		hunch = 0.30
	elif archetype == Archetype.ARMORED_BRUTE:
		hunch = 0.14

	_torso_pivot.rotation.z = sin(_anim_phase) * 0.085 * speed_ratio + _limp_bias * 0.14
	_torso_pivot.rotation.x = hunch + absf(cos(_anim_phase)) * 0.06 * speed_ratio
	_head_pivot.rotation.z = -sin(_anim_phase) * 0.11 + _head_tilt_offset
	_head_pivot.rotation.y = _head_yaw_offset
	_head_pivot.rotation.x = -0.10 + sin(_anim_phase * 2.0) * 0.04

	var base_arm_pitch: float = -1.24 + sin(_anim_phase) * 0.16 * speed_ratio
	if _special_state == SpecialState.BRUTE_SLAM_WINDUP:
		# Raise both heavy arms overhead before slamming down
		_left_arm_pivot.rotation.x = -2.85
		_right_arm_pivot.rotation.x = -2.85
		_torso_pivot.rotation.x = -0.18
	elif _special_state == SpecialState.SPITTER_WINDUP:
		# Lean head & torso back to hawk acid glob
		_head_pivot.rotation.x = -0.55
		_torso_pivot.rotation.x = -0.14
		_left_arm_pivot.rotation.x = -0.85
		_right_arm_pivot.rotation.x = -0.85
	elif _attack_anim_timer > 0.0:
		var swipe_u: float = 1.0 - clampf(_attack_anim_timer / 0.48, 0.0, 1.0)
		var swipe_arc: float = sin(swipe_u * PI) * 1.15
		_left_arm_pivot.rotation.x = base_arm_pitch - swipe_arc * 0.75
		_right_arm_pivot.rotation.x = base_arm_pitch - swipe_arc * 1.05
		_torso_pivot.rotation.x += swipe_arc * 0.26
	else:
		_left_arm_pivot.rotation.x = base_arm_pitch + _arm_asym
		_right_arm_pivot.rotation.x = base_arm_pitch + 0.14 - _arm_asym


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
			NodePath(":sync_archetype"),
			NodePath(":sync_armor_intact"),
			NodePath(":sync_fuse_ratio"),
			NodePath(":sync_special_state"),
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
	capsule.radius = 0.46 if archetype == Archetype.ARMORED_BRUTE else 0.38
	capsule.height = 2.15 if archetype == Archetype.ARMORED_BRUTE else 1.78
	_body_collider.shape = capsule
	_body_collider.position = Vector3(0.0, capsule.height * 0.5, 0.0)
	add_child(_body_collider)


func _build_navigation_agent() -> void:
	_nav_agent = NavigationAgent3D.new()
	_nav_agent.name = "NavigationAgent3D"
	_nav_agent.path_desired_distance = 0.65
	_nav_agent.target_desired_distance = 1.45
	_nav_agent.path_max_distance = 2.0
	_nav_agent.avoidance_enabled = true
	_nav_agent.radius = 0.56 if archetype == Archetype.ARMORED_BRUTE else 0.48
	_nav_agent.neighbor_distance = 3.2
	_nav_agent.max_neighbors = 10
	_nav_agent.time_horizon_agents = 0.8
	_nav_agent.max_speed = move_speed
	_nav_agent.velocity_computed.connect(_on_velocity_computed)
	add_child(_nav_agent)


func _get_archetype_base_scale() -> Vector3:
	match archetype:
		Archetype.VOLATILE_RUNNER:
			return Vector3(0.92, 0.94, 0.96)
		Archetype.ARMORED_BRUTE:
			return Vector3(1.28, 1.30, 1.28)
		Archetype.ACID_SPITTER:
			return Vector3(0.96, 1.02, 1.02)
		_:
			return Vector3.ONE


func _apply_archetype_scale() -> void:
	var base: Vector3 = _get_archetype_base_scale()
	if _visual_rig != null:
		_visual_rig.scale = Vector3(
			base.x * _visual_width_scale,
			base.y * _visual_height_scale,
			base.z * _visual_width_scale
		)
	if _body_hitbox != null:
		_body_hitbox.scale = base


func _rebuild_visual_rig_for_archetype() -> void:
	var prev_head_hitbox: ZombieHitbox = _head_hitbox
	if prev_head_hitbox != null and is_instance_valid(prev_head_hitbox) and prev_head_hitbox.get_parent() != null:
		prev_head_hitbox.get_parent().remove_child(prev_head_hitbox)
	if _visual_rig != null and is_instance_valid(_visual_rig):
		_visual_rig.queue_free()
		_visual_rig = null
	_flashable_materials.clear()
	_base_colors.clear()
	_tinted_meshes.clear()
	_base_instance_tints.clear()
	_armor_plate_nodes.clear()
	_accent_light = null
	_build_articulated_rig()
	if prev_head_hitbox != null and is_instance_valid(prev_head_hitbox) and _head_pivot != null:
		_head_pivot.add_child(prev_head_hitbox)


static func _get_cached_mesh(key: String, builder: Callable) -> ArrayMesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var mesh: ArrayMesh = builder.call()
	_mesh_cache[key] = mesh
	return mesh


static func _make_tapered_limb_mesh(
	r_top_x: float,
	r_top_z: float,
	r_mid_x: float,
	r_mid_z: float,
	r_bot_x: float,
	r_bot_z: float,
	height: float,
	y_top: float = 0.0,
	segs: int = 8
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = [
		[y_top, r_top_x, r_top_z],
		[y_top - height * 0.45, r_mid_x, r_mid_z],
		[y_top - height, r_bot_x, r_bot_z],
	]
	for r_idx in range(rings.size() - 1):
		var y0: float = rings[r_idx][0]
		var rx0: float = rings[r_idx][1]
		var rz0: float = rings[r_idx][2]
		var y1: float = rings[r_idx + 1][0]
		var rx1: float = rings[r_idx + 1][1]
		var rz1: float = rings[r_idx + 1][2]
		for s in range(segs):
			var a0: float = float(s) * TAU / float(segs)
			var a1: float = float(s + 1) * TAU / float(segs)
			var v00 := Vector3(cos(a0) * rx0, y0, sin(a0) * rz0)
			var v10 := Vector3(cos(a1) * rx0, y0, sin(a1) * rz0)
			var v01 := Vector3(cos(a0) * rx1, y1, sin(a0) * rz1)
			var v11 := Vector3(cos(a1) * rx1, y1, sin(a1) * rz1)
			st.add_vertex(v00)
			st.add_vertex(v10)
			st.add_vertex(v11)
			st.add_vertex(v00)
			st.add_vertex(v11)
			st.add_vertex(v01)
	# Top cap
	var top_center := Vector3(0.0, y_top, 0.0)
	for s in range(segs):
		var a0: float = float(s) * TAU / float(segs)
		var a1: float = float(s + 1) * TAU / float(segs)
		st.add_vertex(top_center)
		st.add_vertex(Vector3(cos(a1) * r_top_x, y_top, sin(a1) * r_top_z))
		st.add_vertex(Vector3(cos(a0) * r_top_x, y_top, sin(a0) * r_top_z))
	# Bottom cap
	var y_bot: float = y_top - height
	var bot_center := Vector3(0.0, y_bot, 0.0)
	for s in range(segs):
		var a0: float = float(s) * TAU / float(segs)
		var a1: float = float(s + 1) * TAU / float(segs)
		st.add_vertex(bot_center)
		st.add_vertex(Vector3(cos(a0) * r_bot_x, y_bot, sin(a0) * r_bot_z))
		st.add_vertex(Vector3(cos(a1) * r_bot_x, y_bot, sin(a1) * r_bot_z))
	st.generate_normals()
	return st.commit()


static func _make_gaunt_cranium_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 10
	# Rings from lower cheek/palate up to crown: [y, rx, rz, z_offset]
	var rings: Array = [
		[0.085, 0.088, 0.110, 0.015],
		[0.145, 0.132, 0.135, 0.015], # Prominent gaunt cheekbones
		[0.215, 0.126, 0.148, 0.005], # Deep-set eye/brow plane
		[0.295, 0.124, 0.144, -0.005],
		[0.360, 0.078, 0.092, -0.010],
	]
	for r_idx in range(rings.size() - 1):
		var y0: float = rings[r_idx][0]
		var rx0: float = rings[r_idx][1]
		var rz0: float = rings[r_idx][2]
		var zo0: float = rings[r_idx][3]
		var y1: float = rings[r_idx + 1][0]
		var rx1: float = rings[r_idx + 1][1]
		var rz1: float = rings[r_idx + 1][2]
		var zo1: float = rings[r_idx + 1][3]
		for s in range(segs):
			var a0: float = float(s) * TAU / float(segs)
			var a1: float = float(s + 1) * TAU / float(segs)
			var v00 := Vector3(cos(a0) * rx0, y0, sin(a0) * rz0 + zo0)
			var v10 := Vector3(cos(a1) * rx0, y0, sin(a1) * rz0 + zo0)
			var v01 := Vector3(cos(a0) * rx1, y1, sin(a0) * rz1 + zo1)
			var v11 := Vector3(cos(a1) * rx1, y1, sin(a1) * rz1 + zo1)
			st.add_vertex(v00)
			st.add_vertex(v10)
			st.add_vertex(v11)
			st.add_vertex(v00)
			st.add_vertex(v11)
			st.add_vertex(v01)
	# Crown cap & base cap
	var crown := Vector3(0.0, 0.375, -0.012)
	var base := Vector3(0.0, 0.080, 0.012)
	var r_top = rings[rings.size() - 1]
	var r_bot = rings[0]
	for s in range(segs):
		var a0: float = float(s) * TAU / float(segs)
		var a1: float = float(s + 1) * TAU / float(segs)
		st.add_vertex(crown)
		st.add_vertex(Vector3(cos(a0) * r_top[1], r_top[0], sin(a0) * r_top[2] + r_top[3]))
		st.add_vertex(Vector3(cos(a1) * r_top[1], r_top[0], sin(a1) * r_top[2] + r_top[3]))
		st.add_vertex(base)
		st.add_vertex(Vector3(cos(a1) * r_bot[1], r_bot[0], sin(a1) * r_bot[2] + r_bot[3]))
		st.add_vertex(Vector3(cos(a0) * r_bot[1], r_bot[0], sin(a0) * r_bot[2] + r_bot[3]))
	st.generate_normals()
	return st.commit()


func _add_tinted_part(
	parent: Node3D,
	part_name: String,
	mesh: Mesh,
	material: Material,
	tint: Color,
	local_pos: Vector3 = Vector3.ZERO,
	local_rot_deg: Vector3 = Vector3.ZERO,
	cast_shadows: bool = true
) -> MeshInstance3D:
	var mi := MeshBuilder.add_mesh_part(parent, part_name, mesh, material, local_pos, local_rot_deg, cast_shadows)
	mi.set_instance_shader_parameter("instance_tint", tint)
	_tinted_meshes.append(mi)
	_base_instance_tints.append(tint)
	return mi


func _build_articulated_rig() -> void:
	_applied_archetype = int(archetype)
	_visual_rig = Node3D.new()
	_visual_rig.name = "VisualRig"
	add_child(_visual_rig)

	var arch_key: String = str(int(archetype))
	var base_skin_col: Color = GrimeMaterials.CORPSE_SKIN
	var blood_amt: float = 0.28
	var base_shirt_col := Color(0.32, 0.31, 0.26)
	var base_pants_col := Color(0.16, 0.17, 0.19)
	var eye_col := Color(1.0, 0.56, 0.18)

	match archetype:
		Archetype.VOLATILE_RUNNER:
			base_skin_col = Color(0.24, 0.17, 0.15)
			blood_amt = 0.40
			base_shirt_col = Color(0.18, 0.13, 0.12)
			base_pants_col = Color(0.12, 0.10, 0.11)
			eye_col = Color(1.0, 0.78, 0.18)
		Archetype.ARMORED_BRUTE:
			base_skin_col = Color(0.42, 0.46, 0.42)
			blood_amt = 0.22
			base_shirt_col = Color(0.20, 0.22, 0.24)
			base_pants_col = Color(0.15, 0.16, 0.18)
			eye_col = Color(1.0, 0.26, 0.18)
		Archetype.ACID_SPITTER:
			base_skin_col = Color(0.42, 0.58, 0.30)
			blood_amt = 0.18
			base_shirt_col = Color(0.20, 0.27, 0.18)
			base_pants_col = Color(0.14, 0.18, 0.14)
			eye_col = Color(0.58, 1.0, 0.20)

	# Shared ShaderMaterials (instanced per-zombie via instance_tint)
	var mat_skin: Material = GrimeMaterials.shared("zombie_skin_" + arch_key, func():
		return GrimeMaterials.corpse_skin(base_skin_col, blood_amt, float(int(archetype)) * 3.1 + 1.0))
	var mat_shirt: Material = GrimeMaterials.shared("zombie_shirt_" + arch_key, func():
		return GrimeMaterials.ragged_cloth(base_shirt_col, 0.62, 0.24, 0.07, 0.56, 1.7 + float(int(archetype)), 0.28))
	var mat_sleeve: Material = GrimeMaterials.shared("zombie_sleeve_" + arch_key, func():
		return GrimeMaterials.ragged_cloth(base_shirt_col, 0.60, 0.20, -0.21, 0.02, 4.3 + float(int(archetype)), 0.22))
	var mat_pants: Material = GrimeMaterials.shared("zombie_pants_" + arch_key, func():
		return GrimeMaterials.ragged_cloth(base_pants_col, 0.68, 0.20, -0.52, 0.04, 7.1 + float(int(archetype)), 0.16))
	var mat_boots: Material = GrimeMaterials.shared("zombie_boots", func():
		return GrimeMaterials.leather(Color(0.10, 0.085, 0.07), 0.58))
	var mat_socket: Material = GrimeMaterials.shared("zombie_socket", func():
		return MeshBuilder.create_unshaded_material(Color(0.02, 0.02, 0.025)))
	var mat_teeth: Material = GrimeMaterials.shared("zombie_teeth", func():
		return MeshBuilder.create_flat_material(Color(0.68, 0.64, 0.52), 0.85, 0.0))
	var mat_eyes: Material = GrimeMaterials.shared("zombie_eye_" + arch_key, func():
		return GrimeMaterials.glow(eye_col, 3.2, true))

	# Per-zombie visual tints
	var skin_var: float = _rng.randf_range(0.88, 1.08)
	var skin_tint := Color(
		skin_var * _rng.randf_range(0.95, 1.05),
		skin_var * _rng.randf_range(0.94, 1.04),
		skin_var * _rng.randf_range(0.90, 1.02)
	)
	var shirt_tints: Array[Color] = [
		Color(0.92, 0.95, 0.82), # stained olive-grey
		Color(1.02, 0.86, 0.78), # faded rust-brown
		Color(0.78, 0.86, 0.98), # washed-out slate blue
		Color(0.85, 0.82, 0.76), # ash grime
		Color(0.96, 0.76, 0.72), # dried blood stain
	]
	var shirt_tint: Color = shirt_tints[_rng.randi() % shirt_tints.size()]
	var pants_tint := Color(_rng.randf_range(0.80, 1.05), _rng.randf_range(0.80, 1.05), _rng.randf_range(0.82, 1.08))

	# Cached procedural gaunt meshes
	var mesh_pelvis: ArrayMesh = _get_cached_mesh("pelvis", func():
		return _make_tapered_limb_mesh(0.155, 0.105, 0.175, 0.115, 0.150, 0.100, 0.20, 0.10, 8))
	var mesh_trouser_leg: ArrayMesh = _get_cached_mesh("trouser_leg", func():
		return _make_tapered_limb_mesh(0.095, 0.095, 0.078, 0.080, 0.068, 0.070, 0.56, 0.02, 8))
	var mesh_calf_skin: ArrayMesh = _get_cached_mesh("calf_skin", func():
		return _make_tapered_limb_mesh(0.060, 0.062, 0.052, 0.056, 0.036, 0.038, 0.36, -0.38, 8))
	var mesh_boot: ArrayMesh = _get_cached_mesh("boot", func():
		return MeshBuilder.create_faceted_box(Vector3(0.092, 0.095, 0.195)))
	var mesh_torso_skin: ArrayMesh = _get_cached_mesh("torso_skin", func():
		return _make_tapered_limb_mesh(0.225, 0.105, 0.190, 0.120, 0.138, 0.095, 0.54, 0.54, 10))
	var mesh_torso_shirt: ArrayMesh = _get_cached_mesh("torso_shirt", func():
		return _make_tapered_limb_mesh(0.242, 0.120, 0.205, 0.135, 0.156, 0.112, 0.52, 0.54, 10))
	var mesh_neck: ArrayMesh = _get_cached_mesh("neck", func():
		return _make_tapered_limb_mesh(0.056, 0.058, 0.054, 0.056, 0.064, 0.064, 0.14, 0.10, 7))
	var mesh_collar: ArrayMesh = _get_cached_mesh("collar", func():
		return _make_tapered_limb_mesh(0.115, 0.095, 0.145, 0.110, 0.165, 0.120, 0.08, 0.58, 8))
	var mesh_cranium: ArrayMesh = _get_cached_mesh("cranium", func():
		return _make_gaunt_cranium_mesh())
	var mesh_jaw: ArrayMesh = _get_cached_mesh("jaw", func():
		return _make_tapered_limb_mesh(0.085, 0.095, 0.078, 0.090, 0.062, 0.075, 0.085, 0.04, 7))
	var mesh_upper_arm: ArrayMesh = _get_cached_mesh("upper_arm", func():
		return _make_tapered_limb_mesh(0.058, 0.058, 0.048, 0.048, 0.042, 0.042, 0.30, 0.0, 7))
	var mesh_sleeve: ArrayMesh = _get_cached_mesh("sleeve", func():
		return _make_tapered_limb_mesh(0.074, 0.074, 0.066, 0.066, 0.062, 0.062, 0.23, 0.01, 7))
	var mesh_forearm: ArrayMesh = _get_cached_mesh("forearm", func():
		return _make_tapered_limb_mesh(0.045, 0.045, 0.038, 0.038, 0.029, 0.031, 0.30, 0.0, 7))
	var mesh_hand: ArrayMesh = _get_cached_mesh("hand", func():
		return MeshBuilder.create_faceted_box(Vector3(0.042, 0.082, 0.058)))
	var mesh_finger: ArrayMesh = _get_cached_mesh("finger", func():
		return _make_tapered_limb_mesh(0.011, 0.011, 0.009, 0.009, 0.006, 0.006, 0.068, 0.0, 5))

	# Pelvis (narrow gaunt hips)
	_add_tinted_part(_visual_rig, "Pelvis", mesh_pelvis, mat_pants, pants_tint, Vector3(0.0, 0.84, 0.0))

	# Legs (tattered trousers + bare mottled corpse ankles + dark leather boots)
	_left_leg_pivot = Node3D.new()
	_left_leg_pivot.name = "LeftLegPivot"
	_left_leg_pivot.position = Vector3(-0.13, 0.78, 0.0)
	_visual_rig.add_child(_left_leg_pivot)
	_add_tinted_part(_left_leg_pivot, "TrouserL", mesh_trouser_leg, mat_pants, pants_tint, Vector3.ZERO)
	_add_tinted_part(_left_leg_pivot, "CalfL", mesh_calf_skin, mat_skin, skin_tint, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_left_leg_pivot, "BootL", mesh_boot, mat_boots, Vector3(0.0, -0.73, 0.035))

	_right_leg_pivot = Node3D.new()
	_right_leg_pivot.name = "RightLegPivot"
	_right_leg_pivot.position = Vector3(0.13, 0.78, 0.0)
	_visual_rig.add_child(_right_leg_pivot)
	_add_tinted_part(_right_leg_pivot, "TrouserR", mesh_trouser_leg, mat_pants, pants_tint, Vector3.ZERO)
	_add_tinted_part(_right_leg_pivot, "CalfR", mesh_calf_skin, mat_skin, skin_tint, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_right_leg_pivot, "BootR", mesh_boot, mat_boots, Vector3(0.0, -0.73, 0.035))

	# Torso (narrow waist, gaunt ribcage, layered ragged shirt + torn collar)
	_torso_pivot = Node3D.new()
	_torso_pivot.name = "TorsoPivot"
	_torso_pivot.position = Vector3(0.0, 0.90, 0.0)
	_torso_pivot.rotation.x = 0.20
	_visual_rig.add_child(_torso_pivot)

	_add_tinted_part(_torso_pivot, "Ribcage", mesh_torso_skin, mat_skin, skin_tint, Vector3.ZERO)
	_add_tinted_part(_torso_pivot, "TornShirt", mesh_torso_shirt, mat_shirt, shirt_tint, Vector3.ZERO)
	_add_tinted_part(_torso_pivot, "TornCollar", mesh_collar, mat_shirt, shirt_tint, Vector3.ZERO)
	_add_tinted_part(_torso_pivot, "Neck", mesh_neck, mat_skin, skin_tint, Vector3(0.0, 0.54, 0.02), Vector3(12.0, 0.0, 0.0))

	# Head (gaunt cheekbones, hollowed dark eye sockets, faint glowing pinpricks, sunken mouth/teeth, slack jaw)
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 0.60, 0.04)
	_head_pivot.rotation.z = _head_tilt_offset
	_head_pivot.rotation.y = _head_yaw_offset
	_torso_pivot.add_child(_head_pivot)

	_add_tinted_part(_head_pivot, "Cranium", mesh_cranium, mat_skin, skin_tint, Vector3.ZERO)
	_add_tinted_part(_head_pivot, "Jaw", mesh_jaw, mat_skin, skin_tint, Vector3(0.0, 0.048, 0.030), Vector3(16.0, 0.0, 0.0))
	MeshBuilder.add_mesh_part(_head_pivot, "MouthCavity", MeshBuilder.create_faceted_box(Vector3(0.095, 0.042, 0.05)), mat_socket, Vector3(0.0, 0.095, 0.112), Vector3.ZERO, false)
	for t_i in range(-1, 2):
		MeshBuilder.add_mesh_part(_head_pivot, "Tooth_%d" % t_i, MeshBuilder.create_faceted_box(Vector3(0.016, 0.022, 0.018)), mat_teeth, Vector3(float(t_i) * 0.028, 0.106, 0.132), Vector3.ZERO, false)

	var socket_mesh := MeshBuilder.create_faceted_sphere(0.036, 6, 4)
	MeshBuilder.add_mesh_part(_head_pivot, "SocketL", socket_mesh, mat_socket, Vector3(-0.056, 0.212, 0.122), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_head_pivot, "SocketR", socket_mesh, mat_socket, Vector3(0.056, 0.212, 0.122), Vector3.ZERO, false)

	var eye_pinprick := SphereMesh.new()
	eye_pinprick.radius = 0.017
	eye_pinprick.height = 0.034
	eye_pinprick.radial_segments = 6
	eye_pinprick.rings = 4
	MeshBuilder.add_mesh_part(_head_pivot, "EyeL", eye_pinprick, mat_eyes, Vector3(-0.056, 0.212, 0.155), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_head_pivot, "EyeR", eye_pinprick, mat_eyes, Vector3(0.056, 0.212, 0.155), Vector3.ZERO, false)

	# Arms with bent elbows & splayed claw-like fingers
	_left_arm_pivot = Node3D.new()
	_left_arm_pivot.name = "LeftArmPivot"
	_left_arm_pivot.position = Vector3(-0.27, 0.50, 0.01)
	_left_arm_pivot.rotation.x = -0.68 + _arm_asym
	_torso_pivot.add_child(_left_arm_pivot)
	_build_arm_limb(_left_arm_pivot, "L", mesh_upper_arm, mesh_sleeve, mesh_forearm, mesh_hand, mesh_finger, mat_skin, mat_sleeve, skin_tint, shirt_tint)

	_right_arm_pivot = Node3D.new()
	_right_arm_pivot.name = "RightArmPivot"
	_right_arm_pivot.position = Vector3(0.27, 0.50, 0.01)
	_right_arm_pivot.rotation.x = -0.54 - _arm_asym
	_torso_pivot.add_child(_right_arm_pivot)
	_build_arm_limb(_right_arm_pivot, "R", mesh_upper_arm, mesh_sleeve, mesh_forearm, mesh_hand, mesh_finger, mat_skin, mat_sleeve, skin_tint, shirt_tint)

	# Archetype-specific visual accessories & telegraphs
	match archetype:
		Archetype.VOLATILE_RUNNER:
			var mat_ember := MeshBuilder.create_flat_material(
				Color(1.0, 0.46, 0.10), 0.20, 0.0, Color(1.0, 0.36, 0.06), 3.4
			)
			var mat_core := MeshBuilder.create_flat_material(
				Color(1.0, 0.84, 0.28), 0.15, 0.0, Color(1.0, 0.72, 0.18), 4.2
			)
			MeshBuilder.add_mesh_part(_torso_pivot, "EmberChestCore", MeshBuilder.create_faceted_sphere(0.19, 7, 5), mat_ember, Vector3(0.0, 0.30, 0.11), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_torso_pivot, "EmberInnerCore", MeshBuilder.create_faceted_sphere(0.10, 6, 4), mat_core, Vector3(0.0, 0.30, 0.20), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_torso_pivot, "EmberBackNode", MeshBuilder.create_faceted_sphere(0.16, 6, 4), mat_ember, Vector3(0.0, 0.34, -0.15), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_torso_pivot, "EmberShoulderL", MeshBuilder.create_faceted_sphere(0.095, 6, 4), mat_ember, Vector3(-0.23, 0.52, 0.03), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_torso_pivot, "EmberShoulderR", MeshBuilder.create_faceted_sphere(0.095, 6, 4), mat_ember, Vector3(0.23, 0.52, 0.03), Vector3.ZERO, false)
			if not _is_headless():
				_accent_light = OmniLight3D.new()
				_accent_light.position = Vector3(0.0, 0.32, 0.24)
				_accent_light.light_color = Color(1.0, 0.46, 0.12)
				_accent_light.light_energy = 1.85
				_accent_light.omni_range = 5.2
				_accent_light.shadow_enabled = false
				_torso_pivot.add_child(_accent_light)

		Archetype.ARMORED_BRUTE:
			var mat_armor: Material = GrimeMaterials.shared("brute_armor_metal", func():
				return GrimeMaterials.rusted_metal(Color(0.24, 0.27, 0.30), 0.52, 0.82, GrimeMaterials.Space.OBJECT, 1.8))
			var mat_trim: Material = GrimeMaterials.shared("brute_armor_trim", func():
				return GrimeMaterials.painted_metal(Color(0.72, 0.48, 0.10), 0.42, 0.65, GrimeMaterials.Space.OBJECT, 2.4))

			# Heavy bolted chestplate, backplate, shoulder pauldrons, arm bracers, and welded helm
			var p_chest := MeshBuilder.add_mesh_part(_torso_pivot, "ArmorChestPlate", MeshBuilder.create_faceted_box(Vector3(0.56, 0.48, 0.14)), mat_armor, Vector3(0.0, 0.31, 0.15))
			var p_stripe := MeshBuilder.add_mesh_part(_torso_pivot, "ArmorChestStripe", MeshBuilder.create_faceted_box(Vector3(0.48, 0.08, 0.16)), mat_trim, Vector3(0.0, 0.38, 0.16), Vector3.ZERO, false)
			var p_back := MeshBuilder.add_mesh_part(_torso_pivot, "ArmorBackPlate", MeshBuilder.create_faceted_box(Vector3(0.52, 0.44, 0.12)), mat_armor, Vector3(0.0, 0.32, -0.15))
			var p_sh_l := MeshBuilder.add_mesh_part(_torso_pivot, "ArmorPauldronL", MeshBuilder.create_faceted_box(Vector3(0.24, 0.22, 0.30)), mat_armor, Vector3(-0.34, 0.52, 0.0), Vector3(0.0, 0.0, 14.0))
			var p_sh_r := MeshBuilder.add_mesh_part(_torso_pivot, "ArmorPauldronR", MeshBuilder.create_faceted_box(Vector3(0.24, 0.22, 0.30)), mat_armor, Vector3(0.34, 0.52, 0.0), Vector3(0.0, 0.0, -14.0))
			var p_arm_l := MeshBuilder.add_mesh_part(_left_arm_pivot, "ArmorBracerL", MeshBuilder.create_faceted_box(Vector3(0.14, 0.28, 0.14)), mat_armor, Vector3(0.0, -0.42, 0.08), Vector3(-28.0, 0.0, 0.0))
			var p_arm_r := MeshBuilder.add_mesh_part(_right_arm_pivot, "ArmorBracerR", MeshBuilder.create_faceted_box(Vector3(0.14, 0.28, 0.14)), mat_armor, Vector3(0.0, -0.42, 0.08), Vector3(-28.0, 0.0, 0.0))
			var p_helm := MeshBuilder.add_mesh_part(_head_pivot, "ArmorHelmet", MeshBuilder.create_faceted_box(Vector3(0.34, 0.22, 0.36)), mat_armor, Vector3(0.0, 0.29, 0.0))
			var p_visor := MeshBuilder.add_mesh_part(_head_pivot, "ArmorBrowGuard", MeshBuilder.create_faceted_box(Vector3(0.36, 0.06, 0.10)), mat_trim, Vector3(0.0, 0.28, 0.16), Vector3.ZERO, false)
			_armor_plate_nodes = [p_chest, p_stripe, p_back, p_sh_l, p_sh_r, p_arm_l, p_arm_r, p_helm, p_visor]

		Archetype.ACID_SPITTER:
			var mat_sac := MeshBuilder.create_flat_material(
				Color(0.46, 0.96, 0.18), 0.22, 0.0, Color(0.38, 0.94, 0.12), 2.8
			)
			MeshBuilder.add_mesh_part(_torso_pivot, "AcidSacMain", MeshBuilder.create_faceted_sphere(0.23, 7, 5), mat_sac, Vector3(0.0, 0.40, -0.20), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_torso_pivot, "AcidSacL", MeshBuilder.create_faceted_sphere(0.14, 6, 4), mat_sac, Vector3(-0.20, 0.48, -0.12), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_torso_pivot, "AcidSacR", MeshBuilder.create_faceted_sphere(0.13, 6, 4), mat_sac, Vector3(0.20, 0.45, -0.14), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_head_pivot, "AcidJawGlow", MeshBuilder.create_faceted_box(Vector3(0.14, 0.06, 0.12)), mat_sac, Vector3(0.0, 0.06, 0.10), Vector3.ZERO, false)
			if not _is_headless():
				_accent_light = OmniLight3D.new()
				_accent_light.position = Vector3(0.0, 0.42, -0.28)
				_accent_light.light_color = Color(0.44, 1.0, 0.18)
				_accent_light.light_energy = 1.45
				_accent_light.omni_range = 4.8
				_accent_light.shadow_enabled = false
				_torso_pivot.add_child(_accent_light)


func _build_arm_limb(
	arm_pivot: Node3D,
	side: String,
	mesh_upper_arm: ArrayMesh,
	mesh_sleeve: ArrayMesh,
	mesh_forearm: ArrayMesh,
	mesh_hand: ArrayMesh,
	mesh_finger: ArrayMesh,
	mat_skin: Material,
	mat_sleeve: Material,
	skin_tint: Color,
	shirt_tint: Color
) -> void:
	_add_tinted_part(arm_pivot, "UpperArm" + side, mesh_upper_arm, mat_skin, skin_tint, Vector3.ZERO)
	_add_tinted_part(arm_pivot, "Sleeve" + side, mesh_sleeve, mat_sleeve, shirt_tint, Vector3.ZERO)

	var elbow := Node3D.new()
	elbow.name = "Elbow" + side
	elbow.position = Vector3(0.0, -0.28, 0.0)
	elbow.rotation_degrees = Vector3(-28.0, 0.0, 0.0)
	arm_pivot.add_child(elbow)

	_add_tinted_part(elbow, "ForeArm" + side, mesh_forearm, mat_skin, skin_tint, Vector3.ZERO)
	_add_tinted_part(elbow, "Hand" + side, mesh_hand, mat_skin, skin_tint, Vector3(0.0, -0.32, 0.01))
	for f_idx in range(-1, 2):
		var spread: float = float(f_idx) * 14.0
		_add_tinted_part(
			elbow,
			"Finger%s_%d" % [side, f_idx + 1],
			mesh_finger,
			mat_skin,
			skin_tint,
			Vector3(float(f_idx) * 0.015, -0.355, 0.022),
			Vector3(-18.0, 0.0, spread)
		)


func _build_hitboxes() -> void:
	_head_hitbox = ZombieHitbox.new()
	_head_hitbox.name = "HeadHitbox"
	_head_hitbox.configure(self, ZombieHitbox.HitZone.HEAD, HEADSHOT_MULTIPLIER)
	var head_col := CollisionShape3D.new()
	var head_shape := SphereShape3D.new()
	head_shape.radius = 0.29 if archetype == Archetype.ARMORED_BRUTE else 0.27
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
