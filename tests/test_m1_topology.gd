extends SceneTree

## Headless black-box test suite for Milestone 1 (M1-T01 through M1-T07).
## Run: godot --headless --path . --script res://tests/test_m1_topology.gd

var passed: int = 0
var failed: int = 0
var loader: DataLoader = null


func _initialize() -> void:
	loader = DataLoader.new("res://data")
	var tests: Array[String] = [
		"test_m1_t01_json_load_and_validation",
		"test_m1_t02_m00_seam_merge_and_building_isolation",
		"test_m1_t03_building_compartments_and_interior_doors",
		"test_m1_t04_los_and_multi_door_streets",
		"test_m1_t05_walk_and_drive_topology",
		"test_m1_t06_zombie_two_layer_bfs_and_tie_breaker",
		"test_m1_t07_manhole_count_single_and_double",
	]
	for t: String in tests:
		var before_fail: int = failed
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error)" % t)
		var status: String = "PASS" if failed == before_fail else "FAIL"
		print("[%s] %s" % [status, t])

	print("M1 Test Summary: %d assertions passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func assert_true(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected true, got false" % label)


func assert_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, str(expected), str(actual)])


func test_m1_t01_json_load_and_validation() -> bool:
	var ok: bool = loader.load_all("00")
	var report: Dictionary = loader.validate()
	assert_true(ok, "M1-T01: load_all('00') succeeds")
	assert_true(bool(report["ok"]), "M1-T01: validate() ok")
	assert_eq(int(report["stats"]["equipment_physical_total"]), 62, "M1-T01: 62 physical equipment cards")
	assert_eq(int(report["stats"]["spawn_card_count"]), 42, "M1-T01: 42 zombie spawn cards")

	var fire_axe: Dictionary = loader.get_equipment_def("fire_axe")
	assert_eq(bool(fire_axe.get("open_door_noisy", false)), true, "M1-T01: fire_axe.open_door_noisy == true (ADJ-27)")
	assert_eq(int(fire_axe.get("starting_pool_count", 0)), 1, "M1-T01: fire_axe starting_pool_count == 1")
	assert_eq(int(loader.get_equipment_def("crowbar").get("starting_pool_count", 0)), 1, "M1-T01: crowbar starting_pool_count == 1")
	assert_eq(int(loader.get_equipment_def("pistol").get("starting_pool_count", 0)), 1, "M1-T01: pistol starting_pool_count == 1")
	assert_eq(int(loader.get_equipment_def("pan").get("starting_pool_count", 0)), 3, "M1-T01: pan starting_pool_count == 3")

	var sniper: Dictionary = loader.get_equipment_def("sniper_rifle")
	assert_eq(bool(sniper.get("virtual", false)), true, "M1-T01: sniper_rifle virtual def exists (ADJ-31)")
	assert_eq(bool(sniper.get("free_target_selection", false)), true, "M1-T01: sniper_rifle free_target_selection == true")
	return true


func test_m1_t02_m00_seam_merge_and_building_isolation() -> bool:
	var m00: Dictionary = loader.get_mission_def("00")
	var state: CoreState.GameState = Topology.build_board(m00, loader.tiles_by_id)

	var left_seam: String = state.resolve_zone_id("2B:street_ne")
	var mid_seam: String = state.resolve_zone_id("2B:street_n")
	var right_seam: String = state.resolve_zone_id("2B:street_nw")

	assert_eq(left_seam, state.resolve_zone_id("1B:street_nw"), "M1-T02: 2B:street_ne merges with 1B:street_nw")
	assert_eq(mid_seam, state.resolve_zone_id("1B:street_n"), "M1-T02: 2B:street_n merges with 1B:street_n")
	assert_eq(right_seam, state.resolve_zone_id("1B:street_ne"), "M1-T02: 2B:street_nw merges with 1B:street_ne")
	assert_eq(state.zones.size(), 14, "M1-T02: 17 raw zones minus 3 merged street seams = 14 logical zones")

	for seam_id: String in [left_seam, mid_seam, right_seam]:
		var z: CoreState.ZoneState = state.zones[seam_id]
		assert_eq(z.tile_ids, ["1B", "2B"], "M1-T02: merged seam %s has tile_ids ['1B', '2B']" % seam_id)

	var bldg_count: int = 0
	for zid_v: Variant in state.zones.keys():
		var z: CoreState.ZoneState = state.zones[String(zid_v)]
		if z.zone_type == CoreState.ZoneType.BUILDING:
			bldg_count += 1
			assert_eq(z.tile_ids.size(), 1, "M1-T02: building zone %s never merges across tiles" % z.zone_id)
	assert_eq(bldg_count, 7, "M1-T02: 4 rooms in 2B + 3 rooms in 1B = 7 distinct building zones")
	return true


