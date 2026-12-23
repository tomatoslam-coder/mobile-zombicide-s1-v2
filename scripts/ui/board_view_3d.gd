class_name BoardView3D
extends Node3D

## 2.5D angled tactical board (fixed 50 deg pitch Camera3D), 8px drag deadzone,
## damped panning, pinch/wheel zoom clamp, tile/zone/door/objective/car/spawn visuals,
## and ground-plane raycast picking (zero state mutation).

signal zone_clicked(zone_id: String)
signal door_clicked(door_id: String)
signal objective_clicked(obj_id: String)
signal car_clicked(car_id: String)
signal spawn_clicked(spawn_id: String)
signal survivor_clicked(survivor_id: String)

const WORLD_SCALE: float = 10.0
const CAMERA_PITCH_DEG: float = -50.0
const DRAG_DEADZONE_PX: float = 8.0
const MIN_ZOOM: float = 7.0
const MAX_ZOOM: float = 28.0
const PAN_LERP: float = 12.0

var world_root: Node3D = null
var camera: Camera3D = null
var board_layer: Node3D = null
var highlight_layer: Node3D = null
var token_layer: Node3D = null

var target_focus: Vector3 = Vector3.ZERO
var current_focus: Vector3 = Vector3.ZERO
var target_zoom: float = 14.0
var current_zoom: float = 14.0
var board_bounds: Rect2 = Rect2(0.0, 0.0, 10.0, 10.0)

var _state: CoreState.GameState = null
var _dragging: bool = false
var _drag_active: bool = false
var _drag_start_px: Vector2 = Vector2.ZERO
var _last_pointer_px: Vector2 = Vector2.ZERO
var _touches: Dictionary = {}
var _last_pinch_dist: float = 0.0
var _token_positions: Array[Dictionary] = []
var ui_blocked: bool = false
var _block_until_frame: int = 0


func block_input_for_frames(frames: int = 2) -> void:
	_block_until_frame = maxi(_block_until_frame, Engine.get_process_frames() + frames)
	_dragging = false
	_drag_active = false


func is_input_blocked() -> bool:
	return ui_blocked or Engine.get_process_frames() <= _block_until_frame


func _ready() -> void:
	_ensure_rig()


func _ensure_rig() -> void:
	if world_root != null:
		return
	world_root = get_node_or_null("WorldRoot") as Node3D
	if world_root == null:
		world_root = Node3D.new()
		world_root.name = "WorldRoot"
		add_child(world_root)

	board_layer = Node3D.new()
	board_layer.name = "BoardLayer"
	world_root.add_child(board_layer)

	highlight_layer = Node3D.new()
	highlight_layer.name = "HighlightLayer"
	world_root.add_child(highlight_layer)

	token_layer = Node3D.new()
	token_layer.name = "TokenLayer"
	world_root.add_child(token_layer)

	camera = get_node_or_null("Camera3D") as Camera3D
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera3D"
		camera.fov = 45.0
		add_child(camera)
	camera.rotation_degrees = Vector3(CAMERA_PITCH_DEG, 0.0, 0.0)

	if get_node_or_null("SunLight") == null:
		var light: DirectionalLight3D = DirectionalLight3D.new()
		light.name = "SunLight"
		light.rotation_degrees = Vector3(-55.0, 28.0, 0.0)
		light.light_energy = 1.25
		add_child(light)

	if get_node_or_null("WorldEnv") == null:
		var env_node: WorldEnvironment = WorldEnvironment.new()
		env_node.name = "WorldEnv"
		var env: Environment = Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.06, 0.07, 0.09)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.75, 0.78, 0.85)
		env.ambient_light_energy = 0.65
		env_node.environment = env
		add_child(env_node)

	_apply_camera_transform()


func _process(delta: float) -> void:
	if camera == null:
		return
	var w: float = clampf(PAN_LERP * delta, 0.0, 1.0)
	current_focus = current_focus.lerp(target_focus, w)
	current_zoom = lerpf(current_zoom, target_zoom, w)
	_apply_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if is_input_blocked():
		_dragging = false
		_drag_active = false
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			handle_zoom(-1.5)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			handle_zoom(1.5)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_pointer(mb.position)
			else:
				_end_pointer(mb.position)
	elif event is InputEventMouseMotion:
		if _dragging:
			_move_pointer((event as InputEventMouseMotion).position)
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
			if _touches.size() == 1:
				_begin_pointer(st.position)
			elif _touches.size() == 2:
				_drag_active = false
				_last_pinch_dist = _pinch_distance()
		else:
			if _touches.size() == 1 and _touches.has(st.index):
				_end_pointer(st.position)
			_touches.erase(st.index)
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _touches.size() == 1:
			_move_pointer(sd.position)
		elif _touches.size() == 2:
			var dist: float = _pinch_distance()
			handle_zoom((_last_pinch_dist - dist) * 0.04)
			_last_pinch_dist = dist


