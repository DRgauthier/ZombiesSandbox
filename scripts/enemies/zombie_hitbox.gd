class_name ZombieHitbox
extends Area3D

## Anatomical hitbox Area3D attached to a ZombieEnemy (Layer 4: EnemyHitbox).
## Distinguishes Head vs Body hits cleanly so weapons apply headshot multipliers and feedback.

enum HitZone {
	BODY,
	HEAD,
}

var zone: HitZone = HitZone.BODY
var damage_multiplier: float = 1.0
var owner_zombie: Node3D


func configure(zombie_ref: Node3D, hit_zone: HitZone, multiplier: float) -> void:
	owner_zombie = zombie_ref
	zone = hit_zone
	damage_multiplier = multiplier
	collision_layer = 8 # Layer 4: EnemyHitbox
	collision_mask = 0
	monitoring = false
	monitorable = true


func is_headshot() -> bool:
	return zone == HitZone.HEAD


func apply_hit(base_damage: float, hit_point: Vector3, hit_normal: Vector3, pap_tier: int = 0) -> Dictionary:
	if owner_zombie == null or not is_instance_valid(owner_zombie):
		return {"hit": false, "is_headshot": false, "is_kill": false, "damage": 0.0, "armor_hit": false, "armor_broken": false}
	if owner_zombie.has_method("receive_damage"):
		return owner_zombie.call("receive_damage", base_damage, damage_multiplier, is_headshot(), hit_point, hit_normal, 1, pap_tier)
	return {"hit": false, "is_headshot": false, "is_kill": false, "damage": 0.0, "armor_hit": false, "armor_broken": false}
