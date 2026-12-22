class_name Topology
extends RefCounted

## HOOK-04: Board topology builder, tile rotation, Union-Find street merging,
## Building Compartment flood-fill, movement legality, LOS, and 2-layer zombie BFS.
## Zero UI dependencies; strictly adheres to SPEC_LOCK.md (H4-01..H4-06, ADJ-05/06/07/15/17/34).

const DIRS: Array[String] = ["N", "E", "S", "W"]
const DIR_ORDER: Dictionary = {"N": 0, "E": 1, "S": 2, "W": 3}
const OPP_DIR: Dictionary = {"N": "S", "E": "W", "S": "N", "W": "E"}
const SEAM_EPS: float = 0.05
const OPEN_EPS: float = 0.18


static func build_board(mission_cfg: Dictionary, tiles_db: Dictionary, existing: CoreState.GameState = null) -> CoreState.GameState:
	var state: CoreState.GameState = existing if existing != null else CoreState.GameState.new()
	state.zones.clear()
	state.zone_aliases.clear()
	state.buildings.clear()
	state.doors.clear()
	state.mission_id = String(mission_cfg.get("mission_id", ""))
	state.mission_special_rules = mission_cfg.get("special_rules", {}).duplicate(true)

	var raw: Dictionary = {}
	var by_grid: Dictionary = {}
	var placed_list: Array[Dictionary] = []
	for e_v: Variant in mission_cfg.get("layout", []):
		var e: Dictionary = e_v
		var tid: String = String(e.get("tile_id", ""))
		var tdef: Dictionary = tiles_db.get(tid, {})
		if tdef.is_empty():
			continue
		var gp: Array = e.get("grid_pos", [0, 0])
		var p: Dictionary = {
			"tile_id": tid, "gx": int(gp[0]), "gy": int(gp[1]),
			"rot": int(posmod(int(e.get("rotation_deg", 0)), 360) / 90),
			"def": tdef, "raw_ids": [], "openings": [],
		}
		_collect_tile_data(p, raw)
		by_grid[Vector2i(p["gx"], p["gy"])] = p
		placed_list.append(p)

	var uf: Dictionary = {}
	for rid_v: Variant in raw.keys():
		uf[String(rid_v)] = String(rid_v)

	var cross_links: Array[Dictionary] = []
	_stitch_seams(placed_list, by_grid, raw, uf, cross_links)
	_materialize_zones(state, raw, uf)
	_wire_edges(state, placed_list, raw, cross_links, mission_cfg)
	_build_compartments(state, mission_cfg)
	return state


static func can_walk(state: CoreState.GameState, from_id: String, to_id: String) -> bool:
	var a: String = state.resolve_zone_id(from_id)
	var b: String = state.resolve_zone_id(to_id)
	if a == b or not state.zones.has(a) or not state.zones.has(b):
		return false
	for e: CoreState.ZoneEdge in (state.zones[a] as CoreState.ZoneState).edges:
		if e.target_zone_id == b and _edge_open(state, e):
			return true
	return false


static func can_drive(state: CoreState.GameState, from_id: String, to_id: String) -> bool:
	var a: String = state.resolve_zone_id(from_id)
	var b: String = state.resolve_zone_id(to_id)
	if a == b or not state.zones.has(a) or not state.zones.has(b):
		return false
	var za: CoreState.ZoneState = state.zones[a]
	var zb: CoreState.ZoneState = state.zones[b]
	if za.zone_type != CoreState.ZoneType.STREET or zb.zone_type != CoreState.ZoneType.STREET:
		return false
	for e: CoreState.ZoneEdge in za.edges:
		if e.target_zone_id == b and e.link_type == CoreState.LinkType.STREET_CROSSING:
			return true
	return false


static func check_los(state: CoreState.GameState, from_id: String, to_id: String) -> Dictionary:
	var a: String = state.resolve_zone_id(from_id)
	var b: String = state.resolve_zone_id(to_id)
	if not state.zones.has(a) or not state.zones.has(b):
		return {"visible": false, "distance": -1}
	if a == b:
		return {"visible": true, "distance": 0}

	var za: CoreState.ZoneState = state.zones[a]
	var best: int = -1
	if za.zone_type == CoreState.ZoneType.STREET:
		for d: String in DIRS:
			best = _min_pos(best, _ray(state, a, b, d, 0, true))
	else:
		for e: CoreState.ZoneEdge in za.edges:
			if not _edge_open(state, e) or not state.zones.has(e.target_zone_id):
				continue
			var nz: CoreState.ZoneState = state.zones[e.target_zone_id]
			if nz.zone_type == CoreState.ZoneType.BUILDING and nz.zone_id == b:
				best = _min_pos(best, 1)
			elif nz.zone_type == CoreState.ZoneType.STREET and e.link_type == CoreState.LinkType.DOOR:
				if nz.zone_id == b:
					best = _min_pos(best, 1)
				best = _min_pos(best, _ray(state, nz.zone_id, b, e.direction, 1, false))
	return {"visible": best >= 0, "distance": best}