func rebuild_board(state: CoreState.GameState) -> void:
	_ensure_rig()
	_state = state
	_clear_children(board_layer)
	_clear_children(highlight_layer)
	_clear_children(token_layer)
	_token_positions.clear()

	if state == null or state.zones.is_empty():
		return

	var min_x: float = 1e9
	var min_z: float = 1e9
	var max_x: float = -1e9
	var max_z: float = -1e9

	for zid_v: Variant in state.zones.keys():
		var z: CoreState.ZoneState = state.zones[String(zid_v)]
		var rect: Rect2 = z.world_bbox
		var pos: Vector3 = zone_world_pos(z)
		var sx: float = maxf(0.4, rect.size.x * WORLD_SCALE - 0.14)
		var sz: float = maxf(0.4, rect.size.y * WORLD_SCALE - 0.14)
		min_x = minf(min_x, rect.position.x * WORLD_SCALE)
		min_z = minf(min_z, rect.position.y * WORLD_SCALE)
		max_x = maxf(max_x, rect.end.x * WORLD_SCALE)
		max_z = maxf(max_z, rect.end.y * WORLD_SCALE)

		var base_col: Color = Color(0.24, 0.27, 0.32) if z.zone_type == CoreState.ZoneType.STREET else Color(0.40, 0.34, 0.27)
		var mesh_inst: MeshInstance3D = _make_quad(Vector2(sx, sz), base_col)
		mesh_inst.name = "Zone_%s" % z.zone_id.replace(":", "_")
		mesh_inst.position = Vector3(pos.x, 0.0, pos.z)
		board_layer.add_child(mesh_inst)

		if z.manhole_count > 0:
			var mh: Label3D = _make_label("MH x%d" % z.manhole_count, Color(0.75, 0.55, 0.95), 26)
			mh.position = Vector3(pos.x, 0.06, pos.z + sz * 0.25)
			mh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			board_layer.add_child(mh)

	board_bounds = Rect2(min_x, min_z, maxf(1.0, max_x - min_x), maxf(1.0, max_z - min_z))
	target_focus = Vector3(board_bounds.get_center().x, 0.0, board_bounds.get_center().y)
	current_focus = target_focus
	target_zoom = clampf(maxf(board_bounds.size.x, board_bounds.size.y) * 0.85, MIN_ZOOM, MAX_ZOOM)
	current_zoom = target_zoom
	_apply_camera_transform()
	refresh_tokens(state)