func test_m1_t03_building_compartments_and_interior_doors() -> bool:
	var m00: Dictionary = loader.get_mission_def("00")
	var state: CoreState.GameState = Topology.build_board(m00, loader.tiles_by_id)
	assert_eq(state.buildings.size(), 2, "M1-T03: M00 has 2 building compartments")

	var start_room: CoreState.ZoneState = state.zones[state.resolve_zone_id("1B:room_2")]
	var start_comp: CoreState.BuildingCompartment = state.buildings[start_room.building_id]
	assert_eq(start_comp.has_been_opened, true, "M1-T03: starting compartment has_been_opened == true (ADJ-17)")
	assert_eq(start_comp.zone_ids.size(), 3, "M1-T03: 1B compartment contains 3 rooms")

	var other_room: CoreState.ZoneState = state.zones[state.resolve_zone_id("2B:room_2")]
	var other_comp: CoreState.BuildingCompartment = state.buildings[other_room.building_id]
	assert_eq(other_comp.has_been_opened, false, "M1-T03: non-starting compartment has_been_opened == false")
	assert_eq(other_comp.zone_ids.size(), 4, "M1-T03: 2B compartment contains 4 rooms")

	# ADJ-07: interior DOOR splits a building into independent compartments
	var split_m: Dictionary = m00.duplicate(true)
	split_m["doors"].append({"id": "int_d1", "tile_id": "2B", "from_zone": "room_1", "to_zone": "room_2", "state": "closed"})
	split_m["doors"].append({"id": "int_d2", "tile_id": "2B", "from_zone": "room_3", "to_zone": "room_4", "state": "closed"})
	var split_state: CoreState.GameState = Topology.build_board(split_m, loader.tiles_by_id)
	var c_left: String = (split_state.zones[split_state.resolve_zone_id("2B:room_1")] as CoreState.ZoneState).building_id
	var c_right: String = (split_state.zones[split_state.resolve_zone_id("2B:room_2")] as CoreState.ZoneState).building_id
	assert_true(c_left != c_right, "M1-T03: interior DOOR cuts Building Compartment (ADJ-07)")
	assert_eq((split_state.buildings[c_left] as CoreState.BuildingCompartment).zone_ids.size(), 2, "M1-T03: left split has 2 rooms")
	assert_eq((split_state.buildings[c_right] as CoreState.BuildingCompartment).zone_ids.size(), 2, "M1-T03: right split has 2 rooms")

	# ADJ-05 & ADJ-17: M06 has two open smashed doors; 7B:room_1 is player_start (opened=true), 5D:room_1 has no player_start (opened=false)
	var m06: Dictionary = loader.load_mission("06")
	var s06: CoreState.GameState = Topology.build_board(m06, loader.tiles_by_id)
	var m06_start_room: CoreState.ZoneState = s06.zones[s06.resolve_zone_id("7B:room_1")]
	assert_eq((s06.buildings[m06_start_room.building_id] as CoreState.BuildingCompartment).has_been_opened, true, "M1-T03: M06 7B player_start smashed door starts opened (ADJ-17)")
	var m06_smashed_room: CoreState.ZoneState = s06.zones[s06.resolve_zone_id("5D:room_1")]
	assert_eq((s06.buildings[m06_smashed_room.building_id] as CoreState.BuildingCompartment).has_been_opened, false, "M1-T03: M06 5D smashed door compartment starts unopened (ADJ-05)")
	return true