static func get_zombie_next_steps(state: CoreState.GameState, from_id: String, target_zones: Array[String]) -> Array[String]:
	var start: String = state.resolve_zone_id(from_id)
	if not state.zones.has(start) or target_zones.is_empty():
		return []
	var targets: Array[String] = []
	var tset: Dictionary = {}
	for raw_t: String in target_zones:
		var t: String = state.resolve_zone_id(raw_t)
		if state.zones.has(t) and not tset.has(t):
			tset[t] = true
			targets.append(t)
	if targets.is_empty() or tset.has(start):
		return []

	var dist: Dictionary = _rev_bfs(state, targets, false)
	if not dist.has(start):
		dist = _rev_bfs(state, targets, true)
	if not dist.has(start):
		return []

	var want: int = int(dist[start]) - 1
	var cands: Array[CoreState.ZoneEdge] = []
	for e: CoreState.ZoneEdge in (state.zones[start] as CoreState.ZoneState).edges:
		if dist.has(e.target_zone_id) and int(dist[e.target_zone_id]) == want and _edge_open(state, e):
			cands.append(e)
	cands.sort_custom(_cmp_edge)
	var out: Array[String] = []
	var seen: Dictionary = {}
	for e: CoreState.ZoneEdge in cands:
		if not seen.has(e.target_zone_id):
			seen[e.target_zone_id] = true
			out.append(e.target_zone_id)
	return out


static func _ray(state: CoreState.GameState, cur: String, target: String, dir: String, dist: int, enter_bldg: bool) -> int:
	var visited: Dictionary = {cur: true}
	var best: int = -1
	while state.zones.has(cur):
		var nxt_st: String = ""
		for e: CoreState.ZoneEdge in (state.zones[cur] as CoreState.ZoneState).edges:
			if e.direction != dir or not _edge_open(state, e) or not state.zones.has(e.target_zone_id):
				continue
			var nz: CoreState.ZoneState = state.zones[e.target_zone_id]
			if nz.zone_type == CoreState.ZoneType.BUILDING:
				if enter_bldg and nz.zone_id == target:
					best = _min_pos(best, dist + 1)
			elif not visited.has(nz.zone_id):
				if nz.zone_id == target:
					best = _min_pos(best, dist + 1)
				if nxt_st.is_empty():
					nxt_st = nz.zone_id
		if nxt_st.is_empty():
			break
		visited[nxt_st] = true
		cur = nxt_st
		dist += 1
	return best


static func _rev_bfs(state: CoreState.GameState, targets: Array[String], all_doors: bool) -> Dictionary:
	var dist: Dictionary = {}
	var q: Array[String] = []
	for t: String in targets:
		dist[t] = 0
		q.append(t)
	var head: int = 0
	while head < q.size():
		var cur: String = q[head]
		head += 1
		var nd: int = int(dist[cur]) + 1
		for e: CoreState.ZoneEdge in (state.zones[cur] as CoreState.ZoneState).edges:
			if (all_doors or _edge_open(state, e)) and not dist.has(e.target_zone_id):
				dist[e.target_zone_id] = nd
				q.append(e.target_zone_id)
	return dist


static func _edge_open(state: CoreState.GameState, e: CoreState.ZoneEdge) -> bool:
	if e.link_type != CoreState.LinkType.DOOR:
		return true
	var d: CoreState.DoorState = state.doors.get(e.door_id, null)
	return d != null and d.state == CoreState.DoorStatus.OPEN


