class_name PerkMachineProp
extends Node3D

## Retro-futuristic perk vending machine prop (decorative set dressing / focal light source).
## API CONTRACT (used by world builders): PerkMachineProp.create(style) -> PerkMachineProp
## The node's origin is at floor level, front faces local +Z. Footprint ~1.1 x 0.8 m, ~2.3 m tall.
## Purely visual: no collision is added here (world builders add their own blocking box if needed).

enum Style { JUGGERNOG_RED, SPEED_GREEN, QUICK_BLUE, DOUBLE_AMBER }

@export var style: Style = Style.JUGGERNOG_RED


static func create(machine_style: int = Style.JUGGERNOG_RED) -> PerkMachineProp:
	var p := PerkMachineProp.new()
	p.name = "PerkMachine"
	p.style = machine_style as Style
	return p


static func style_color(s: int) -> Color:
	match s:
		Style.SPEED_GREEN:
			return Color(0.35, 1.0, 0.35)
		Style.QUICK_BLUE:
			return Color(0.3, 0.7, 1.0)
		Style.DOUBLE_AMBER:
			return Color(1.0, 0.62, 0.15)
		_:
			return Color(1.0, 0.18, 0.12)


func _ready() -> void:
	_build()


func _build() -> void:
	if DisplayServer.get_name() == "headless":
		return

	var accent: Color = style_color(style)
	var paint_col: Color = _cabinet_paint_color(style)
	var style_seed: float = float(int(style)) * 17.3 + 3.1

	var mat_paint := GrimeMaterials.painted_metal(paint_col, 0.38, 0.55, GrimeMaterials.Space.OBJECT, 1.8)
	var mat_trim := GrimeMaterials.shared(
		"perk_rust_trim",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.24, 0.24, 0.25), 0.58, 0.82, GrimeMaterials.Space.OBJECT, 2.4)
	)
	var mat_dark_steel := GrimeMaterials.shared(
		"perk_dark_steel",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.14, 0.15, 0.16), 0.45, 0.78, GrimeMaterials.Space.OBJECT, 2.8)
	)
	var mat_chrome := GrimeMaterials.shared(
		"perk_worn_chrome",
		func() -> Material:
			return GrimeMaterials.gunmetal(Color(0.38, 0.40, 0.42), 0.25, 0.45, 0.88)
	)
	var mat_marquee := GrimeMaterials.emissive_sign(accent, 2.6, 0.22, style_seed, accent * 0.16)
	var mat_bay_back := GrimeMaterials.emissive_sign(accent.lerp(Color(1.0, 0.92, 0.8), 0.25), 1.5, 0.08, style_seed + 5.0, accent * 0.12)
	var mat_glass := GrimeMaterials.grimy_glass(Color(0.07, 0.10, 0.09), 0.28, accent * 0.3, 0.45)
	var mat_bottle := GrimeMaterials.grimy_glass(accent * 0.45, 0.65, accent, 2.2)

	# --- 1) 4 Stubby Rusted Legs + Foot Pads (y = 0.0 .. 0.14) ---
	var leg_mesh := CylinderMesh.new()
	leg_mesh.top_radius = 0.048
	leg_mesh.bottom_radius = 0.032
	leg_mesh.height = 0.14
	leg_mesh.radial_segments = 10
	var foot_mesh := CylinderMesh.new()
	foot_mesh.top_radius = 0.045
	foot_mesh.bottom_radius = 0.052
	foot_mesh.height = 0.025
	foot_mesh.radial_segments = 10

	for lx in [-0.44, 0.44]:
		for lz in [-0.30, 0.30]:
			MeshBuilder.add_mesh_part(self, "Leg", leg_mesh, mat_trim, Vector3(lx, 0.07, lz))
			MeshBuilder.add_mesh_part(self, "Foot", foot_mesh, mat_dark_steel, Vector3(lx, 0.012, lz))

	# --- 2) Lower Sheet-Metal Cabinet (y = 0.14 .. 1.06, footprint ~1.06 x 0.76) ---
	MeshBuilder.add_mesh_part(self, "BasePlinth", _box_mesh(Vector3(1.08, 0.08, 0.78)), mat_trim, Vector3(0.0, 0.18, 0.0))
	MeshBuilder.add_mesh_part(self, "LowerBody", _box_mesh(Vector3(1.04, 0.84, 0.74)), mat_paint, Vector3(0.0, 0.64, 0.0))

	# Vertical rusted corner bumper rails
	for cx in [-0.52, 0.52]:
		for cz in [-0.37, 0.37]:
			MeshBuilder.add_mesh_part(self, "CornerRail", _box_mesh(Vector3(0.045, 1.84, 0.045)), mat_trim, Vector3(cx, 1.10, cz))

	# Front lower service door panel + retro emblem badge
	MeshBuilder.add_mesh_part(self, "LowerDoorPanel", _box_mesh(Vector3(0.76, 0.68, 0.03)), mat_paint, Vector3(-0.06, 0.64, 0.375))
	var badge_disc := CylinderMesh.new()
	badge_disc.top_radius = 0.14
	badge_disc.bottom_radius = 0.14
	badge_disc.height = 0.025
	badge_disc.radial_segments = 16
	MeshBuilder.add_mesh_part(self, "BadgeRing", badge_disc, mat_trim, Vector3(-0.06, 0.76, 0.39), Vector3(90.0, 0.0, 0.0))
	var badge_inner := CylinderMesh.new()
	badge_inner.top_radius = 0.11
	badge_inner.bottom_radius = 0.11
	badge_inner.height = 0.028
	badge_inner.radial_segments = 16
	MeshBuilder.add_mesh_part(self, "BadgeGlow", badge_inner, mat_bay_back, Vector3(-0.06, 0.76, 0.392), Vector3(90.0, 0.0, 0.0), false)

	# --- 3) Dispense Chute, Coin Slot & Cooling Vents ---
	# Dispense chute (bottom-center-left)
	MeshBuilder.add_mesh_part(self, "ChuteFrame", _box_mesh(Vector3(0.42, 0.22, 0.06)), mat_trim, Vector3(-0.06, 0.42, 0.38))
	MeshBuilder.add_mesh_part(self, "ChuteRecess", _box_mesh(Vector3(0.34, 0.15, 0.05)), mat_dark_steel, Vector3(-0.06, 0.42, 0.395), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(self, "ChuteFlap", _box_mesh(Vector3(0.32, 0.11, 0.02)), mat_chrome, Vector3(-0.06, 0.44, 0.41), Vector3(-16.0, 0.0, 0.0))

	# Coin mechanism plate (front right)
	MeshBuilder.add_mesh_part(self, "CoinPlate", _box_mesh(Vector3(0.16, 0.38, 0.035)), mat_chrome, Vector3(0.39, 0.76, 0.38))
	MeshBuilder.add_mesh_part(self, "CoinSlit", _box_mesh(Vector3(0.02, 0.06, 0.02)), mat_dark_steel, Vector3(0.39, 0.84, 0.395), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(self, "CoinReturnGlow", _box_mesh(Vector3(0.07, 0.04, 0.02)), mat_marquee, Vector3(0.39, 0.66, 0.395), Vector3.ZERO, false)

	# Side & lower cooling louver vents
	for side_x in [-0.525, 0.525]:
		for vy in [0.34, 0.42, 0.50, 0.58]:
			MeshBuilder.add_mesh_part(self, "SideVent", _box_mesh(Vector3(0.025, 0.025, 0.42)), mat_dark_steel, Vector3(side_x, vy, 0.0), Vector3(0.0, 0.0, 20.0 if side_x > 0 else -20.0), false)

	# --- 4) Upper Cabinet & Recessed Glass Display Bay (y = 1.06 .. 1.98) ---
	MeshBuilder.add_mesh_part(self, "BayBackWall", _box_mesh(Vector3(1.04, 0.92, 0.32)), mat_paint, Vector3(0.0, 1.52, -0.21))
	MeshBuilder.add_mesh_part(self, "BaySideL", _box_mesh(Vector3(0.16, 0.92, 0.42)), mat_paint, Vector3(-0.44, 1.52, 0.16))
	MeshBuilder.add_mesh_part(self, "BaySideR", _box_mesh(Vector3(0.16, 0.92, 0.42)), mat_paint, Vector3(0.44, 1.52, 0.16))
	MeshBuilder.add_mesh_part(self, "BayFloor", _box_mesh(Vector3(0.76, 0.06, 0.42)), mat_trim, Vector3(0.0, 1.09, 0.16))
	MeshBuilder.add_mesh_part(self, "BayCeiling", _box_mesh(Vector3(0.76, 0.06, 0.42)), mat_trim, Vector3(0.0, 1.95, 0.16))

	# Backlit glowing panel inside bay + 2 metal shelves
	MeshBuilder.add_mesh_part(self, "BayDiffuser", _box_mesh(Vector3(0.68, 0.78, 0.03)), mat_bay_back, Vector3(0.0, 1.52, -0.04), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(self, "ShelfLow", _box_mesh(Vector3(0.68, 0.022, 0.30)), mat_dark_steel, Vector3(0.0, 1.36, 0.14))
	MeshBuilder.add_mesh_part(self, "ShelfHigh", _box_mesh(Vector3(0.68, 0.022, 0.30)), mat_dark_steel, Vector3(0.0, 1.64, 0.14))

	# Backlit perk bottles inside the display bay (3 per shelf)
	var bottle_body := CylinderMesh.new()
	bottle_body.top_radius = 0.038
	bottle_body.bottom_radius = 0.042
	bottle_body.height = 0.15
	bottle_body.radial_segments = 10
	var bottle_neck := CylinderMesh.new()
	bottle_neck.top_radius = 0.016
	bottle_neck.bottom_radius = 0.032
	bottle_neck.height = 0.065
	bottle_neck.radial_segments = 8
	for sy in [1.37, 1.65]:
		for bx in [-0.20, 0.0, 0.20]:
			MeshBuilder.add_mesh_part(self, "BottleBody", bottle_body, mat_bottle, Vector3(bx, sy + 0.085, 0.12), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(self, "BottleNeck", bottle_neck, mat_bottle, Vector3(bx, sy + 0.19, 0.12), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(self, "BottleCap", _box_mesh(Vector3(0.034, 0.016, 0.034)), mat_chrome, Vector3(bx, sy + 0.228, 0.12), Vector3.ZERO, false)

	# Grimy glass front pane + rusted steel bezel frame
	MeshBuilder.add_mesh_part(self, "DisplayGlass", _box_mesh(Vector3(0.70, 0.80, 0.022)), mat_glass, Vector3(0.0, 1.52, 0.335), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(self, "GlassFrameL", _box_mesh(Vector3(0.035, 0.84, 0.04)), mat_trim, Vector3(-0.36, 1.52, 0.35))
	MeshBuilder.add_mesh_part(self, "GlassFrameR", _box_mesh(Vector3(0.035, 0.84, 0.04)), mat_trim, Vector3(0.36, 1.52, 0.35))
	MeshBuilder.add_mesh_part(self, "GlassFrameT", _box_mesh(Vector3(0.76, 0.035, 0.04)), mat_trim, Vector3(0.0, 1.93, 0.35))
	MeshBuilder.add_mesh_part(self, "GlassFrameB", _box_mesh(Vector3(0.76, 0.035, 0.04)), mat_trim, Vector3(0.0, 1.11, 0.35))

	# --- 5) Curved/Beveled Marquee Header & Crown (y = 1.98 .. 2.34) ---
	MeshBuilder.add_mesh_part(self, "MarqueeHousing", _box_mesh(Vector3(1.08, 0.28, 0.78)), mat_paint, Vector3(0.0, 2.12, 0.0))
	# Curved retro sheet-metal roof arch running side-to-side
	var arch := CylinderMesh.new()
	arch.top_radius = 0.39
	arch.bottom_radius = 0.39
	arch.height = 1.08
	arch.radial_segments = 14
	MeshBuilder.add_mesh_part(self, "CurvedCrown", arch, mat_paint, Vector3(0.0, 2.02, 0.0), Vector3(0.0, 0.0, 90.0))
	MeshBuilder.add_mesh_part(self, "CrownBezel", _box_mesh(Vector3(1.12, 0.04, 0.82)), mat_trim, Vector3(0.0, 1.99, 0.0))

	# Illuminated Marquee Sign Panel on front +Z
	MeshBuilder.add_mesh_part(self, "MarqueeBezel", _box_mesh(Vector3(0.92, 0.22, 0.05)), mat_trim, Vector3(0.0, 2.14, 0.39))
	MeshBuilder.add_mesh_part(self, "MarqueeSign", _box_mesh(Vector3(0.84, 0.16, 0.03)), mat_marquee, Vector3(0.0, 2.14, 0.408), Vector3.ZERO, false)

	var label := Label3D.new()
	label.name = "MarqueeTitle"
	label.text = _style_title(style)
	label.position = Vector3(0.0, 2.14, 0.43)
	label.pixel_size = 0.0038
	label.font_size = 34
	label.outline_size = 8
	label.modulate = Color(1.0, 0.96, 0.86)
	label.outline_modulate = Color(0.08, 0.04, 0.04)
	add_child(label)

	# --- 6) Dedicated Warm Colored Practical Light onto Wet Floor in Front ---
	var light := OmniLight3D.new()
	light.name = "PerkMachineLight"
	light.position = Vector3(0.0, 1.50, 0.92)
	light.light_color = accent.lerp(Color(1.0, 0.82, 0.58), 0.32)
	light.light_energy = 2.0
	light.omni_range = 6.5
	light.omni_attenuation = 1.5
	light.light_volumetric_fog_energy = 1.4
	light.shadow_enabled = false
	add_child(light)
	FlickerLight.attach(light, FlickerLight.Mode.WARM, 0.45, mat_marquee)


static func _box_mesh(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b


static func _cabinet_paint_color(s: int) -> Color:
	match s:
		Style.SPEED_GREEN:
			return Color(0.14, 0.34, 0.16)
		Style.QUICK_BLUE:
			return Color(0.14, 0.28, 0.42)
		Style.DOUBLE_AMBER:
			return Color(0.46, 0.28, 0.09)
		_:
			return Color(0.44, 0.10, 0.09)


static func _style_title(s: int) -> String:
	match s:
		Style.SPEED_GREEN:
			return "SPEED COLA"
		Style.QUICK_BLUE:
			return "QUICK REVIVE"
		Style.DOUBLE_AMBER:
			return "DOUBLE TAP"
		_:
			return "JUGGERNOG"

