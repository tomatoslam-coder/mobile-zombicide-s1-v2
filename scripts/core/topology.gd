class_name Topology
extends RefCounted

## HOOK-04: Board topology builder, tile rotation, Union-Find street merging,
## Building Compartment flood-fill, movement legality, LOS, and 2-layer zombie BFS.
## Zero UI dependencies; strictly adheres to SPEC_LOCK.md (H4-01..H4-06, ADJ-05/06/07/15/17/34).

const DIRS: Array[String] = ["N", "E", "S", "W"]
const DIR_ORDER: Dictionary = {"N": 0, "E": 1, "S": 2, "W": 3}
const OPPOSITE_DIR: Dictionary = {"N": "S", "E": "W", "S": "N", "W": "E"}
const SEAM_OVERLAP_EPS: float = 0.05
const OPENING_ALIGN_EPS: float = 0.18


static func build_board(mission_cfg: Dictionary, tiles_db: Dictionary, existing_state: CoreState.GameState = null) -> CoreState.GameState:
	var state: CoreState.GameState = existing_state if existing_state != null else CoreState.GameState.new()
	state.zones.clear()
	state.zone_aliases.clear()
	state.buildings.clear()
	state.doors.clear()
	state.mission_id = String(mission_cfg.get("mission_id", ""))
	state.mission_special_rules = mission_cfg.get("special_rules", {}).duplicate(true)

	var raw_zones: Dictionary = {}
	var placed_by_grid: Dictionary = {}
	var placed_list: Array[Dictionary] = []

	for entry_v: Variant in mission_cfg.get("layout", []):
		var entry: Dictionary = entry_v
		var tile_id: String = String(entry.get("tile_id", ""))
		var tile_def: Dictionary = tiles_db.get(tile_id, {})
		if tile_def.is_empty():
			continue
		var gpos: Array = entry.get("grid_pos", [0, 0])
		var gx: int = int(gpos[0])
		var gy: int = int(gpos[1])
		var rot_steps: int = int(posmod(int(entry.get("rotation_deg", 0)), 360) / 90)
		var placed: Dictionary = {
			"tile_id": tile_id,
			"gx": gx,
			"gy": gy,
			"rot_steps": rot_steps,
			"tile_def": tile_def,
			"raw_ids": [],
			"edge_openings": [],
		}
		_register_tile_raw_zones(placed, raw_zones)
		_register_tile_edge_openings(placed)
		placed_by_grid[Vector2i(gx, gy)] = placed
		placed_list.append(placed)

	var uf_parent: Dictionary = {}
	for raw_id_v: Variant in raw_zones.keys():
		var rid: String = String(raw_id_v)
		uf_parent[rid] = rid

	var cross_building_links: Array[Dictionary] = []
	_process_cross_tile_seams(placed_list, placed_by_grid, raw_zones, uf_parent, cross_building_links)
	_materialize_merged_zones(state, raw_zones, uf_parent)
	_wire_internal_connections(state, placed_list, raw_zones)
	_wire_cross_building_links(state, cross_building_links)
	_wire_mission_doors(state, mission_cfg, raw_zones)
	_sort_all_zone_edges(state)
	_compute_building_compartments(state, mission_cfg)
	return state


static func can_walk(state: CoreState.GameState, from_zone_id: String, to_zone_id: String) -> bool:
	var a: String = state.resolve_zone_id(from_zone_id)
	var b: String = state.resolve_zone_id(to_zone_id)
	if a == b or not state.zones.has(a) or not state.zones.has(b):
		return false
	var za: CoreState.ZoneState = state.zones[a]
	for edge: CoreState.ZoneEdge in za.edges:
		if edge.target_zone_id == b and _is_edge_open(state, edge):
			return true
	return false


static func can_drive(state: CoreState.GameState, from_zone_id: String, to_zone_id: String) -> bool:
	var a: String = state.resolve_zone_id(from_zone_id)
	var b: String = state.resolve_zone_id(to_zone_id)
	if a == b or not state.zones.has(a) or not state.zones.has(b):
		return false
	var za: CoreState.ZoneState = state.zones[a]
	var zb: CoreState.ZoneState = state.zones[b]
	if za.zone_type != CoreState.ZoneType.STREET or zb.zone_type != CoreState.ZoneType.STREET:
		return false
	for edge: CoreState.ZoneEdge in za.edges:
		if edge.target_zone_id == b and edge.link_type == CoreState.LinkType.STREET_CROSSING:
			return true
	return false


