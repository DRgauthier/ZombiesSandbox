class_name MeshBuilder
extends RefCounted

## Procedural low-poly mesh and faceted material builder.
## Generates crisp flat-shaded geometry without any external 3D asset files.


## When true (default), every non-emissive material produced by create_flat_material is
## upgraded with shared procedural NoiseTexture2D grime / rust detail maps (see GrimeMaterials)
## so no surface in the game renders as a flat solid color.
static var grime_detail_enabled: bool = true


static func create_flat_material(
	color: Color,
	roughness: float = 0.85,
	metallic: float = 0.05,
	emission: Color = Color.BLACK,
	emission_energy: float = 0.0
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _grade_albedo(color) if emission_energy <= 0.0 else color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	elif grime_detail_enabled and color.a >= 0.999:
		GrimeMaterials.apply_grime_detail(mat, metallic)
	return mat


## Pulls saturated "toy" albedo colors toward a grimy, slightly darker desaturated tone so
## legacy primitives sit inside the dark retro-industrial palette.
static func _grade_albedo(color: Color) -> Color:
	var lum: float = color.r * 0.299 + color.g * 0.587 + color.b * 0.114
	var grey := Color(lum, lum * 1.02, lum * 0.98, color.a)
	var graded: Color = color.lerp(grey, 0.22)
	graded.r *= 0.9
	graded.g *= 0.9
	graded.b *= 0.9
	return graded


static func create_unshaded_material(color: Color, alpha: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, alpha)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 0.999:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


## Converts any PrimitiveMesh into a flat-shaded (faceted) ArrayMesh so every triangle
## has sharp low-poly normals regardless of primitive smoothness.
static func make_faceted_mesh(primitive: PrimitiveMesh) -> ArrayMesh:
	var src_arrays: Array = primitive.get_mesh_arrays()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)

	var verts: PackedVector3Array = src_arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = PackedVector2Array()
	if src_arrays[Mesh.ARRAY_TEX_UV] != null:
		uvs = src_arrays[Mesh.ARRAY_TEX_UV]

	if src_arrays[Mesh.ARRAY_INDEX] != null:
		var indices: PackedInt32Array = src_arrays[Mesh.ARRAY_INDEX]
		for i in range(indices.size()):
			var idx: int = indices[i]
			if idx < uvs.size():
				st.set_uv(uvs[idx])
			st.add_vertex(verts[idx])
	else:
		for i in range(verts.size()):
			if i < uvs.size():
				st.set_uv(uvs[i])
			st.add_vertex(verts[i])

	st.generate_normals()
	return st.commit()


static func create_faceted_box(size: Vector3) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = size
	return make_faceted_mesh(box)


static func create_faceted_cylinder(
	top_radius: float,
	bottom_radius: float,
	height: float,
	radial_segments: int = 8
) -> ArrayMesh:
	var cyl := CylinderMesh.new()
	cyl.top_radius = top_radius
	cyl.bottom_radius = bottom_radius
	cyl.height = height
	cyl.radial_segments = radial_segments
	cyl.rings = 1
	return make_faceted_mesh(cyl)


static func create_faceted_prism(size: Vector3) -> ArrayMesh:
	var prism := PrismMesh.new()
	prism.size = size
	return make_faceted_mesh(prism)


static func create_faceted_sphere(radius: float, radial_segments: int = 8, rings: int = 5) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = radial_segments
	sphere.rings = rings
	return make_faceted_mesh(sphere)


static func add_mesh_part(
	parent: Node3D,
	part_name: String,
	mesh: Mesh,
	material: Material,
	local_pos: Vector3 = Vector3.ZERO,
	local_rot_deg: Vector3 = Vector3.ZERO,
	cast_shadows: bool = true
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = local_pos
	mi.rotation_degrees = local_rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func add_static_box(
	parent: Node3D,
	body_name: String,
	size: Vector3,
	material: Material,
	local_pos: Vector3,
	local_rot_deg: Vector3 = Vector3.ZERO,
	collision_layer: int = 1
) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.position = local_pos
	body.rotation_degrees = local_rot_deg
	body.collision_layer = collision_layer
	body.collision_mask = 0

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)

	var mi := MeshInstance3D.new()
	mi.mesh = create_faceted_box(size)
	mi.material_override = material
	body.add_child(mi)

	parent.add_child(body)
	return body