static func _collect_tile_data(p: Dictionary, raw: Dictionary) -> void:
	var tid: String = String(p["tile_id"])
	var tdef: Dictionary = p["def"]
	var gx: int = int(p["gx"])
	var gy: int = int(p["gy"])
	var rot: int = int(p["rot"])
	var mh_map: Dictionary = {}
	for m_v: Variant in tdef.get("manholes", []):
		var m_zid: String = String((m_v as Dictionary).get("zone_id", ""))
		mh_map[m_zid] = int(mh_map.get(m_zid, 0)) + 1

	for z_v: Variant in tdef.get("zones", []):
		var z: Dictionary = z_v
		var lid: String = String(z.get("id", ""))
		var rid: String = "%s:%s" % [tid, lid]
		var ztype: int = CoreState.ZoneType.BUILDING if String(z.get("type", "street")) == "building" else CoreState.ZoneType.STREET
		var redges: Array[String] = []
		for ev: Variant in z.get("tile_edges", []):
			redges.append(_rot_dir(String(ev), rot))
		var mh: int = int(mh_map.get(lid, 0))
		if mh == 0 and bool(z.get("has_manhole", false)):
			mh = 1
		var c: Array = z.get("center_norm", [0.5, 0.5])
		raw[rid] = {
			"tile_id": tid, "zone_type": ztype, "rot_edges": redges, "manholes": mh,
			"searchable": bool(z.get("searchable", ztype == CoreState.ZoneType.BUILDING)),
			"bbox": _rot_bbox(z.get("bbox_norm", [0.0, 0.0, 1.0, 1.0]), rot, gx, gy),
			"center": _rot_pt(Vector2(float(c[0]), float(c[1])), rot) + Vector2(gx, gy),
		}
		p["raw_ids"].append(rid)

	for op_v: Variant in tdef.get("tile_edge_openings", []):
		var op: Dictionary = op_v
		var pos: Array = op.get("pos_norm", [0.5, 0.5])
		p["openings"].append({
			"raw_id": "%s:%s" % [tid, String(op.get("zone_id", ""))],
			"edge": _rot_dir(String(op.get("edge", "")), rot),
			"pos": _rot_pt(Vector2(float(pos[0]), float(pos[1])), rot) + Vector2(gx, gy),
		})


static func _stitch_seams(placed_list: Array[Dictionary], by_grid: Dictionary, raw: Dictionary, uf: Dictionary, cross_links: Array[Dictionary]) -> void:
	var specs: Array[Array] = [[1, 0, "E", "W", true], [0, 1, "S", "N", false]]
	for pa: Dictionary in placed_list:
		for sp: Array in specs:
			var nb_key: Vector2i = Vector2i(int(pa["gx"]) + int(sp[0]), int(pa["gy"]) + int(sp[1]))
			if not by_grid.has(nb_key):
				continue
			var pb: Dictionary = by_grid[nb_key]
			var ea: String = String(sp[2])
			var eb: String = String(sp[3])
			var use_y: bool = bool(sp[4])
			for ra: String in pa["raw_ids"]:
				var za: Dictionary = raw[ra]
				if int(za["zone_type"]) != CoreState.ZoneType.STREET or not (ea in za["rot_edges"]):
					continue
				for rb: String in pb["raw_ids"]:
					var zb: Dictionary = raw[rb]
					if int(zb["zone_type"]) == CoreState.ZoneType.STREET and (eb in zb["rot_edges"]) and _overlap(za["bbox"], zb["bbox"], use_y):
						_uf_union(uf, ra, rb)
			for oa: Dictionary in pa["openings"]:
				if String(oa["edge"]) != ea or int(raw[String(oa["raw_id"])]["zone_type"]) != CoreState.ZoneType.BUILDING:
					continue
				for ob: Dictionary in pb["openings"]:
					if String(ob["edge"]) == eb and int(raw[String(ob["raw_id"])]["zone_type"]) == CoreState.ZoneType.BUILDING:
						if (oa["pos"] as Vector2).distance_to(ob["pos"] as Vector2) <= OPEN_EPS:
							cross_links.append({"a": oa["raw_id"], "b": ob["raw_id"], "dir": ea})


static func _materialize_zones(state: CoreState.GameState, raw: Dictionary, uf: Dictionary) -> void:
	var groups: Dictionary = {}
	for rid_v: Variant in raw.keys():
		var rid: String = String(rid_v)
		var root: String = _uf_find(uf, rid)
		if not groups.has(root):
			groups[root] = []
		groups[root].append(rid)

	for r_v: Variant in groups.keys():
		var members: Array = groups[r_v]
		members.sort()
		var cid: String = String(members[0])
		var zstate: CoreState.ZoneState = CoreState.ZoneState.new(cid, int(raw[cid]["zone_type"]))
		var tset: Dictionary = {}
		var box: Rect2 = raw[cid]["bbox"]
		for m_v: Variant in members:
			var rid: String = String(m_v)
			var rz: Dictionary = raw[rid]
			state.zone_aliases[rid] = cid
			tset[String(rz["tile_id"])] = true
			box = box.merge(rz["bbox"])
			zstate.manhole_count += int(rz["manholes"])
			zstate.is_searchable = zstate.is_searchable or bool(rz["searchable"])
		for tk_v: Variant in tset.keys():
			zstate.tile_ids.append(String(tk_v))
		zstate.tile_ids.sort()
		zstate.world_bbox = box
		zstate.world_center = box.get_center()
		state.zones[cid] = zstate