func refresh_tokens(state: CoreState.GameState) -> void:
	_state = state
	_clear_children(token_layer)
	_token_positions.clear()
	if state == null:
		return

	# Doors
	for d_v: Variant in state.doors.values():
		var d: CoreState.DoorState = d_v
		if not state.zones.has(d.zone_a) or not state.zones.has(d.zone_b):
			continue
		var pa: Vector3 = zone_world_pos(state.zones[d.zone_a])
		var pb: Vector3 = zone_world_pos(state.zones[d.zone_b])
		var mid: Vector3 = (pa + pb) * 0.5 + Vector3(0.0, 0.18, 0.0)
		var col: Color = Color(0.22, 0.78, 0.36) if d.state == CoreState.DoorStatus.OPEN else _door_color(d.color)
		var box: MeshInstance3D = _make_box(Vector3(0.55, 0.36, 0.55), col)
		box.position = mid
		token_layer.add_child(box)
		var lbl: Label3D = _make_label("開" if d.state == CoreState.DoorStatus.OPEN else "門", Color.WHITE, 28)
		lbl.position = mid + Vector3(0.0, 0.35, 0.0)
		token_layer.add_child(lbl)
		_token_positions.append({"kind": "door", "id": d.door_id, "pos": mid, "radius": 1.10})

	# Objectives
	for ob: CoreState.ObjectiveState in state.objective_tokens:
		if ob.taken or not state.zones.has(ob.zone_id):
			continue
		var pos: Vector3 = zone_world_pos(state.zones[ob.zone_id]) + Vector3(-0.7, 0.14, -0.7)
		var col: Color = _door_color(ob.color_or_role)
		var box: MeshInstance3D = _make_box(Vector3(0.70, 0.28, 0.70), col)
		box.position = pos
		token_layer.add_child(box)
		var lbl: Label3D = _make_label("X", Color.WHITE, 42)
		lbl.position = pos + Vector3(0.0, 0.40, 0.0)
		token_layer.add_child(lbl)
		_token_positions.append({"kind": "objective", "id": ob.objective_id, "pos": pos, "radius": 1.05})

	# Cars
	for car: CoreState.CarState in state.cars:
		if car.exited_board or not state.zones.has(car.zone_id):
			continue
		var pos: Vector3 = zone_world_pos(state.zones[car.zone_id]) + Vector3(0.75, 0.25, -0.55)
		var col: Color = Color(0.88, 0.72, 0.16) if car.car_type == "pimpmobile" else Color(0.18, 0.38, 0.78)
		var box: MeshInstance3D = _make_box(Vector3(1.25, 0.55, 0.80), col)
		box.position = pos
		token_layer.add_child(box)
		var tag: String = "改裝車" if car.car_type == "pimpmobile" else "警車"
		if not car.stored_supplies.is_empty():
			tag += " %d/6" % car.stored_supplies.size()
		var lbl: Label3D = _make_label(tag, Color.WHITE, 30)
		lbl.position = pos + Vector3(0.0, 0.52, 0.0)
		token_layer.add_child(lbl)
		_token_positions.append({"kind": "car", "id": car.car_id, "pos": pos, "radius": 1.30})

	# Spawn zones
	for sz: CoreState.SpawnZoneState in state.spawn_zones:
		if not sz.is_active or not state.zones.has(sz.zone_id):
			continue
		var pos: Vector3 = zone_world_pos(state.zones[sz.zone_id]) + Vector3(0.0, 0.12, 0.8)
		var col: Color = Color(0.22, 0.48, 0.92) if sz.color == "blue" else Color(0.85, 0.16, 0.18)
		var box: MeshInstance3D = _make_box(Vector3(0.90, 0.22, 0.90), col)
		box.position = pos
		token_layer.add_child(box)
		var lbl: Label3D = _make_label("SPAWN", Color.WHITE, 28)
		lbl.position = pos + Vector3(0.0, 0.34, 0.0)
		token_layer.add_child(lbl)
		_token_positions.append({"kind": "spawn", "id": sz.spawn_id, "pos": pos, "radius": 1.10})


func set_highlights(zone_labels: Dictionary, mode: String) -> void:
	_clear_children(highlight_layer)
	if _state == null:
		return
	var col: Color = Color(0.20, 0.82, 0.45, 0.34)
	if mode == "attack":
		col = Color(0.92, 0.25, 0.20, 0.36)
	elif mode == "drive":
		col = Color(0.92, 0.72, 0.18, 0.36)
	for zid_v: Variant in zone_labels.keys():
		var zid: String = String(zid_v)
		if not _state.zones.has(zid):
			continue
		var z: CoreState.ZoneState = _state.zones[zid]
		var pos: Vector3 = zone_world_pos(z)
		var sx: float = maxf(0.35, z.world_bbox.size.x * WORLD_SCALE - 0.32)
		var sz: float = maxf(0.35, z.world_bbox.size.y * WORLD_SCALE - 0.32)
		var quad: MeshInstance3D = _make_quad(Vector2(sx, sz), col)
		quad.position = Vector3(pos.x, 0.04, pos.z)
		highlight_layer.add_child(quad)
		var txt: String = String(zone_labels[zid])
		if not txt.is_empty():
			var lbl: Label3D = _make_label(txt, Color(1.0, 0.98, 0.82), 34)
			lbl.position = Vector3(pos.x, 0.14, pos.z)
			lbl.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
			highlight_layer.add_child(lbl)


func focus_zone(zone_id: String) -> void:
	if _state == null:
		return
	var zid: String = _state.resolve_zone_id(zone_id)
	if not _state.zones.has(zid):
		return
	var pos: Vector3 = zone_world_pos(_state.zones[zid])
	target_focus = _clamp_focus(Vector3(pos.x, 0.0, pos.z))


func handle_pointer_drag(delta_px: Vector2) -> bool:
	if delta_px.length() < DRAG_DEADZONE_PX and not _drag_active:
		return false
	_drag_active = true
	var scale_f: float = current_zoom * 0.0022
	target_focus = _clamp_focus(target_focus + Vector3(-delta_px.x * scale_f, 0.0, -delta_px.y * scale_f))
	return true


func handle_zoom(delta: float) -> void:
	target_zoom = clampf(target_zoom + delta, MIN_ZOOM, MAX_ZOOM)