static func check_los(state: CoreState.GameState, from_zone_id: String, to_zone_id: String) -> Dictionary:
	var a: String = state.resolve_zone_id(from_zone_id)
	var b: String = state.resolve_zone_id(to_zone_id)
	if not state.zones.has(a) or not state.zones.has(b):
		return {"visible": false, "distance": -1}
	if a == b:
		return {"visible": true, "distance": 0}

	var za: CoreState.ZoneState = state.zones[a]
	var best_dist: int = -1

	if za.zone_type == CoreState.ZoneType.STREET:
		for dir: String in DIRS:
			var d: int = _trace_street_ray(state, a, b, dir, 0, true)
			if d >= 0 and (best_dist < 0 or d < best_dist):
				best_dist = d
	else:
		for edge: CoreState.ZoneEdge in za.edges:
			if not _is_edge_open(state, edge):
				continue
			var nz: CoreState.ZoneState = state.zones.get(edge.target_zone_id, null)
			if nz == null:
				continue
			if nz.zone_type == CoreState.ZoneType.BUILDING:
				if nz.zone_id == b and (best_dist < 0 or 1 < best_dist):
					best_dist = 1
			elif nz.zone_type == CoreState.ZoneType.STREET and edge.link_type == CoreState.LinkType.DOOR:
				if nz.zone_id == b and (best_dist < 0 or 1 < best_dist):
					best_dist = 1
				var d: int = _trace_street_ray(state, nz.zone_id, b, edge.direction, 1, false)
				if d >= 0 and (best_dist < 0 or d < best_dist):
					best_dist = d

	return {"visible": best_dist >= 0, "distance": best_dist}


static func get_zombie_next_steps(state: CoreState.GameState, from_zone_id: String, target_zones: Array[String]) -> Array[String]:
	var start: String = state.resolve_zone_id(from_zone_id)
	if not state.zones.has(start) or target_zones.is_empty():
		return []

	var targets: Array[String] = []
	var target_set: Dictionary = {}
	for raw_t: String in target_zones:
		var t: String = state.resolve_zone_id(raw_t)
		if state.zones.has(t) and not target_set.has(t):
			target_set[t] = true
			targets.append(t)
	if targets.is_empty() or target_set.has(start):
		return []

	var dist_open: Dictionary = _reverse_bfs(state, targets, false)
	if dist_open.has(start):
		return _pick_best_next_steps(state, start, dist_open)

	var dist_all: Dictionary = _reverse_bfs(state, targets, true)
	if not dist_all.has(start):
		return []
	return _pick_best_next_steps(state, start, dist_all)


static func _trace_street_ray(state: CoreState.GameState, start_street: String, target_id: String, dir: String, base_dist: int, allow_enter_building: bool) -> int:
	var cur_id: String = start_street
	var dist: int = base_dist
	var visited: Dictionary = {cur_id: true}
	var best: int = -1

	while true:
		var cur_zone: CoreState.ZoneState = state.zones.get(cur_id, null)
		if cur_zone == null:
			break
		var next_street: String = ""
		for edge: CoreState.ZoneEdge in cur_zone.edges:
			if edge.direction != dir or not _is_edge_open(state, edge):
				continue
			var nz: CoreState.ZoneState = state.zones.get(edge.target_zone_id, null)
			if nz == null:
				continue
			if nz.zone_type == CoreState.ZoneType.BUILDING:
				if allow_enter_building and nz.zone_id == target_id:
					var cand: int = dist + 1
					if best < 0 or cand < best:
						best = cand
			elif nz.zone_type == CoreState.ZoneType.STREET:
				if not visited.has(nz.zone_id):
					if nz.zone_id == target_id:
						var cand2: int = dist + 1
						if best < 0 or cand2 < best:
							best = cand2
					if next_street.is_empty():
						next_street = nz.zone_id
		if next_street.is_empty():
			break
		visited[next_street] = true
		cur_id = next_street
		dist += 1
	return best