static func _wire_edges(state: CoreState.GameState, placed_list: Array[Dictionary], raw: Dictionary, cross_links: Array[Dictionary], mission_cfg: Dictionary) -> void:
	for p: Dictionary in placed_list:
		var tid: String = String(p["tile_id"])
		for c_v: Variant in (p["def"] as Dictionary).get("internal_connections", []):
			var c: Dictionary = c_v
			var ra: String = "%s:%s" % [tid, String(c.get("from", ""))]
			var rb: String = "%s:%s" % [tid, String(c.get("to", ""))]
			if not raw.has(ra) or not raw.has(rb):
				continue
			var ca: String = state.resolve_zone_id(ra)
			var cb: String = state.resolve_zone_id(rb)
			if ca != cb:
				var lt: int = CoreState.LinkType.INTERIOR_OPENING if String(c.get("type", "")) == "fixed_opening" else CoreState.LinkType.STREET_CROSSING
				_add_bi_edge(state, ca, cb, _dir_between(raw[ra]["center"], raw[rb]["center"]), lt, "", false)

	for lk: Dictionary in cross_links:
		var ca: String = state.resolve_zone_id(String(lk["a"]))
		var cb: String = state.resolve_zone_id(String(lk["b"]))
		if ca != cb:
			_add_bi_edge(state, ca, cb, String(lk["dir"]), CoreState.LinkType.INTERIOR_OPENING, "", false)

	for d_v: Variant in mission_cfg.get("doors", []):
		var d: Dictionary = d_v
		var bt: String = String(d.get("tile_id", ""))
		var ra: String = "%s:%s" % [String(d.get("from_tile_id", bt)), String(d.get("from_zone", ""))]
		var rb: String = "%s:%s" % [String(d.get("to_tile_id", bt)), String(d.get("to_zone", ""))]
		if not raw.has(ra) or not raw.has(rb):
			continue
		var ca: String = state.resolve_zone_id(ra)
		var cb: String = state.resolve_zone_id(rb)
		var did: String = String(d.get("id", ""))
		var st: int = CoreState.DoorStatus.OPEN if String(d.get("state", "closed")) == "open" else CoreState.DoorStatus.LOCKED
		var ds: CoreState.DoorState = CoreState.DoorState.new(did, ca, cb, st)
		ds.color = String(d.get("color", "standard"))
		ds.unlock_condition = String(d.get("requires_objective", ""))
		ds.linked_door_id = String(d.get("linked_door_id", ""))
		ds.smashed_door = bool(d.get("smashed_door", false))
		state.doors[did] = ds
		_add_bi_edge(state, ca, cb, _dir_between(raw[ra]["center"], raw[rb]["center"]), CoreState.LinkType.DOOR, did, true)

	for zid_v: Variant in state.zones.keys():
		(state.zones[String(zid_v)] as CoreState.ZoneState).edges.sort_custom(_cmp_edge)


static func _build_compartments(state: CoreState.GameState, mission_cfg: Dictionary) -> void:
	var starts: Dictionary = {}
	var ps: Variant = mission_cfg.get("player_start", null)
	if typeof(ps) == TYPE_DICTIONARY and not (ps as Dictionary).is_empty():
		var psd: Dictionary = ps
		starts[state.resolve_zone_id("%s:%s" % [String(psd.get("tile_id", "")), String(psd.get("zone_id", ""))])] = true
	for ps2_v: Variant in mission_cfg.get("player_starts", []):
		var psd2: Dictionary = ps2_v
		starts[state.resolve_zone_id("%s:%s" % [String(psd2.get("tile_id", "")), String(psd2.get("zone_id", ""))])] = true

	var b_zids: Array[String] = []
	for zid_v: Variant in state.zones.keys():
		var zid: String = String(zid_v)
		if (state.zones[zid] as CoreState.ZoneState).zone_type == CoreState.ZoneType.BUILDING:
			b_zids.append(zid)
	b_zids.sort()

	var vis: Dictionary = {}
	for seed_id: String in b_zids:
		if vis.has(seed_id):
			continue
		var comp_z: Array[String] = []
		var q: Array[String] = [seed_id]
		vis[seed_id] = true
		var opened: bool = false
		var head: int = 0
		while head < q.size():
			var cur: String = q[head]
			head += 1
			comp_z.append(cur)
			if starts.has(cur):
				opened = true
			for e: CoreState.ZoneEdge in (state.zones[cur] as CoreState.ZoneState).edges:
				if e.link_type == CoreState.LinkType.INTERIOR_OPENING and not vis.has(e.target_zone_id):
					var nz: CoreState.ZoneState = state.zones.get(e.target_zone_id, null)
					if nz != null and nz.zone_type == CoreState.ZoneType.BUILDING:
						vis[e.target_zone_id] = true
						q.append(e.target_zone_id)
		comp_z.sort()
		var bid: String = "bldg_%s" % comp_z[0]
		var bc: CoreState.BuildingCompartment = CoreState.BuildingCompartment.new(bid, opened)
		bc.zone_ids = comp_z
		state.buildings[bid] = bc
		for z_id: String in comp_z:
			(state.zones[z_id] as CoreState.ZoneState).building_id = bid


