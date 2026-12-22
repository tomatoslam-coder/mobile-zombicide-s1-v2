class_name CoreState
extends RefCounted

## Pure SSOT data structures and PendingPrompt definitions for Mobile Zombicide S1 v2.
## Zero business logic and zero UI/SceneTree dependencies (SPEC_LOCK §3).

enum Phase {
	SETUP,
	PLAYERS_PHASE,
	ZOMBIES_ACTIVATION_STEP1,
	ZOMBIES_ACTIVATION_RUNNERS_STEP2,
	ZOMBIES_SPAWN,
	END_PHASE,
	GAME_OVER,
}

enum DangerLevel {
	BLUE,
	YELLOW,
	ORANGE,
	RED,
}

enum SurvivorStatus {
	ALIVE,
	ELIMINATED,
	EXITED_BOARD,
}

enum CarSeat {
	NONE,
	DRIVER,
	PASSENGER_1,
	PASSENGER_2,
	PASSENGER_3,
}

enum ZoneType {
	STREET,
	BUILDING,
}

enum LinkType {
	STREET_CROSSING,
	INTERIOR_OPENING,
	DOOR,
}

enum DoorStatus {
	LOCKED,
	OPEN,
}

enum GameResult {
	IN_PROGRESS,
	VICTORY,
	DEFEAT,
}


class ZoneEdge extends RefCounted:
	var direction: String = ""
	var target_zone_id: String = ""
	var link_type: int = LinkType.STREET_CROSSING
	var door_id: String = ""

	func _init(p_dir: String = "", p_target: String = "", p_link: int = LinkType.STREET_CROSSING, p_door: String = "") -> void:
		direction = p_dir
		target_zone_id = p_target
		link_type = p_link
		door_id = p_door


class ZoneState extends RefCounted:
	var zone_id: String = ""
	var tile_ids: Array[String] = []
	var zone_type: int = ZoneType.STREET
	var building_id: String = ""
	var edges: Array[ZoneEdge] = []
	var manhole_count: int = 0
	var is_searchable: bool = false
	var tags: Array[String] = []
	var world_bbox: Rect2 = Rect2()
	var world_center: Vector2 = Vector2.ZERO

	func _init(p_id: String = "", p_type: int = ZoneType.STREET) -> void:
		zone_id = p_id
		zone_type = p_type


class BuildingCompartment extends RefCounted:
	var building_id: String = ""
	var zone_ids: Array[String] = []
	var has_been_opened: bool = false

	func _init(p_id: String = "", p_opened: bool = false) -> void:
		building_id = p_id
		has_been_opened = p_opened


class DoorState extends RefCounted:
	var door_id: String = ""
	var zone_a: String = ""
	var zone_b: String = ""
	var state: int = DoorStatus.LOCKED
	var color: String = "standard"
	var unlock_condition: String = ""
	var linked_door_id: String = ""
	var smashed_door: bool = false

	func _init(p_id: String = "", p_a: String = "", p_b: String = "", p_state: int = DoorStatus.LOCKED) -> void:
		door_id = p_id
		zone_a = p_a
		zone_b = p_b
		state = p_state


class EquipmentInstance extends RefCounted:
	var instance_id: String = ""
	var card_id: String = ""
	var is_loaded: bool = true
	var is_combined_sniper: bool = false

	func _init(p_instance_id: String = "", p_card_id: String = "", p_loaded: bool = true) -> void:
		instance_id = p_instance_id
		card_id = p_card_id
		is_loaded = p_loaded


class SurvivorState extends RefCounted:
	var survivor_id: String = ""
	var owner_player_id: String = ""
	var status: int = SurvivorStatus.ALIVE
	var zone_id: String = ""
	var car_id: String = ""
	var car_seat: int = CarSeat.NONE
	var xp: int = 0
	var unlocked_skills: Array[String] = []
	var wounds: int = 0
	var hand_slots: Array[EquipmentInstance] = [null, null]
	var reserve_slots: Array[EquipmentInstance] = [null, null, null]
	var activated_this_turn: bool = false
	var ap_remaining: int = 3
	var free_actions_remaining: Dictionary = {}
	var born_leader_pending_action: int = 0
	var has_searched_this_turn: bool = false
	var killed_zombie_this_turn: bool = false
	var once_per_turn_skills_used: Dictionary = {}
	var tough_used_this_zombies_phase: bool = false
	var ninja_silent_active: bool = false

	func _init(p_id: String = "", p_owner: String = "") -> void:
		survivor_id = p_id
		owner_player_id = p_owner