static func _reverse_bfs(state: CoreState.GameState, targets: Array[String], treat_all_doors_open: bool) -> Dictionary:
	var dist: Dictionary = {}
	var queue: Array[String] = []
	for t: String in targets:
		dist[t] = 0
		queue.append(t)

	var head: int = 0
	while head < queue.size():
		var cur: String = queue[head]
		head += 1
		var cur_d: int = int(dist[cur])
		var cz: CoreState.ZoneState = state.zones[cur]
		for edge: CoreState.ZoneEdge in cz.edges:
			if not treat_all_doors_open and not _is_edge_open(state, edge):
				continue
			var nb: String = edge.target_zone_id
			if not dist.has(nb):
				dist[nb] = cur_d + 1
				queue.append(nb)
	return dist


static func _pick_best_next_steps(state: CoreState.GameState, start: String, dist_map: Dictionary) -> Array[String]:
	var start_d: int = int(dist_map[start])
	var cz: CoreState.ZoneState = state.zones[start]
	var candidates: Array[CoreState.ZoneEdge] = []
	for edge: CoreState.ZoneEdge in cz.edges:
		var nb: String = edge.target_zone_id
		if dist_map.has(nb) and int(dist_map[nb]) == start_d - 1:
			if _is_edge_open(state, edge):
				candidates.append(edge)

	candidates.sort_custom(_compare_edges)
	var out: Array[String] = []
	var seen: Dictionary = {}
	for e: CoreState.ZoneEdge in candidates:
		if not seen.has(e.target_zone_id):
			seen[e.target_zone_id] = true
			out.append(e.target_zone_id)
	return out


static func _is_edge_open(state: CoreState.GameState, edge: CoreState.ZoneEdge) -> bool:
	if edge.link_type == CoreState.LinkType.STREET_CROSSING or edge.link_type == CoreState.LinkType.INTERIOR_OPENING:
		return true
	if edge.link_type == CoreState.LinkType.DOOR:
		var door: CoreState.DoorState = state.doors.get(edge.door_id, null)
		return door != null and door.state == CoreState.DoorStatus.OPEN
	return false


static func _register_tile_raw_zones(placed: Dictionary, raw_zones: Dictionary) -> void:
	var tile_id: String = String(placed["tile_id"])
	var tile_def: Dictionary = placed["tile_def"]
	var gx: int = int(placed["gx"])
	var gy: int = int(placed["gy"])
	var rot_steps: int = int(placed["rot_steps"])

	var manhole_counts: Dictionary = {}
	for mh_v: Variant in tile_def.get("manholes", []):
		var mh: Dictionary = mh_v
		var m_zid: String = String(mh.get("zone_id", ""))
		manhole_counts[m_zid] = int(manhole_counts.get(m_zid, 0)) + 1

	for z_v: Variant in tile_def.get("zones", []):
		var z: Dictionary = z_v
		var local_id: String = String(z.get("id", ""))
		var raw_id: String = "%s:%s" % [tile_id, local_id]
		var bbox_arr: Array = z.get("bbox_norm", [0.0, 0.0, 1.0, 1.0])
		var world_bbox: Rect2 = _rotate_bbox(bbox_arr, rot_steps, gx, gy)
		var c_arr: Array = z.get("center_norm", [0.5, 0.5])
		var world_center: Vector2 = _rotate_point(Vector2(float(c_arr[0]), float(c_arr[1])), rot_steps) + Vector2(gx, gy)

		var rot_edges: Array[String] = []
		for e_v: Variant in z.get("tile_edges", []):
			rot_edges.append(_rotate_dir(String(e_v), rot_steps))

		var mh_cnt: int = int(manhole_counts.get(local_id, 0))
		if mh_cnt == 0 and bool(z.get("has_manhole", false)):
			mh_cnt = 1

		var ztype_str: String = String(z.get("type", "street"))
		var ztype: int = CoreState.ZoneType.BUILDING if ztype_str == "building" else CoreState.ZoneType.STREET
		var searchable: bool = bool(z.get("searchable", ztype == CoreState.ZoneType.BUILDING))
		raw_zones[raw_id] = {
			"raw_id": raw_id,
			"tile_id": tile_id,
			"local_id": local_id,
			"zone_type": ztype,
			"world_bbox": world_bbox,
			"world_center": world_center,
			"rot_edges": rot_edges,
			"manhole_count": mh_cnt,
			"is_searchable": searchable,
		}
		placed["raw_ids"].append(raw_id)