static func _add_bi_edge(state: CoreState.GameState, a: String, b: String, dir_ab: String, lt: int, did: String, replace: bool) -> void:
	var za: CoreState.ZoneState = state.zones[a]
	var zb: CoreState.ZoneState = state.zones[b]
	if replace:
		za.edges = za.edges.filter(func(e: CoreState.ZoneEdge) -> bool: return e.target_zone_id != b)
		zb.edges = zb.edges.filter(func(e: CoreState.ZoneEdge) -> bool: return e.target_zone_id != a)
	_push_edge(za, dir_ab, b, lt, did)
	_push_edge(zb, String(OPP_DIR[dir_ab]), a, lt, did)


static func _push_edge(z: CoreState.ZoneState, dir: String, target: String, lt: int, did: String) -> void:
	for e: CoreState.ZoneEdge in z.edges:
		if e.target_zone_id == target and e.direction == dir and e.link_type == lt and e.door_id == did:
			return
	z.edges.append(CoreState.ZoneEdge.new(dir, target, lt, did))


static func _cmp_edge(a: CoreState.ZoneEdge, b: CoreState.ZoneEdge) -> bool:
	var oa: int = int(DIR_ORDER.get(a.direction, 99))
	var ob: int = int(DIR_ORDER.get(b.direction, 99))
	return oa < ob if oa != ob else a.target_zone_id < b.target_zone_id

static func _min_pos(cur: int, cand: int) -> int:
	return cur if cand < 0 else (cand if cur < 0 or cand < cur else cur)

static func _rot_dir(dir: String, rot: int) -> String:
	var i: int = DIRS.find(dir)
	return DIRS[(i + rot) % 4] if i >= 0 else dir

static func _rot_pt(p: Vector2, rot: int) -> Vector2:
	if rot == 1: return Vector2(1.0 - p.y, p.x)
	if rot == 2: return Vector2(1.0 - p.x, 1.0 - p.y)
	if rot == 3: return Vector2(p.y, 1.0 - p.x)
	return p

static func _rot_bbox(arr: Array, rot: int, gx: int, gy: int) -> Rect2:
	var p1: Vector2 = _rot_pt(Vector2(float(arr[0]), float(arr[1])), rot) + Vector2(gx, gy)
	var p2: Vector2 = _rot_pt(Vector2(float(arr[2]), float(arr[3])), rot) + Vector2(gx, gy)
	var lo: Vector2 = Vector2(minf(p1.x, p2.x), minf(p1.y, p2.y))
	return Rect2(lo, Vector2(maxf(p1.x, p2.x), maxf(p1.y, p2.y)) - lo)

static func _overlap(ra: Rect2, rb: Rect2, use_y: bool) -> bool:
	return (minf(ra.end.y, rb.end.y) - maxf(ra.position.y, rb.position.y) > SEAM_EPS) if use_y else (minf(ra.end.x, rb.end.x) - maxf(ra.position.x, rb.position.x) > SEAM_EPS)

static func _dir_between(a: Vector2, b: Vector2) -> String:
	var d: Vector2 = b - a
	return ("E" if d.x >= 0.0 else "W") if absf(d.x) >= absf(d.y) else ("S" if d.y >= 0.0 else "N")

static func _uf_find(uf: Dictionary, x: String) -> String:
	var r: String = x
	while String(uf[r]) != r:
		r = String(uf[r])
	while String(uf[x]) != r:
		var nxt: String = String(uf[x])
		uf[x] = r
		x = nxt
	return r

static func _uf_union(uf: Dictionary, a: String, b: String) -> void:
	var ra: String = _uf_find(uf, a)
	var rb: String = _uf_find(uf, b)
	if ra != rb:
		uf[rb if ra < rb else ra] = ra if ra < rb else rb