func test_m1_t04_los_and_multi_door_streets() -> bool:
	var m00: Dictionary = loader.get_mission_def("00")
	var state: CoreState.GameState = Topology.build_board(m00, loader.tiles_by_id)

	# Same zone = distance 0
	var same: Dictionary = Topology.check_los(state, "1B:street_nw", "1B:street_nw")
	assert_eq(same["visible"], true, "M1-T04: same zone visible")
	assert_eq(same["distance"], 0, "M1-T04: same zone distance 0")

	# Straight-line street penetration across seam (1B:street_nw -> 1B:street_n -> 1B:street_ne)
	var line: Dictionary = Topology.check_los(state, "1B:street_nw", "1B:street_ne")
	assert_eq(line["visible"], true, "M1-T04: street straight line visible")
	assert_eq(line["distance"], 2, "M1-T04: street straight line distance == 2")

	# Diagonal blocked (1B:street_nw -> 1B:street_e is diagonal/around corner)
	var diag: Dictionary = Topology.check_los(state, "1B:street_nw", "1B:street_e")
	assert_eq(diag["visible"], false, "M1-T04: diagonal/corner street not visible")

	# Street into building: blocked when LOCKED, visible at 1 room when OPEN, never 2 rooms deep
	var locked_in: Dictionary = Topology.check_los(state, "2B:street_n", "2B:room_2")
	assert_eq(locked_in["visible"], false, "M1-T04: locked door blocks LOS into building")
	(state.doors["door_00_01"] as CoreState.DoorState).state = CoreState.DoorStatus.OPEN
	var open_in: Dictionary = Topology.check_los(state, "2B:street_n", "2B:room_2")
	assert_eq(open_in["visible"], true, "M1-T04: open door grants LOS 1 room into building")
	assert_eq(open_in["distance"], 1, "M1-T04: street to adjacent open room distance == 1")
	var deep_in: Dictionary = Topology.check_los(state, "2B:street_n", "2B:room_4")
	assert_eq(deep_in["visible"], false, "M1-T04: street LOS stops at 1 indoor zone")

	# ADJ-06: Multi-open-door room extends LOS along BOTH orthogonal streets simultaneously
	var syn: CoreState.GameState = _build_multi_door_los_state()
	var north2: Dictionary = Topology.check_los(syn, "room_hub", "st_n2")
	var east2: Dictionary = Topology.check_los(syn, "room_hub", "st_e2")
	var adj_room: Dictionary = Topology.check_los(syn, "room_hub", "room_adj")
	var far_room: Dictionary = Topology.check_los(syn, "room_hub", "room_far")
	var off_axis: Dictionary = Topology.check_los(syn, "room_hub", "st_ne_corner")
	assert_eq(north2["visible"], true, "M1-T04: ADJ-06 multi-door room sees down North street")
	assert_eq(north2["distance"], 2, "M1-T04: ADJ-06 North street distance == 2")
	assert_eq(east2["visible"], true, "M1-T04: ADJ-06 multi-door room sees down East street")
	assert_eq(east2["distance"], 2, "M1-T04: ADJ-06 East street distance == 2")
	assert_eq(adj_room["visible"], true, "M1-T04: indoor sees adjacent room at distance 1")
	assert_eq(far_room["visible"], false, "M1-T04: indoor cannot see 2 rooms deep")
	assert_eq(off_axis["visible"], false, "M1-T04: indoor cannot see off-axis diagonal street")
	return true


