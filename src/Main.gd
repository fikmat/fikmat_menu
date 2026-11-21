extends Node3D

var games = []
var index : int
var current_game_pid : int
var game_starting := false
var game_starting_timer : Timer
var tween_speed := 0.5

var settings : Dictionary

var move_just_pressed := false
var move_timer : Timer

@onready var header := $Header
@onready var subheader := $Subheader
@onready var game_description := get_node("GameDescription")
var tween : Tween

func _ready() -> void:
	if OS.has_feature("standalone"):
		get_window().mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)

	OS.execute("./bin/create_pid_file", [str(OS.get_process_id()), "menu"])

	move_timer = Timer.new()
	move_timer.connect("timeout", Callable(self, "_move_timeout"))
	move_timer.set_one_shot(true)
	add_child(move_timer)

	game_starting_timer = Timer.new()
	game_starting_timer.connect("timeout", Callable(self, "_game_started"))
	game_starting_timer.set_one_shot(true)
	add_child(game_starting_timer)

	settings = _import_json("./settings.json")
	print("current settings:")
	print(settings)

	if settings.has("header_color"):
		header.set("theme_override_colors/font_color", Color(settings.header_color))
		subheader.set("theme_override_colors/font_color", Color(settings.header_color))

	print("---")
	print("games:")

	var configs = []
	var dir = DirAccess.open('./configs')
	if dir == null:
		push_error("cannot open ./configs")
	else:
		dir.list_dir_begin()
		var filename = dir.get_next()
		while filename != "":
			if filename.ends_with(".json"):
				configs.append(dir.get_current_dir() + "/" + filename)
			filename = dir.get_next()
		dir.list_dir_end()

	configs.sort()

	for config_path in configs:
		var json_data = _import_json(config_path)
		
		# TODO: validate config data
		if json_data.is_empty():
			push_error("skipping invalid config " + config_path)
			continue
		json_data.year = int(json_data.get("year", 0))

		games.append(json_data)
		print(json_data)

	if games.is_empty():
		push_error("no valid game configs found")
		return

	var i := 0
	while games.size() <= 9:
		games.push_back(games[i].duplicate())
		i += 1

	index = floor(games.size() / 2.0)

	for g in games:
		var thumb := MeshInstance3D.new()
		thumb.mesh = PlaneMesh.new()

		var image = Image.new()
		var material = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if image.load("./games/" + str(g.get("thumb", ""))) == OK:
			material.albedo_texture = ImageTexture.create_from_image(image)
		else:
			push_error("cannot load thumbnail for " + str(g.get("title", "?")))
		thumb.mesh.surface_set_material(0, material)
		thumb.rotation_degrees.x = 90

		add_child(thumb)
		g.thumb_instance = thumb

	_update_thumbs()


func _update_thumbs(direction = 0) -> void:
	# Create a new tween for Godot 4
	if tween:
		tween.kill()
	tween = create_tween()
	tween.set_parallel(true)
	
	for i in games.size():
		var x = 2 + 0.3 * abs(i - index)
		var thumb = games[i].thumb_instance

		if i < index:
			if direction > 0 && i == 0:
				_interpolate_thumb_translation(thumb, -1 * x, -1.5, false)
				_interpolate_thumb_rotation(thumb, 75, false)
			else:
				_interpolate_thumb_translation(thumb, -1 * x, -1.5)
				_interpolate_thumb_rotation(thumb, 75)
		elif i > index:
			if direction < 0 && i == games.size() - 1:
				_interpolate_thumb_translation(thumb, x, -1.5, false)
				_interpolate_thumb_rotation(thumb, -75, false)
			else:
				_interpolate_thumb_translation(thumb, x, -1.5)
				_interpolate_thumb_rotation(thumb, -75)
		else:
			_interpolate_thumb_translation(thumb, 0, 0)
			_interpolate_thumb_rotation(thumb, 0)

			_update_game_description(games[i])


func _interpolate_thumb_translation(thumb, x, z, animate = true) -> void:
	if animate:
		tween.tween_property(thumb, "position", Vector3(x, 0, z), tween_speed).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN)
	else:
		thumb.position = Vector3(x, 0, z)


func _interpolate_thumb_rotation(thumb, degrees, animate = true) -> void:
	if animate:
		tween.tween_property(thumb, "rotation_degrees", Vector3(90, degrees, 0), tween_speed).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN)
	else:
		thumb.rotation_degrees = Vector3(90, degrees, 0)


func _update_game_description(data) -> void:
	var lines = [str(data.get("title", "")), str(data.get("authors", ""))]
	if data.get("year", 0) != 0:
		lines.append(str(data.year))
	game_description.text = "\n".join(lines)


func _set_system_volume(data) -> void:
	if data.has("volume"):
		OS.execute("./bin/set_volume", [str(int(data.volume))])
	else:
		OS.execute("./bin/set_volume", ["70"])


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT, KEY_A:
				if _can_move():
					_move_index(-1)
					_update_thumbs(-1)
			KEY_RIGHT, KEY_D:
				if _can_move():
					_move_index(1)
					_update_thumbs(1)
			KEY_ENTER, KEY_V, KEY_B, KEY_K, KEY_L:
				if !game_starting:
					print("launching " + games[index].title)
					current_game_pid = OS.create_process("./games/" + games[index].filename, [])
					print("current game PID - " + str(current_game_pid))
					game_starting = true
					game_starting_timer.set_wait_time(3)
					game_starting_timer.start()
					OS.execute("./bin/create_pid_file", [str(current_game_pid), "game"])
					_set_system_volume(games[index])


func _notification(what) -> void:
	if what == MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN:
		game_starting = false
		print("focus in")
	elif what == MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT:
		print("focus out")


func _game_started() -> void:
	game_starting = false


func _can_move() -> bool:
	if move_just_pressed:
		return false
	else:
		move_just_pressed = true
		move_timer.set_wait_time(0.5)
		move_timer.start()
		return true

func _move_timeout() -> void:
	move_just_pressed = false


func _move_index(n: int) -> void:
	if n > 0:
		games.push_front(games.pop_back())
	elif n < 0:
		games.push_back(games.pop_front())


func _import_json(path: String) -> Dictionary:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json = file.get_as_text()
	file.close()

	var data = JSON.parse_string(json)
	if data is Dictionary:
		return data
	else:
		return {}
