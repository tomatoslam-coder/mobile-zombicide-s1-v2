class_name PieceRenderer3D
extends Node3D

## 2.5D Sprite3D standee renderer (Billboard Y-lock), circular/fan ring scattering
## (up to 10 visible standees per zone + xN overflow badge), 0.25s move Tween,
## drop-in spawn pop, and sequential Spawn Camera Tour queue.

signal tour_step_started(entry: Dictionary)
signal tour_finished()

const MAX_VISIBLE_PER_ZONE: int = 10
const MOVE_TWEEN_SEC: float = 0.25
const SPAWN_DROP_SEC: float = 0.25
const TOUR_HOLD_SEC: float = 0.6

var board_view: BoardView3D = null
var fast_forward: bool = false

var _pieces_root: Node3D = null
var _piece_nodes: Dictionary = {}
var _badge_nodes: Array[Node3D] = []
var _tour_queue: Array[Dictionary] = []
var _tour_timer: float = 0.0
var _tour_active: bool = false


func bind_board(p_board: BoardView3D) -> void:
	board_view = p_board
	if _pieces_root == null:
		_pieces_root = Node3D.new()
		_pieces_root.name = "PiecesLayer"
		if board_view.world_root != null:
			board_view.world_root.add_child(_pieces_root)
		else:
			add_child(_pieces_root)


func _process(delta: float) -> void:
	if not _tour_active:
		return
	_tour_timer -= delta * (2.0 if fast_forward else 1.0)
	if _tour_timer <= 0.0:
		_pop_next_tour_step()


func sync_pieces(state: CoreState.GameState) -> void:
	if board_view == null or state == null:
		return
	if _pieces_root == null:
		bind_board(board_view)

	for b: Node3D in _badge_nodes:
		if is_instance_valid(b):
			b.queue_free()
	_badge_nodes.clear()

	# Group all live pieces by zone_id
	var by_zone: Dictionary = {}
	var alive_ids: Dictionary = {}

	for sv_v: Variant in state.survivors.values():
		var sv: CoreState.SurvivorState = sv_v
		if sv.status != CoreState.SurvivorStatus.ALIVE or not state.zones.has(sv.zone_id):
			continue
		var pid: String = "sv:%s" % sv.survivor_id
		alive_ids[pid] = true
		if not by_zone.has(sv.zone_id):
			by_zone[sv.zone_id] = []
		(by_zone[sv.zone_id] as Array).append({
			"pid": pid, "kind": "survivor", "id": sv.survivor_id,
			"label": sv.survivor_id.to_upper(), "active": sv.survivor_id == state.active_survivor_id,
		})

	for z: CoreState.ZombieState in state.active_zombies:
		if not state.zones.has(z.zone_id):
			continue
		var pid: String = "zb:%s" % z.zombie_id
		alive_ids[pid] = true
		if not by_zone.has(z.zone_id):
			by_zone[z.zone_id] = []
		(by_zone[z.zone_id] as Array).append({
			"pid": pid, "kind": "zombie", "id": z.zombie_type,
			"label": AssetResolver.zombie_display_name(z.zombie_type), "active": false,
		})

	# Remove dead/despawned standees
	for existing_id_v: Variant in _piece_nodes.keys():
		var existing_id: String = String(existing_id_v)
		if not alive_ids.has(existing_id):
			var old_n: Node3D = _piece_nodes[existing_id]
			if is_instance_valid(old_n):
				old_n.queue_free()
			_piece_nodes.erase(existing_id)

	# Place / animate standees in ring slots
	for zid_v: Variant in by_zone.keys():
		var zid: String = String(zid_v)
		var list: Array = by_zone[zid]
		var zstate: CoreState.ZoneState = state.zones[zid]
		var center: Vector3 = board_view.zone_world_pos(zstate)
		var visible_cnt: int = mini(list.size(), MAX_VISIBLE_PER_ZONE)
		var radius: float = 0.0 if visible_cnt <= 1 else minf(0.95, 0.38 + visible_cnt * 0.06)

		for i: int in range(list.size()):
			var info: Dictionary = list[i]
			var pid: String = String(info["pid"])
			if i >= MAX_VISIBLE_PER_ZONE:
				if _piece_nodes.has(pid):
					(_piece_nodes[pid] as Node3D).visible = false
				continue

			var angle: float = (TAU * float(i)) / float(maxi(1, visible_cnt))
			var slot_pos: Vector3 = center + Vector3(cos(angle) * radius, 0.02, sin(angle) * radius)
			var is_new: bool = not _piece_nodes.has(pid)
			var node: Node3D = _piece_nodes[pid] if not is_new else _create_standee(info)
			node.visible = true
			_piece_nodes[pid] = node

			if is_new:
				_pieces_root.add_child(node)
				_animate_spawn(node, slot_pos)
			elif node.position.distance_to(slot_pos) > 0.05:
				_animate_move(node, slot_pos)
			else:
				node.position = slot_pos

		if list.size() > MAX_VISIBLE_PER_ZONE:
			var overflow: int = list.size() - MAX_VISIBLE_PER_ZONE
			var badge: Label3D = Label3D.new()
			badge.text = "x%d (+%d)" % [list.size(), overflow]
			badge.font_size = 32
			badge.modulate = Color(1.0, 0.86, 0.25)
			badge.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			badge.position = center + Vector3(0.0, 1.35, 0.0)
			_pieces_root.add_child(badge)
			_badge_nodes.append(badge)