func test_m1_t05_walk_and_drive_topology() -> bool:
	var m00: Dictionary = loader.get_mission_def("00")
	var state: CoreState.GameState = Topology.build_board(m00, loader.tiles_by_id)

	assert_eq(Topology.can_walk(state, "1B:street_nw", "1B:street_n"), true, "M1-T05: walk across street crossing")
	assert_eq(Topology.can_walk(state, "1B:room_1", "1B:room_2"), true, "M1-T05: walk across interior opening")
	assert_eq(Topology.can_walk(state, "2B:street_n", "2B:room_2"), false, "M1-T05: cannot walk through locked door")
	assert_eq(Topology.can_walk(state, "1B:street_n", "1B:room_1"), false, "M1-T05: cannot walk through solid wall")
	assert_eq(Topology.can_walk(state, "1B:street_nw", "1B:street_e"), false, "M1-T05: cannot walk diagonally")

	(state.doors["door_00_01"] as CoreState.DoorState).state = CoreState.DoorStatus.OPEN
	assert_eq(Topology.can_walk(state, "2B:street_n", "2B:room_2"), true, "M1-T05: walk through open door")

	assert_eq(Topology.can_drive(state, "1B:street_nw", "1B:street_n"), true, "M1-T05: drive between adjacent streets")
	assert_eq(Topology.can_drive(state, "2B:street_n", "2B:room_2"), false, "M1-T05: cannot drive into building even via open door")
	assert_eq(Topology.can_drive(state, "1B:room_1", "1B:room_2"), false, "M1-T05: cannot drive indoors")
	return true


func test_m1_t06_zombie_two_layer_bfs_and_tie_breaker() -> bool:
	var m00: Dictionary = loader.get_mission_def("00")
	var state: CoreState.GameState = Topology.build_board(m00, loader.tiles_by_id)

	# Locked doors: zombie at 1B:street_nw heading to 2B:room_2 walks toward locked door at 2B:street_n
	var step_toward: Array[String] = Topology.get_zombie_next_steps(state, "1B:street_nw", ["2B:room_2"])
	assert_eq(step_toward, [state.resolve_zone_id("2B:street_n")], "M1-T06: fallback BFS moves toward locked door")

	# At 2B:street_n right in front of locked door_00_01: stops in front of door
	var step_blocked: Array[String] = Topology.get_zombie_next_steps(state, "2B:street_n", ["2B:room_2"])
	assert_eq(step_blocked, [], "M1-T06: stops in front of LOCKED door")

	# Open door_00_01: now enters 2B:room_2 directly
	(state.doors["door_00_01"] as CoreState.DoorState).state = CoreState.DoorStatus.OPEN
	var step_open: Array[String] = Topology.get_zombie_next_steps(state, "2B:street_n", ["2B:room_2"])
	assert_eq(step_open, [state.resolve_zone_id("2B:room_2")], "M1-T06: enters room once door is OPEN")

	# SYSTEM_TIE_BREAKER: 4 equidistant branches (N, E, S, W) returned in strict N -> E -> S -> W order
	var tie_state: CoreState.GameState = _build_tie_breaker_state()
	var branches: Array[String] = Topology.get_zombie_next_steps(tie_state, "center", ["goal"])
	assert_eq(branches, ["z_north", "z_east", "z_south", "z_west"], "M1-T06: SYSTEM_TIE_BREAKER N -> E -> S -> W (ADJ-15)")
	return true


func test_m1_t07_manhole_count_single_and_double() -> bool:
	var m00: Dictionary = loader.get_mission_def("00")
	var state: CoreState.GameState = Topology.build_board(m00, loader.tiles_by_id)
	assert_eq((state.zones[state.resolve_zone_id("2B:street_e")] as CoreState.ZoneState).manhole_count, 1, "M1-T07: single manhole == 1")
	assert_eq((state.zones[state.resolve_zone_id("1B:street_n")] as CoreState.ZoneState).manhole_count, 1, "M1-T07: merged seam with 1 manhole == 1")
	assert_eq((state.zones[state.resolve_zone_id("2B:street_se")] as CoreState.ZoneState).manhole_count, 0, "M1-T07: no manhole == 0")

	# Synthetic dual-manhole zone using real tiles 1C (ROT 180) + 1B (ROT 0) where street_n manholes merge
	var dual_cfg: Dictionary = {
		"mission_id": "syn_dual_mh",
		"layout": [
			{"tile_id": "1C", "grid_pos": [0, 0], "rotation_deg": 180},
			{"tile_id": "1B", "grid_pos": [0, 1], "rotation_deg": 0},
		],
		"doors": [],
	}
	var dual_state: CoreState.GameState = Topology.build_board(dual_cfg, loader.tiles_by_id)
	var merged_mh_id: String = dual_state.resolve_zone_id("1B:street_n")
	assert_eq(merged_mh_id, dual_state.resolve_zone_id("1C:street_n"), "M1-T07: 1C:street_n and 1B:street_n merge")
	var mh_zone: CoreState.ZoneState = dual_state.zones[merged_mh_id]
	assert_eq(mh_zone.manhole_count, 2, "M1-T07: dual-manhole merged zone has manhole_count == 2 (ADJ-34)")
	return true


