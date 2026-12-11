class_name WeaponCatalog
extends RefCounted

## Central Milestone 4 weapon catalog, Mystery Box weighted loot table,
## weapon factory, 3D display prop builder, and Wall Buy chalk silhouette builder.

const WALL_BUY_ORDER: Array[StringName] = [
	&"m1_garand",
	&"mp40_smg",
	&"trench_shotgun",
	&"stg44_rifle",
]

const WEAPON_DEFS: Dictionary = {
	&"starter_pistol": {
		"id": "starter_pistol",
		"name": "Kestrel 9mm",
		"pap_name": "MUSTANG & SALLY",
		"wall_cost": 0,
		"box_weight": 0,
		"style": "pistol",
		"primary_color": Color(0.27, 0.29, 0.33),
		"accent_color": Color(0.14, 0.15, 0.17),
		"glow_color": Color(0.30, 1.0, 0.45),
		"wonder": false,
	},
	&"heavy_revolver": {
		"id": "heavy_revolver",
		"name": "Vulture .44",
		"pap_name": "OLD FAITHFUL",
		"wall_cost": 0,
		"box_weight": 0,
		"style": "revolver",
		"primary_color": Color(0.36, 0.39, 0.44),
		"accent_color": Color(0.38, 0.21, 0.11),
		"glow_color": Color(1.0, 0.42, 0.16),
		"wonder": false,
	},
	# --- Wall Buy Arsenal ---
	&"m1_garand": {
		"id": "m1_garand",
		"name": "M1 Garand",
		"pap_name": "M1000 GARAND",
		"wall_cost": 500,
		"ammo_cost": 250,
		"box_weight": 0,
		"damage": 72.0,
		"fire_rate": 4.2,
		"automatic": false,
		"mag_size": 8,
		"reserve_ammo": 80,
		"reload_time": 1.65,
		"range": 120.0,
		"recoil_z": 0.085,
		"recoil_pitch": 10.5,
		"cam_pitch": 2.2,
		"cam_yaw": 0.48,
		"hip_spread": 0.004,
		"move_spread": 0.014,
		"tracer_color": Color(1.0, 0.86, 0.44),
		"style": "garand",
		"sfx": "rifle",
		"primary_color": Color(0.24, 0.26, 0.29),
		"accent_color": Color(0.45, 0.27, 0.14),
		"glow_color": Color(0.96, 0.80, 0.26),
		"wonder": false,
	},
	&"mp40_smg": {
		"id": "mp40_smg",
		"name": "MP-40",
		"pap_name": "THE AFTERBURNER",
		"wall_cost": 1000,
		"ammo_cost": 500,
		"box_weight": 12,
		"damage": 38.0,
		"fire_rate": 9.8,
		"automatic": true,
		"mag_size": 32,
		"reserve_ammo": 192,
		"reload_time": 1.75,
		"range": 82.0,
		"recoil_z": 0.048,
		"recoil_pitch": 5.5,
		"cam_pitch": 0.95,
		"cam_yaw": 0.52,
		"hip_spread": 0.011,
		"move_spread": 0.022,
		"tracer_color": Color(1.0, 0.90, 0.56),
		"style": "smg",
		"sfx": "smg",
		"primary_color": Color(0.20, 0.22, 0.26),
		"accent_color": Color(0.32, 0.22, 0.16),
		"glow_color": Color(0.36, 0.94, 0.62),
		"wonder": false,
	},
	&"trench_shotgun": {
		"id": "trench_shotgun",
		"name": "M1897 Trench Gun",
		"pap_name": "GUT SHOT",
		"wall_cost": 1200,
		"ammo_cost": 600,
		"box_weight": 10,
		"damage": 168.0,
		"fire_rate": 1.35,
		"automatic": false,
		"mag_size": 6,
		"reserve_ammo": 48,
		"reload_time": 2.05,
		"range": 42.0,
		"recoil_z": 0.115,
		"recoil_pitch": 16.0,
		"cam_pitch": 3.4,
		"cam_yaw": 0.72,
		"hip_spread": 0.010,
		"move_spread": 0.018,
		"pellets": 6,
		"pellet_spread": 0.046,
		"tracer_color": Color(1.0, 0.72, 0.28),
		"style": "shotgun",
		"sfx": "shotgun",
		"primary_color": Color(0.24, 0.25, 0.28),
		"accent_color": Color(0.46, 0.26, 0.14),
		"glow_color": Color(1.0, 0.52, 0.18),
		"wonder": false,
	},
	&"stg44_rifle": {
		"id": "stg44_rifle",
		"name": "STG-44",
		"pap_name": "SPATZ-447+",
		"wall_cost": 1500,
		"ammo_cost": 750,
		"box_weight": 12,
		"damage": 52.0,
		"fire_rate": 8.0,
		"automatic": true,
		"mag_size": 30,
		"reserve_ammo": 180,
		"reload_time": 1.85,
		"range": 110.0,
		"recoil_z": 0.058,
		"recoil_pitch": 6.8,
		"cam_pitch": 1.25,
		"cam_yaw": 0.48,
		"hip_spread": 0.008,
		"move_spread": 0.018,
		"tracer_color": Color(1.0, 0.84, 0.44),
		"style": "assault_rifle",
		"sfx": "rifle",
		"primary_color": Color(0.22, 0.24, 0.27),
		"accent_color": Color(0.42, 0.25, 0.14),
		"glow_color": Color(0.95, 0.78, 0.28),
		"wonder": false,
	},
	# --- High-Tier Mystery Box Arsenal ---
	&"galil_rifle": {
		"id": "galil_rifle",
		"name": "Galil AR",
		"pap_name": "LAMENTATION",
		"wall_cost": 0,
		"box_weight": 18,
		"damage": 62.0,
		"fire_rate": 9.2,
		"automatic": true,
		"mag_size": 35,
		"reserve_ammo": 245,
		"reload_time": 1.80,
		"range": 120.0,
		"recoil_z": 0.054,
		"recoil_pitch": 6.2,
		"cam_pitch": 1.15,
		"cam_yaw": 0.40,
		"hip_spread": 0.006,
		"move_spread": 0.015,
		"tracer_color": Color(1.0, 0.88, 0.48),
		"style": "assault_rifle",
		"sfx": "rifle",
		"primary_color": Color(0.18, 0.22, 0.24),
		"accent_color": Color(0.24, 0.30, 0.22),
		"glow_color": Color(0.28, 0.96, 0.62),
		"wonder": false,
	},
	&"commando_carbine": {
		"id": "commando_carbine",
		"name": "Commando",
		"pap_name": "PREDATOR",
		"wall_cost": 0,
		"box_weight": 16,
		"damage": 60.0,
		"fire_rate": 9.6,
		"automatic": true,
		"mag_size": 30,
		"reserve_ammo": 240,
		"reload_time": 1.45,
		"range": 115.0,
		"recoil_z": 0.052,
		"recoil_pitch": 6.0,
		"cam_pitch": 1.05,
		"cam_yaw": 0.38,
		"hip_spread": 0.006,
		"move_spread": 0.014,
		"tracer_color": Color(1.0, 0.86, 0.46),
		"style": "assault_rifle",
		"sfx": "rifle",
		"primary_color": Color(0.16, 0.18, 0.22),
		"accent_color": Color(0.22, 0.24, 0.28),
		"glow_color": Color(0.42, 0.84, 1.0),
		"wonder": false,
	},
	&"spas12_shotgun": {
		"id": "spas12_shotgun",
		"name": "SPAS-12",
		"pap_name": "SPAZ-24",
		"wall_cost": 0,
		"box_weight": 15,
		"damage": 216.0,
		"fire_rate": 2.4,
		"automatic": false,
		"mag_size": 8,
		"reserve_ammo": 64,
		"reload_time": 1.95,
		"range": 46.0,
		"recoil_z": 0.105,
		"recoil_pitch": 14.5,
		"cam_pitch": 2.8,
		"cam_yaw": 0.65,
		"hip_spread": 0.010,
		"move_spread": 0.018,
		"pellets": 8,
		"pellet_spread": 0.044,
		"tracer_color": Color(1.0, 0.68, 0.24),
		"style": "shotgun",
		"sfx": "shotgun",
		"primary_color": Color(0.15, 0.16, 0.19),
		"accent_color": Color(0.28, 0.30, 0.34),
		"glow_color": Color(1.0, 0.38, 0.16),
		"wonder": false,
	},
	&"hk21_lmg": {
		"id": "hk21_lmg",
		"name": "HK-21 LMG",
		"pap_name": "H115 OSCILLATOR",
		"wall_cost": 0,
		"box_weight": 14,
		"damage": 68.0,
		"fire_rate": 8.8,
		"automatic": true,
		"mag_size": 80,
		"reserve_ammo": 400,
		"reload_time": 2.65,
		"range": 120.0,
		"recoil_z": 0.064,
		"recoil_pitch": 7.2,
		"cam_pitch": 1.35,
		"cam_yaw": 0.56,
		"hip_spread": 0.011,
		"move_spread": 0.024,
		"tracer_color": Color(1.0, 0.80, 0.34),
		"style": "lmg",
		"sfx": "rifle",
		"primary_color": Color(0.20, 0.22, 0.24),
		"accent_color": Color(0.28, 0.32, 0.24),
		"glow_color": Color(1.0, 0.72, 0.22),
		"wonder": false,
	},
	&"ptrs41_sniper": {
		"id": "ptrs41_sniper",
		"name": "PTRS-41",
		"pap_name": "THE PENETRATOR",
		"wall_cost": 0,
		"box_weight": 10,
		"damage": 210.0,
		"fire_rate": 1.6,
		"automatic": false,
		"mag_size": 5,
		"reserve_ammo": 55,
		"reload_time": 2.35,
		"range": 160.0,
		"recoil_z": 0.125,
		"recoil_pitch": 16.5,
		"cam_pitch": 3.8,
		"cam_yaw": 0.52,
		"hip_spread": 0.003,
		"move_spread": 0.018,
		"tracer_color": Color(1.0, 0.92, 0.65),
		"style": "sniper",
		"sfx": "revolver",
		"primary_color": Color(0.22, 0.24, 0.26),
		"accent_color": Color(0.40, 0.24, 0.14),
		"glow_color": Color(1.0, 0.26, 0.22),
		"wonder": false,
	},
	# --- Rare Wonder Weapons (Experimental Tier) ---
	&"ray_gun": {
		"id": "ray_gun",
		"name": "Ray Gun Mk.I",
		"pap_name": "PORTER'S X2 RAY GUN",
		"wall_cost": 0,
		"box_weight": 6,
		"damage": 185.0,
		"fire_rate": 3.4,
		"automatic": true,
		"mag_size": 20,
		"reserve_ammo": 140,
		"reload_time": 1.85,
		"range": 95.0,
		"recoil_z": 0.055,
		"recoil_pitch": 6.5,
		"cam_pitch": 1.20,
		"cam_yaw": 0.30,
		"hip_spread": 0.004,
		"move_spread": 0.010,
		"splash_radius": 3.4,
		"tracer_color": Color(0.24, 1.0, 0.44),
		"style": "ray_gun",
		"sfx": "wonder_ray",
		"primary_color": Color(0.76, 0.14, 0.14),
		"accent_color": Color(0.20, 0.22, 0.26),
		"glow_color": Color(0.24, 1.0, 0.46),
		"wonder": true,
	},
	&"wunderwaffe": {
		"id": "wunderwaffe",
		"name": "Wunderwaffe DG-2",
		"pap_name": "WUNDERWAFFE DG-3 JZ",
		"wall_cost": 0,
		"box_weight": 4,
		"damage": 240.0,
		"fire_rate": 1.25,
		"automatic": false,
		"mag_size": 3,
		"reserve_ammo": 18,
		"reload_time": 2.45,
		"range": 78.0,
		"recoil_z": 0.095,
		"recoil_pitch": 11.0,
		"cam_pitch": 2.4,
		"cam_yaw": 0.45,
		"hip_spread": 0.005,
		"move_spread": 0.012,
		"chain_targets": 4,
		"tracer_color": Color(0.26, 0.94, 1.0),
		"style": "wunderwaffe",
		"sfx": "wonder_tesla",
		"primary_color": Color(0.32, 0.36, 0.40),
		"accent_color": Color(0.46, 0.28, 0.14),
		"glow_color": Color(0.26, 0.94, 1.0),
		"wonder": true,
	},
}


