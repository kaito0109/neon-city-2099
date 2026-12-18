extends Node3D

var train: Node3D
var elapsed := 0.0

func _model(id: String, pos: Vector3) -> Node3D:
	var model := ModelLoader.load_model("res://assets/models/pearl_" + id + ".glb")
	model.position = pos
	add_child(model)
	for child in model.find_children("*", "MeshInstance3D", true, false):
		child.visibility_range_end = 145.0
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return model

func _solid(pos: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = pos
	add_child(body)

func build(hotel: Node3D) -> void:
	name = "PearlBoulevard"
	_fountain()
	_model("arcade", hotel.position)
	for x in [22.5,33.5]:
		_solid(Vector3(x,2.55,29.4),Vector3(.82,5.1,.82))
	var street := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(32,10)
	street.mesh = plane
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://casino/boulevard.gdshader")
	street.material_override = finish
	street.position = Vector3(24,.112,22)
	add_child(street)
	var names := ["居酒屋　月", "ラーメン", "焼き鳥", "夜市食堂"]
	for i in range(4):
		var x := 14.0 + i*5.05
		_model("yatai",Vector3(x,0,14))
		_solid(Vector3(x,4,12.5),Vector3(5,8,3))
		_solid(Vector3(x,.53,14.84),Vector3(5,1.06,1.68))
		hotel._sign(names[i],Vector3(x,2.61,15.09)-hotel.position,48,Color(1,.94,.7),0)
		var sign_x := x + 2.18
		hotel._box("dark", Vector3(.22,2.65,.78),Vector3(sign_x,4.63,15.57)-hotel.position)
		var text: String = ["酒\n場","中\n華","炭\n火","食\n堂"][i]
		hotel._sign(text,Vector3(sign_x-.12,4.63,15.57)-hotel.position,64,Color(1,.48,.28) if i%2 else Color(.46,.91,1),-PI/2)
		var vendor := People.spawn("Suit" if i%2 else "Worker")
		if vendor:
			vendor.position = Vector3(x+.55,0,14.37)
			add_child(vendor)
			People.play(People.find_ap(vendor), "Idle_Neutral")
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(x,2.25,15.85)
		lamp.light_color = Color(1,.57,.31)
		lamp.omni_range = 5
		lamp.light_energy = 0.77
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 22
		add_child(lamp)
	# Track passes over the plaza between two covered terminals.
	for z in [-30,-10,10,30]:
		hotel._box("stone",Vector3(1.3,10,1.3),Vector3(37,5,z)-hotel.position,0,true)
		hotel._box("gold",Vector3(4,.55,1.8),Vector3(37,9.55,z)-hotel.position)
	hotel._box("stone",Vector3(4,1,70),Vector3(37,10.3,0)-hotel.position,0,true)
	for x in [35.04,38.96]:
		hotel._box("warm",Vector3(.14,.085,70),Vector3(x,10.48,0)-hotel.position)
	for z in [-38,38]:
		hotel._box("dark",Vector3(4.6,4.4,16),Vector3(37,12,z)-hotel.position)
	train = _model("express",Vector3(37,12.6,0))

func _process(delta: float) -> void:
	elapsed += delta
	train.position.z = 33.0*sin(elapsed*.31)

# A single mesh for all arching streams. UV.x tracks the water along each jet.
func _fountain() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for jet in range(9):
		var x := (jet-4)*.35
		var height := 1.7-.23*absf(jet-4)
		for segment in range(16):
			for corner in [0,1,2,2,1,3]:
				var t: float = (segment + (corner >> 1))/16.0
				surface.set_uv(Vector2(t,jet))
				surface.add_vertex(Vector3(x+.036*((corner%2)-.5),4*t*(1-t)*height,t-.5))
	var water := MeshInstance3D.new()
	water.mesh = surface.commit()
	water.position = Vector3(36,.84,28.4)
	var material := ShaderMaterial.new()
	material.shader = preload("res://casino/pearl_water.gdshader")
	water.material_override = material
	water.visibility_range_end = 65
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