func _build_multi_door_los_state() -> CoreState.GameState:
	var s: CoreState.GameState = CoreState.GameState.new()
	for zid: String in ["room_hub", "room_adj", "room_far"]:
		s.zones[zid] = CoreState.ZoneState.new(zid, CoreState.ZoneType.BUILDING)
	for zid: String in ["st_n1", "st_n2", "st_e1", "st_e2", "st_ne_corner"]:
		s.zones[zid] = CoreState.ZoneState.new(zid, CoreState.ZoneType.STREET)
	s.doors["d_n"] = CoreState.DoorState.new("d_n", "room_hub", "st_n1", CoreState.DoorStatus.OPEN)
	s.doors["d_e"] = CoreState.DoorState.new("d_e", "room_hub", "st_e1", CoreState.DoorStatus.OPEN)
	_link(s, "room_hub", "st_n1", "N", CoreState.LinkType.DOOR, "d_n")
	_link(s, "st_n1", "st_n2", "N", CoreState.LinkType.STREET_CROSSING, "")
	_link(s, "st_n1", "st_ne_corner", "E", CoreState.LinkType.STREET_CROSSING, "")
	_link(s, "room_hub", "st_e1", "E", CoreState.LinkType.DOOR, "d_e")
	_link(s, "st_e1", "st_e2", "E", CoreState.LinkType.STREET_CROSSING, "")
	_link(s, "room_hub", "room_adj", "W", CoreState.LinkType.INTERIOR_OPENING, "")
	_link(s, "room_adj", "room_far", "W", CoreState.LinkType.INTERIOR_OPENING, "")
	return s


func _build_tie_breaker_state() -> CoreState.GameState:
	var s: CoreState.GameState = CoreState.GameState.new()
	for zid: String in ["center", "z_north", "z_east", "z_south", "z_west", "goal"]:
		s.zones[zid] = CoreState.ZoneState.new(zid, CoreState.ZoneType.STREET)
	# Deliberately add in reverse order (W, S, E, N) to prove SYSTEM_TIE_BREAKER sorting
	_link(s, "center", "z_west", "W", CoreState.LinkType.STREET_CROSSING, "")
	_link(s, "center", "z_south", "S", CoreState.LinkType.STREET_CROSSING, "")
	_link(s, "center", "z_east", "E", CoreState.LinkType.STREET_CROSSING, "")
	_link(s, "center", "z_north", "N", CoreState.LinkType.STREET_CROSSING, "")
	for nb: String in ["z_west", "z_south", "z_east", "z_north"]:
		_link(s, nb, "goal", "N", CoreState.LinkType.STREET_CROSSING, "")
	return s


func _link(s: CoreState.GameState, a: String, b: String, dir_ab: String, ltype: int, door_id: String) -> void:
	var opp: Dictionary = {"N": "S", "E": "W", "S": "N", "W": "E"}
	(s.zones[a] as CoreState.ZoneState).edges.append(CoreState.ZoneEdge.new(dir_ab, b, ltype, door_id))
	(s.zones[b] as CoreState.ZoneState).edges.append(CoreState.ZoneEdge.new(String(opp[dir_ab]), a, ltype, door_id))