static func _register_tile_edge_openings(placed: Dictionary) -> void:
	var tile_id: String = String(placed["tile_id"])
	var tile_def: Dictionary = placed["tile_def"]
	var gx: int = int(placed["gx"])
	var gy: int = int(placed["gy"])
	var rot_steps: int = int(placed["rot_steps"])

	for op_v: Variant in tile_def.get("tile_edge_openings", []):
		var op: Dictionary = op_v
		var local_id: String = String(op.get("zone_id", ""))
		var rot_edge: String = _rotate_dir(String(op.get("edge", "")), rot_steps)
		var p_arr: Array = op.get("pos_norm", [0.5, 0.5])
		var world_pos: Vector2 = _rotate_point(Vector2(float(p_arr[0]), float(p_arr[1])), rot_steps) + Vector2(gx, gy)
		placed["edge_openings"].append({
			"raw_id": "%s:%s" % [tile_id, local_id],
			"edge": rot_edge,
			"world_pos": world_pos,
		})


static func _process_cross_tile_seams(
	placed_list: Array[Dictionary],
	placed_by_grid: Dictionary,
	raw_zones: Dictionary,
	uf_parent: Dictionary,
	cross_building_links: Array[Dictionary]
) -> void:
	var neighbor_specs: Array[Dictionary] = [
		{"dx": 1, "dy": 0, "edge_a": "E", "edge_b": "W", "axis": "y"},
		{"dx": 0, "dy": 1, "edge_a": "S", "edge_b": "N", "axis": "x"},
	]
	for placed_a: Dictionary in placed_list:
		var gx: int = int(placed_a["gx"])
		var gy: int = int(placed_a["gy"])
		for spec: Dictionary in neighbor_specs:
			var nb_key: Vector2i = Vector2i(gx + int(spec["dx"]), gy + int(spec["dy"]))
			if not placed_by_grid.has(nb_key):
				continue
			var placed_b: Dictionary = placed_by_grid[nb_key]
			var edge_a: String = String(spec["edge_a"])
			var edge_b: String = String(spec["edge_b"])
			var axis: String = String(spec["axis"])

			for rid_a: String in placed_a["raw_ids"]:
				var za: Dictionary = raw_zones[rid_a]
				if int(za["zone_type"]) != CoreState.ZoneType.STREET or not (edge_a in za["rot_edges"]):
					continue
				for rid_b: String in placed_b["raw_ids"]:
					var zb: Dictionary = raw_zones[rid_b]
					if int(zb["zone_type"]) != CoreState.ZoneType.STREET or not (edge_b in zb["rot_edges"]):
						continue
					if _rects_overlap_on_axis(za["world_bbox"], zb["world_bbox"], axis):
						_uf_union(uf_parent, rid_a, rid_b)

			for op_a: Dictionary in placed_a["edge_openings"]:
				if String(op_a["edge"]) != edge_a:
					continue
				var rza: Dictionary = raw_zones.get(String(op_a["raw_id"]), {})
				if rza.is_empty() or int(rza["zone_type"]) != CoreState.ZoneType.BUILDING:
					continue
				for op_b: Dictionary in placed_b["edge_openings"]:
					if String(op_b["edge"]) != edge_b:
						continue
					var rzb: Dictionary = raw_zones.get(String(op_b["raw_id"]), {})
					if rzb.is_empty() or int(rzb["zone_type"]) != CoreState.ZoneType.BUILDING:
						continue
					var pa: Vector2 = op_a["world_pos"]
					var pb: Vector2 = op_b["world_pos"]
					if pa.distance_to(pb) <= OPENING_ALIGN_EPS:
						cross_building_links.append({
							"raw_a": String(op_a["raw_id"]),
							"raw_b": String(op_b["raw_id"]),
							"dir": edge_a,
						})