static func get_weapon_def(weapon_id: StringName) -> Dictionary:
	if WEAPON_DEFS.has(weapon_id):
		return WEAPON_DEFS[weapon_id]
	return WEAPON_DEFS[&"m1_garand"]


static func get_weapon_name(weapon_id: StringName) -> String:
	return String(get_weapon_def(weapon_id).get("name", "WEAPON"))


static func get_wall_cost(weapon_id: StringName) -> int:
	return int(get_weapon_def(weapon_id).get("wall_cost", 500))


static func get_ammo_cost(weapon_id: StringName) -> int:
	var def: Dictionary = get_weapon_def(weapon_id)
	if def.has("ammo_cost"):
		return int(def["ammo_cost"])
	return maxi(100, int(round(float(get_wall_cost(weapon_id)) * 0.5)))


static func is_wonder_weapon_id(weapon_id: StringName) -> bool:
	return bool(get_weapon_def(weapon_id).get("wonder", false))


static func get_mystery_box_pool() -> Array[StringName]:
	var pool: Array[StringName] = []
	for key in WEAPON_DEFS.keys():
		var def: Dictionary = WEAPON_DEFS[key]
		if int(def.get("box_weight", 0)) > 0:
			pool.append(key)
	return pool


static func roll_mystery_box_weapon(rng: RandomNumberGenerator, excluded_ids: Array[StringName] = []) -> StringName:
	var candidates: Array[StringName] = []
	var total_weight: int = 0
	for key in WEAPON_DEFS.keys():
		var w: int = int(WEAPON_DEFS[key].get("box_weight", 0))
		if w <= 0:
			continue
		if excluded_ids.has(key):
			continue
		candidates.append(key)
		total_weight += w

	# Fallback if player somehow excluded everything
	if candidates.is_empty():
		for key in WEAPON_DEFS.keys():
			var w: int = int(WEAPON_DEFS[key].get("box_weight", 0))
			if w > 0:
				candidates.append(key)
				total_weight += w

	if candidates.is_empty() or total_weight <= 0:
		return &"galil_rifle"

	var roll: int = rng.randi_range(1, total_weight)
	var accum: int = 0
	for key in candidates:
		accum += int(WEAPON_DEFS[key].get("box_weight", 0))
		if roll <= accum:
			return key
	return candidates[candidates.size() - 1]