class ZombieState extends RefCounted:
	var zombie_id: String = ""
	var zombie_type: String = ""
	var zone_id: String = ""
	var has_attacked_this_step: bool = false

	func _init(p_id: String = "", p_type: String = "", p_zone: String = "") -> void:
		zombie_id = p_id
		zombie_type = p_type
		zone_id = p_zone


class CarState extends RefCounted:
	var car_id: String = ""
	var car_type: String = ""
	var zone_id: String = ""
	var is_drivable: bool = false
	var seats: Array[String] = ["", "", "", ""]
	var pimpmobile_searched: bool = false
	var stored_supplies: Array[EquipmentInstance] = []
	var exited_board: bool = false

	func _init(p_id: String = "", p_type: String = "", p_zone: String = "", p_drivable: bool = false) -> void:
		car_id = p_id
		car_type = p_type
		zone_id = p_zone
		is_drivable = p_drivable


class SpawnZoneState extends RefCounted:
	var spawn_id: String = ""
	var zone_id: String = ""
	var color: String = "red"
	var is_active: bool = true

	func _init(p_id: String = "", p_zone: String = "", p_color: String = "red", p_active: bool = true) -> void:
		spawn_id = p_id
		zone_id = p_zone
		color = p_color
		is_active = p_active


class ObjectiveState extends RefCounted:
	var objective_id: String = ""
	var zone_id: String = ""
	var taken: bool = false
	var color_or_role: String = "red"
	var xp_reward: int = 5

	func _init(p_id: String = "", p_zone: String = "", p_color: String = "red", p_xp: int = 5) -> void:
		objective_id = p_id
		zone_id = p_zone
		color_or_role = p_color
		xp_reward = p_xp


class InterruptEvent extends RefCounted:
	var event_type: String = ""
	var zombie_type: String = ""
	var source: String = ""
	var payload: Dictionary = {}

	func _init(p_type: String = "", p_zombie_type: String = "", p_source: String = "", p_payload: Dictionary = {}) -> void:
		event_type = p_type
		zombie_type = p_zombie_type
		source = p_source
		payload = p_payload


class PendingPrompt extends RefCounted:
	var prompt_id: String = ""
	var prompt_type: String = ""
	var actor_id: String = ""
	var options: Array = []
	var payload: Dictionary = {}

	func _init(p_id: String = "", p_type: String = "", p_actor: String = "", p_options: Array = [], p_payload: Dictionary = {}) -> void:
		prompt_id = p_id
		prompt_type = p_type
		actor_id = p_actor
		options = p_options
		payload = p_payload


class GameState extends RefCounted:
	# A. Turn & Loop Control
	var current_phase: int = Phase.SETUP
	var turn_number: int = 0
	var player_order: Array[String] = []
	var first_player_index: int = 0
	var active_player_index: int = 0
	var active_survivor_id: String = ""
	var interrupt_stack: Array[InterruptEvent] = []
	var pending_prompt: PendingPrompt = null

	# B. Survivors
	var survivors: Dictionary = {}

	# D. Zombies & Miniature Pool
	var active_zombies: Array[ZombieState] = []
	var miniature_pool: Dictionary = {
		"walker": 40,
		"runner": 16,
		"fatty": 8,
		"abomination": 1,
	}

	# E. Board Topology, Doors, Noise, Spawns, Cars
	var zones: Dictionary = {}
	var zone_aliases: Dictionary = {}
	var buildings: Dictionary = {}
	var doors: Dictionary = {}
	var zone_noise_tokens: Dictionary = {}
	var zone_permanent_noise: Dictionary = {}
	var loud_override: Dictionary = {}
	var spawn_zones: Array[SpawnZoneState] = []
	var cars: Array[CarState] = []

	# F. Decks & Set-Aside Pools
	var zombie_deck: Array[int] = []
	var zombie_discard: Array[int] = []
	var equipment_deck: Array[EquipmentInstance] = []
	var equipment_discard: Array[EquipmentInstance] = []
	var pimpmobile_pool: Array[EquipmentInstance] = []
	var molotov_supply: Array[EquipmentInstance] = []
	var wounded_supply: Array[EquipmentInstance] = []

	# G. Mission & Win/Loss
	var mission_id: String = ""
	var mission_special_rules: Dictionary = {}
	var objective_tokens: Array[ObjectiveState] = []
	var mission_counters: Dictionary = {}
	var game_result: int = GameResult.IN_PROGRESS

	func resolve_zone_id(raw_id: String) -> String:
		if zone_aliases.has(raw_id):
			return String(zone_aliases[raw_id])
		return raw_id