static func _materialize_merged_zones(state: CoreState.GameState, raw_zones: Dictionary, uf_parent: Dictionary) -> void:
	var groups: Dictionary = {}
	for raw_id_v: Variant in raw_zones.keys():
		var rid: String = String(raw_id_v)
		var root: String = _uf_find(uf_parent, rid)
		if not groups.has(root):
			groups[root] = []
		groups[root].append(rid)

	for root_v: Variant in groups.keys():
		var members: Array = groups[root_v]
		members.sort()
		var canon_id: String = String(members[0])
		var first_raw: Dictionary = raw_zones[canon_id]
		var zstate: CoreState.ZoneState = CoreState.ZoneState.new(canon_id, int(first_raw["zone_type"]))
		var tile_set: Dictionary = {}
		var union_bbox: Rect2 = first_raw["world_bbox"]
		var total_mh: int = 0
		var any_searchable: bool = false

		for m_v: Variant in members:
			var rid: String = String(m_v)
			var rz: Dictionary = raw_zones[rid]
			state.zone_aliases[rid] = canon_id
			var tid: String = String(rz["tile_id"])
			tile_set[tid] = true
			union_bbox = union_bbox.merge(rz["world_bbox"])
			total_mh += int(rz["manhole_count"])
			any_searchable = any_searchable or bool(rz["is_searchable"])

		var tids: Array[String] = []
		for t_v: Variant in tile_set.keys():
			tids.append(String(t_v))
		tids.sort()
		zstate.tile_ids = tids
		zstate.manhole_count = total_mh
		zstate.is_searchable = any_searchable
		zstate.world_bbox = union_bbox
		zstate.world_center = union_bbox.get_center()
		state.zones[canon_id] = zstate


static func _wire_internal_connections(state: CoreState.GameState, placed_list: Array[Dictionary], raw_zones: Dictionary) -> void:
	for placed: Dictionary in placed_list:
		var tile_id: String = String(placed["tile_id"])
		var tile_def: Dictionary = placed["tile_def"]
		for conn_v: Variant in tile_def.get("internal_connections", []):
			var conn: Dictionary = conn_v
			var raw_a: String = "%s:%s" % [tile_id, String(conn.get("from", ""))]
			var raw_b: String = "%s:%s" % [tile_id, String(conn.get("to", ""))]
			if not raw_zones.has(raw_a) or not raw_zones.has(raw_b):
				continue
			var canon_a: String = state.resolve_zone_id(raw_a)
			var canon_b: String = state.resolve_zone_id(raw_b)
			if canon_a == canon_b:
				continue
			var ctype: String = String(conn.get("type", "street_adjacent"))
			var ltype: int = CoreState.LinkType.INTERIOR_OPENING if ctype == "fixed_opening" else CoreState.LinkType.STREET_CROSSING
			var dir_ab: String = _cardinal_dir_between(raw_zones[raw_a]["world_center"], raw_zones[raw_b]["world_center"])
			_add_bidirectional_edge(state, canon_a, canon_b, dir_ab, ltype, "")


static func _wire_cross_building_links(state: CoreState.GameState, links: Array[Dictionary]) -> void:
	for link: Dictionary in links:
		var canon_a: String = state.resolve_zone_id(String(link["raw_a"]))
		var canon_b: String = state.resolve_zone_id(String(link["raw_b"]))
		if canon_a == canon_b:
			continue
		_add_bidirectional_edge(state, canon_a, canon_b, String(link["dir"]), CoreState.LinkType.INTERIOR_OPENING, "")