func enqueue_spawn_tour(entries: Array[Dictionary]) -> void:
	for e: Dictionary in entries:
		_tour_queue.append(e)
	if not _tour_active and not _tour_queue.is_empty():
		_tour_active = true
		_pop_next_tour_step()


func skip_tour() -> void:
	_tour_queue.clear()
	_tour_active = false
	_tour_timer = 0.0
	tour_finished.emit()


func get_piece_count() -> int:
	return _piece_nodes.size()


func _pop_next_tour_step() -> void:
	if _tour_queue.is_empty():
		_tour_active = false
		tour_finished.emit()
		return
	var entry: Dictionary = _tour_queue.pop_front()
	if board_view != null and entry.has("zone_id"):
		board_view.focus_zone(String(entry["zone_id"]))
	tour_step_started.emit(entry)
	_tour_timer = 0.1 if fast_forward else TOUR_HOLD_SEC


func _create_standee(info: Dictionary) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = String(info["pid"]).replace(":", "_")
	var kind: String = String(info["kind"])
	var uid: String = String(info["id"])

	var sp: Sprite3D = Sprite3D.new()
	var cat: String = "survivors" if kind == "survivor" else "zombies"
	sp.texture = AssetResolver.resolve_texture(cat, uid)
	sp.pixel_size = 0.014
	sp.scale = _standee_scale(kind, uid)
	var tex_h: float = float(sp.texture.get_height()) if sp.texture != null else 96.0
	var world_h: float = tex_h * sp.pixel_size * sp.scale.y
	sp.rotation_degrees = Vector3.ZERO
	sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sp.position = Vector3(0.0, world_h * 0.5, 0.0)
	if bool(info.get("active", false)):
		sp.modulate = Color(1.22, 1.22, 0.92)
	root.add_child(sp)

	var lbl: Label3D = Label3D.new()
	lbl.text = String(info["label"])
	lbl.font_size = 32
	lbl.modulate = Color(0.98, 0.98, 1.0) if kind == "survivor" else Color(1.0, 0.88, 0.74)
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(0.0, world_h + 0.18, 0.0)
	root.add_child(lbl)
	return root


func _standee_scale(kind: String, uid: String) -> Vector3:
	if kind == "survivor":
		return Vector3(1.0, 1.15, 1.0)
	match uid:
		"fatty": return Vector3(1.32, 1.08, 1.0)
		"abomination": return Vector3(1.55, 1.50, 1.0)
		"runner": return Vector3(0.92, 0.92, 1.0)
		_: return Vector3(0.95, 0.95, 1.0)


func _animate_move(node: Node3D, dest: Vector3) -> void:
	if fast_forward or not node.is_inside_tree():
		node.position = dest
		return
	var tw: Tween = node.create_tween()
	tw.tween_property(node, "position", dest, MOVE_TWEEN_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _animate_spawn(node: Node3D, dest: Vector3) -> void:
	if fast_forward or not node.is_inside_tree():
		node.position = dest
		node.scale = Vector3.ONE
		return
	node.position = dest + Vector3(0.0, 1.6, 0.0)
	node.scale = Vector3(0.35, 0.35, 0.35)
	var tw: Tween = node.create_tween().set_parallel(true)
	tw.tween_property(node, "position", dest, SPAWN_DROP_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "scale", Vector3.ONE, SPAWN_DROP_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