static func create_weapon(weapon_id: StringName) -> WeaponBase:
	if weapon_id == &"starter_pistol":
		return StarterPistol.new()
	if weapon_id == &"heavy_revolver":
		return HeavyRevolver.new()

	var weapon := ProceduralWeapon.new()
	weapon.configure_from_def(get_weapon_def(weapon_id))
	return weapon


## Builds a compact 3D low-poly world display mesh for Mystery Box cycling and Pack-a-Punch slot.
static func build_display_mesh(
	weapon_id: StringName,
	pap_tier: int = 0,
	elemental_mod: StringName = &""
) -> Node3D:
	var def: Dictionary = get_weapon_def(weapon_id)
	var style: String = String(def.get("style", "assault_rifle"))
	var col_primary: Color = def.get("primary_color", Color(0.24, 0.26, 0.30))
	var col_accent: Color = def.get("accent_color", Color(0.42, 0.28, 0.16))
	var col_glow: Color = def.get("glow_color", Color(0.30, 1.0, 0.55))

	var mat_primary: Material
	var mat_accent: Material
	var mat_steel: Material
	var mat_glow: Material

	if pap_tier > 0:
		var accent: Color = WeaponBase.get_elemental_color(elemental_mod) if elemental_mod != &"" else Color(1.0, 0.28, 0.92)
		mat_primary = WeaponBase._create_pap_camo_material(accent)
		mat_steel = mat_primary
		mat_accent = MeshBuilder.create_flat_material(Color(0.18, 0.14, 0.24), 0.55, 0.45, accent, 0.35)
		mat_glow = MeshBuilder.create_flat_material(accent, 0.15, 0.0, accent, 3.6)
	else:
		mat_primary = (
			GrimeMaterials.painted_metal(col_primary, 0.14, 0.42, GrimeMaterials.Space.OBJECT, 6.0)
			if style == "ray_gun"
			else GrimeMaterials.gunmetal(col_primary.darkened(0.42), 0.28, 0.35, 0.9)
		)
		mat_accent = GrimeMaterials.leather(col_accent.darkened(0.18), 0.42)
		mat_steel = GrimeMaterials.gunmetal(Color(0.22, 0.24, 0.27), 0.24, 0.25, 0.92)
		mat_glow = GrimeMaterials.glow(col_glow, 3.0, false)

	var root := Node3D.new()
	root.name = "Display_%s" % String(weapon_id)

	match style:
		"pistol":
			MeshBuilder.add_mesh_part(root, "Slide", MeshBuilder.create_faceted_box(Vector3(0.42, 0.10, 0.09)), mat_primary, Vector3(0.02, 0.06, 0.0))
			MeshBuilder.add_mesh_part(root, "Frame", MeshBuilder.create_faceted_box(Vector3(0.38, 0.07, 0.08)), mat_accent, Vector3(0.0, 0.0, 0.0))
			MeshBuilder.add_mesh_part(root, "Grip", MeshBuilder.create_faceted_box(Vector3(0.11, 0.22, 0.08)), mat_accent, Vector3(-0.14, -0.12, 0.0), Vector3(0.0, 0.0, -14.0))
			MeshBuilder.add_mesh_part(root, "Sight", MeshBuilder.create_faceted_box(Vector3(0.03, 0.03, 0.03)), mat_glow, Vector3(0.20, 0.12, 0.0), Vector3.ZERO, false)
		"revolver":
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.036, 0.036, 0.42, 8), mat_steel, Vector3(0.18, 0.06, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Cylinder", MeshBuilder.create_faceted_cylinder(0.072, 0.072, 0.13, 10), mat_primary, Vector3(-0.06, 0.04, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Grip", MeshBuilder.create_faceted_box(Vector3(0.11, 0.23, 0.08)), mat_accent, Vector3(-0.20, -0.10, 0.0), Vector3(0.0, 0.0, -22.0))
		"garand":
			MeshBuilder.add_mesh_part(root, "Stock", MeshBuilder.create_faceted_box(Vector3(0.84, 0.12, 0.08)), mat_accent, Vector3(-0.10, 0.0, 0.0))
			MeshBuilder.add_mesh_part(root, "Receiver", MeshBuilder.create_faceted_box(Vector3(0.30, 0.11, 0.09)), mat_primary, Vector3(0.0, 0.06, 0.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.026, 0.028, 0.62, 6), mat_steel, Vector3(0.36, 0.07, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Butt", MeshBuilder.create_faceted_box(Vector3(0.28, 0.16, 0.08)), mat_accent, Vector3(-0.46, -0.04, 0.0), Vector3(0.0, 0.0, 10.0))
		"smg":
			MeshBuilder.add_mesh_part(root, "Receiver", MeshBuilder.create_faceted_cylinder(0.046, 0.046, 0.52, 8), mat_primary, Vector3(0.0, 0.05, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.022, 0.024, 0.34, 6), mat_steel, Vector3(0.36, 0.05, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "StickMag", MeshBuilder.create_faceted_box(Vector3(0.065, 0.34, 0.055)), mat_primary, Vector3(0.14, -0.15, 0.0))
			MeshBuilder.add_mesh_part(root, "Grip", MeshBuilder.create_faceted_box(Vector3(0.09, 0.20, 0.07)), mat_accent, Vector3(-0.18, -0.09, 0.0), Vector3(0.0, 0.0, -16.0))
		"shotgun":
			MeshBuilder.add_mesh_part(root, "Receiver", MeshBuilder.create_faceted_box(Vector3(0.36, 0.12, 0.09)), mat_primary, Vector3(-0.06, 0.04, 0.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.032, 0.034, 0.72, 8), mat_steel, Vector3(0.34, 0.08, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Tube", MeshBuilder.create_faceted_cylinder(0.026, 0.026, 0.60, 8), mat_primary, Vector3(0.30, 0.02, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Pump", MeshBuilder.create_faceted_box(Vector3(0.24, 0.085, 0.10)), mat_accent, Vector3(0.32, 0.01, 0.0))
			MeshBuilder.add_mesh_part(root, "Stock", MeshBuilder.create_faceted_box(Vector3(0.36, 0.14, 0.085)), mat_accent, Vector3(-0.38, -0.03, 0.0), Vector3(0.0, 0.0, 12.0))
		"lmg":
			MeshBuilder.add_mesh_part(root, "Body", MeshBuilder.create_faceted_box(Vector3(0.58, 0.16, 0.13)), mat_primary, Vector3(0.0, 0.05, 0.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.032, 0.034, 0.48, 8), mat_steel, Vector3(0.46, 0.06, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "AmmoBox", MeshBuilder.create_faceted_box(Vector3(0.20, 0.22, 0.22)), mat_accent, Vector3(0.06, -0.14, 0.0))
			MeshBuilder.add_mesh_part(root, "Stock", MeshBuilder.create_faceted_box(Vector3(0.30, 0.14, 0.10)), mat_primary, Vector3(-0.40, 0.0, 0.0))
		"sniper":
			MeshBuilder.add_mesh_part(root, "Receiver", MeshBuilder.create_faceted_box(Vector3(0.46, 0.13, 0.10)), mat_primary, Vector3(-0.08, 0.03, 0.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.028, 0.034, 0.88, 8), mat_steel, Vector3(0.44, 0.06, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Brake", MeshBuilder.create_faceted_box(Vector3(0.14, 0.08, 0.10)), mat_primary, Vector3(0.90, 0.06, 0.0))
			MeshBuilder.add_mesh_part(root, "Scope", MeshBuilder.create_faceted_cylinder(0.042, 0.036, 0.40, 8), mat_primary, Vector3(0.0, 0.17, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Stock", MeshBuilder.create_faceted_box(Vector3(0.34, 0.15, 0.09)), mat_accent, Vector3(-0.44, -0.02, 0.0))
		"ray_gun":
			MeshBuilder.add_mesh_part(root, "Body", MeshBuilder.create_faceted_cylinder(0.075, 0.09, 0.36, 8), mat_primary, Vector3(-0.04, 0.05, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.026, 0.052, 0.40, 8), mat_steel, Vector3(0.28, 0.05, 0.0), Vector3(0.0, 0.0, 90.0))
			for idx in range(3):
				var rad: float = 0.088 - float(idx) * 0.016
				MeshBuilder.add_mesh_part(root, "Ring_%d" % idx, MeshBuilder.create_faceted_cylinder(rad, rad, 0.03, 8), mat_glow, Vector3(0.16 + float(idx) * 0.10, 0.05, 0.0), Vector3(0.0, 0.0, 90.0), false)
			MeshBuilder.add_mesh_part(root, "Grip", MeshBuilder.create_faceted_box(Vector3(0.10, 0.22, 0.08)), mat_accent, Vector3(-0.16, -0.10, 0.0), Vector3(0.0, 0.0, -18.0))
		"wunderwaffe":
			MeshBuilder.add_mesh_part(root, "Body", MeshBuilder.create_faceted_box(Vector3(0.56, 0.16, 0.13)), mat_primary, Vector3(-0.04, 0.04, 0.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.036, 0.044, 0.56, 8), mat_steel, Vector3(0.42, 0.06, 0.0), Vector3(0.0, 0.0, 90.0))
			for idx in range(3):
				MeshBuilder.add_mesh_part(root, "Bulb_%d" % idx, MeshBuilder.create_faceted_cylinder(0.032, 0.032, 0.15, 6), mat_glow, Vector3(-0.10 + float(idx) * 0.16, 0.15, 0.07), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(root, "Stock", MeshBuilder.create_faceted_box(Vector3(0.36, 0.14, 0.09)), mat_accent, Vector3(-0.44, -0.02, 0.0))
		_:
			# assault_rifle
			MeshBuilder.add_mesh_part(root, "Receiver", MeshBuilder.create_faceted_box(Vector3(0.46, 0.12, 0.09)), mat_primary, Vector3(-0.02, 0.04, 0.0))
			MeshBuilder.add_mesh_part(root, "Handguard", MeshBuilder.create_faceted_box(Vector3(0.34, 0.095, 0.08)), mat_accent, Vector3(0.28, 0.04, 0.0))
			MeshBuilder.add_mesh_part(root, "Barrel", MeshBuilder.create_faceted_cylinder(0.024, 0.026, 0.36, 6), mat_steel, Vector3(0.54, 0.06, 0.0), Vector3(0.0, 0.0, 90.0))
			MeshBuilder.add_mesh_part(root, "Mag", MeshBuilder.create_faceted_box(Vector3(0.09, 0.28, 0.065)), mat_primary, Vector3(0.14, -0.14, 0.0), Vector3(0.0, 0.0, 14.0))
			MeshBuilder.add_mesh_part(root, "Stock", MeshBuilder.create_faceted_box(Vector3(0.32, 0.13, 0.08)), mat_accent, Vector3(-0.36, 0.0, 0.0))
			MeshBuilder.add_mesh_part(root, "Grip", MeshBuilder.create_faceted_box(Vector3(0.08, 0.18, 0.07)), mat_primary, Vector3(-0.14, -0.10, 0.0), Vector3(0.0, 0.0, -16.0))

	return root


## Builds a flattened glowing chalk-white 3D weapon silhouette mounted on Wall Buy surfaces.
static func build_chalk_silhouette(weapon_id: StringName, chalk_color: Color = Color(0.86, 0.96, 1.0)) -> Node3D:
	var model: Node3D = build_display_mesh(weapon_id, 0, &"")
	model.name = "ChalkSilhouette"
	model.scale = Vector3(1.18, 1.18, 0.18)

	var chalk_mat := MeshBuilder.create_flat_material(
		chalk_color, 0.35, 0.0, chalk_color, 2.2
	)
	_override_all_meshes(model, chalk_mat)
	return model


static func _override_all_meshes(node: Node, mat: Material) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_override_all_meshes(child, mat)