static func _wire_mission_doors(state: CoreState.GameState, mission_cfg: Dictionary, raw_zones: Dictionary) -> void:
	for d_v: Variant in mission_cfg.get("doors", []):
		var d: Dictionary = d_v
		var door_id: String = String(d.get("id", ""))
		var base_tile: String = String(d.get("tile_id", ""))
		var from_tile: String = String(d.get("from_tile_id", base_tile))
		var to_tile: String = String(d.get("to_tile_id", base_tile))
		var raw_a: String = "%s:%s" % [from_tile, String(d.get("from_zone", ""))]
		var raw_b: String = "%s:%s" % [to_tile, String(d.get("to_zone", ""))]
		if not raw_zones.has(raw_a) or not raw_zones.has(raw_b):
			continue
		var canon_a: String = state.resolve_zone_id(raw_a)
		var canon_b: String = state.resolve_zone_id(raw_b)
		var status: int = CoreState.DoorStatus.OPEN if String(d.get("state", "closed")) == "open" else CoreState.DoorStatus.LOCKED
		var dstate: CoreState.DoorState = CoreState.DoorState.new(door_id, canon_a, canon_b, status)
		dstate.color = String(d.get("color", "standard"))
		dstate.unlock_condition = String(d.get("requires_objective", ""))
		dstate.linked_door_id = String(d.get("linked_door_id", ""))
		dstate.smashed_door = bool(d.get("smashed_door", false))
		state.doors[door_id] = dstate

		var dir_ab: String = _cardinal_dir_between(raw_zones[raw_a]["world_center"], raw_zones[raw_b]["world_center"])
		_replace_or_add_bidirectional_edge(state, canon_a, canon_b, dir_ab, CoreState.LinkType.DOOR, door_id)


static func _compute_building_compartments(state: CoreState.GameState, mission_cfg: Dictionary) -> void:
	var start_zones: Dictionary = {}
	var p_start: Variant = mission_cfg.get("player_start", null)
	if typeof(p_start) == TYPE_DICTIONARY and not (p_start as Dictionary).is_empty():
		var ps: Dictionary = p_start
		var raw_ps: String = "%s:%s" % [String(ps.get("tile_id", "")), String(ps.get("zone_id", ""))]
		start_zones[state.resolve_zone_id(raw_ps)] = true
	for ps_v: Variant in mission_cfg.get("player_starts", []):
		var ps2: Dictionary = ps_v
		var raw_ps2: String = "%s:%s" % [String(ps2.get("tile_id", "")), String(ps2.get("zone_id", ""))]
		start_zones[state.resolve_zone_id(raw_ps2)] = true

	var bldg_zids: Array[String] = []
	for zid_v: Variant in state.zones.keys():
		var zid: String = String(zid_v)
		var z: CoreState.ZoneState = state.zones[zid]
		if z.zone_type == CoreState.ZoneType.BUILDING:
			bldg_zids.append(zid)
	bldg_zids.sort()

	var visited: Dictionary = {}
	for seed_zid: String in bldg_zids:
		if visited.has(seed_zid):
			continue
		var comp_zones: Array[String] = []
		var queue: Array[String] = [seed_zid]
		visited[seed_zid] = true
		var has_start: bool = false
		var head: int = 0
		while head < queue.size():
			var cur: String = queue[head]
			head += 1
			comp_zones.append(cur)
			if start_zones.has(cur):
				has_start = true
			var cz: CoreState.ZoneState = state.zones[cur]
			for edge: CoreState.ZoneEdge in cz.edges:
				if edge.link_type != CoreState.LinkType.INTERIOR_OPENING:
					continue
				var nb: String = edge.target_zone_id
				if not visited.has(nb):
					var nz: CoreState.ZoneState = state.zones.get(nb, null)
					if nz != null and nz.zone_type == CoreState.ZoneType.BUILDING:
						visited[nb] = true
						queue.append(nb)

		comp_zones.sort()
		var bid: String = "bldg_%s" % comp_zones[0]
		var comp: CoreState.BuildingCompartment = CoreState.BuildingCompartment.new(bid, has_start)
		comp.zone_ids = comp_zones
		state.buildings[bid] = comp
		for z_id: String in comp_zones:
			var zs: CoreState.ZoneState = state.zones[z_id]
			zs.building_id = bid


static func _add_bidirectional_edge(state: CoreState.GameState, a: String, b: String, dir_ab: String, ltype: int, door_id: String) -> void:
	_add_single_edge(state.zones[a], dir_ab, b, ltype, door_id)
	_add_single_edge(state.zones[b], String(OPPOSITE_DIR[dir_ab]), a, ltype, door_id)