func zone_world_pos(z: CoreState.ZoneState) -> Vector3:
	return Vector3(z.world_center.x * WORLD_SCALE, 0.0, z.world_center.y * WORLD_SCALE)


func _begin_pointer(pos: Vector2) -> void:
	_dragging = true
	_drag_active = false
	_drag_start_px = pos
	_last_pointer_px = pos


func _move_pointer(pos: Vector2) -> void:
	if not _drag_active and pos.distance_to(_drag_start_px) < DRAG_DEADZONE_PX:
		return
	var delta: Vector2 = pos - _last_pointer_px
	_last_pointer_px = pos
	handle_pointer_drag(delta)


func _end_pointer(pos: Vector2) -> void:
	var was_drag: bool = _drag_active or pos.distance_to(_drag_start_px) >= DRAG_DEADZONE_PX
	_dragging = false
	_drag_active = false
	if not was_drag and not is_input_blocked():
		_pick_screen_point(pos)


func _pick_screen_point(screen_pos: Vector2) -> void:
	if camera == null or _state == null:
		return
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)
	if hit == null:
		return
	var wp: Vector3 = hit as Vector3

	# 1. Active survivor priority: 48px screen-space snap OR 1.25m upright cylinder
	if _state.survivors.has(_state.active_survivor_id):
		var asv: CoreState.SurvivorState = _state.survivors[_state.active_survivor_id]
		if asv.status == CoreState.SurvivorStatus.ALIVE and _state.zones.has(asv.zone_id):
			var sp: Vector3 = zone_world_pos(_state.zones[asv.zone_id]) + Vector3(0.0, 0.55, 0.0)
			var screen_dist: float = camera.unproject_position(sp).distance_to(screen_pos)
			if screen_dist <= 48.0 or Vector2(wp.x - sp.x, wp.z - sp.z).length() <= 1.25:
				survivor_clicked.emit(asv.survivor_id)
				return

	# 2. Direct manipulation tokens (doors, objectives, cars, spawns)
	for t: Dictionary in _token_positions:
		var tp: Vector3 = t["pos"]
		if Vector2(wp.x - tp.x, wp.z - tp.z).length() <= float(t["radius"]):
			match String(t["kind"]):
				"door": door_clicked.emit(String(t["id"]))
				"objective": objective_clicked.emit(String(t["id"]))
				"car": car_clicked.emit(String(t["id"]))
				"spawn": spawn_clicked.emit(String(t["id"]))
			return

	# 3. Ground zone bbox hit
	var gx: float = wp.x / WORLD_SCALE
	var gy: float = wp.z / WORLD_SCALE
	for zid_v: Variant in _state.zones.keys():
		var z: CoreState.ZoneState = _state.zones[String(zid_v)]
		if z.world_bbox.has_point(Vector2(gx, gy)):
			zone_clicked.emit(z.zone_id)
			return


func _apply_camera_transform() -> void:
	if camera == null:
		return
	var rad: float = deg_to_rad(-CAMERA_PITCH_DEG)
	var offset: Vector3 = Vector3(0.0, sin(rad) * current_zoom, cos(rad) * current_zoom)
	camera.position = current_focus + offset
	camera.rotation_degrees = Vector3(CAMERA_PITCH_DEG, 0.0, 0.0)


func _clamp_focus(pos: Vector3) -> Vector3:
	return Vector3(
		clampf(pos.x, board_bounds.position.x, board_bounds.end.x),
		0.0,
		clampf(pos.z, board_bounds.position.y, board_bounds.end.y)
	)


func _pinch_distance() -> float:
	var vals: Array = _touches.values()
	return (vals[0] as Vector2).distance_to(vals[1] as Vector2) if vals.size() >= 2 else 0.0


func _door_color(c: String) -> Color:
	if c == "blue": return Color(0.20, 0.50, 0.92)
	if c == "green": return Color(0.20, 0.78, 0.36)
	return Color(0.84, 0.24, 0.20)


func _make_quad(sz: Vector2, col: Color) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = sz
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	if col.a < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.mesh = pm
	mi.material_override = mat
	return mi


func _make_box(sz: Vector3, col: Color) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mi.mesh = bm
	mi.material_override = mat
	return mi


func _make_label(txt: String, col: Color, fsize: int) -> Label3D:
	var lbl: Label3D = Label3D.new()
	lbl.text = txt
	lbl.font_size = maxi(20, fsize)
	lbl.modulate = col
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	return lbl


func _clear_children(node: Node) -> void:
	if node == null:
		return
	for ch: Node in node.get_children():
		ch.queue_free()