static func _replace_or_add_bidirectional_edge(state: CoreState.GameState, a: String, b: String, dir_ab: String, ltype: int, door_id: String) -> void:
	_remove_edges_between(state.zones[a], b)
	_remove_edges_between(state.zones[b], a)
	_add_bidirectional_edge(state, a, b, dir_ab, ltype, door_id)


static func _remove_edges_between(zone: CoreState.ZoneState, target_id: String) -> void:
	for i: int in range(zone.edges.size() - 1, -1, -1):
		if zone.edges[i].target_zone_id == target_id:
			zone.edges.remove_at(i)


static func _add_single_edge(zone: CoreState.ZoneState, dir: String, target_id: String, ltype: int, door_id: String) -> void:
	for e: CoreState.ZoneEdge in zone.edges:
		if e.target_zone_id == target_id and e.direction == dir and e.link_type == ltype and e.door_id == door_id:
			return
	zone.edges.append(CoreState.ZoneEdge.new(dir, target_id, ltype, door_id))


static func _sort_all_zone_edges(state: CoreState.GameState) -> void:
	for zid_v: Variant in state.zones.keys():
		var z: CoreState.ZoneState = state.zones[String(zid_v)]
		z.edges.sort_custom(_compare_edges)


static func _compare_edges(a: CoreState.ZoneEdge, b: CoreState.ZoneEdge) -> bool:
	var oa: int = int(DIR_ORDER.get(a.direction, 99))
	var ob: int = int(DIR_ORDER.get(b.direction, 99))
	if oa != ob:
		return oa < ob
	return a.target_zone_id < b.target_zone_id


static func _rotate_dir(dir: String, rot_steps: int) -> String:
	var idx: int = DIRS.find(dir)
	if idx < 0:
		return dir
	return DIRS[(idx + rot_steps) % 4]


static func _rotate_point(p: Vector2, rot_steps: int) -> Vector2:
	match rot_steps:
		1:
			return Vector2(1.0 - p.y, p.x)
		2:
			return Vector2(1.0 - p.x, 1.0 - p.y)
		3:
			return Vector2(p.y, 1.0 - p.x)
		_:
			return p


static func _rotate_bbox(bbox_arr: Array, rot_steps: int, gx: int, gy: int) -> Rect2:
	var p1: Vector2 = _rotate_point(Vector2(float(bbox_arr[0]), float(bbox_arr[1])), rot_steps) + Vector2(gx, gy)
	var p2: Vector2 = _rotate_point(Vector2(float(bbox_arr[2]), float(bbox_arr[3])), rot_steps) + Vector2(gx, gy)
	var min_p: Vector2 = Vector2(minf(p1.x, p2.x), minf(p1.y, p2.y))
	var max_p: Vector2 = Vector2(maxf(p1.x, p2.x), maxf(p1.y, p2.y))
	return Rect2(min_p, max_p - min_p)


static func _rects_overlap_on_axis(ra: Rect2, rb: Rect2, axis: String) -> bool:
	if axis == "y":
		return minf(ra.end.y, rb.end.y) - maxf(ra.position.y, rb.position.y) > SEAM_OVERLAP_EPS
	return minf(ra.end.x, rb.end.x) - maxf(ra.position.x, rb.position.x) > SEAM_OVERLAP_EPS


static func _cardinal_dir_between(a: Vector2, b: Vector2) -> String:
	var delta: Vector2 = b - a
	if absf(delta.x) >= absf(delta.y):
		return "E" if delta.x >= 0.0 else "W"
	return "S" if delta.y >= 0.0 else "N"


static func _uf_find(parent: Dictionary, x: String) -> String:
	var r: String = x
	while String(parent[r]) != r:
		r = String(parent[r])
	var cur: String = x
	while String(parent[cur]) != r:
		var nxt: String = String(parent[cur])
		parent[cur] = r
		cur = nxt
	return r


static func _uf_union(parent: Dictionary, a: String, b: String) -> void:
	var ra: String = _uf_find(parent, a)
	var rb: String = _uf_find(parent, b)
	if ra != rb:
		if ra < rb:
			parent[rb] = ra
		else:
			parent[ra] = rb
