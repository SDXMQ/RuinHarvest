# res://scenes/world/sewer_generator.gd
extends RefCounted

## 1:2 축소 비율 연속 지하 하수구 네트워크 청크 생성기
## 지상 WorldGenerator(64타일 주간선)와 정확히 절반 간격(32타일)으로 정렬되며,
## 교차로 맨홀 사다리가 실제 대응 지상 교차로 좌표와 1:1로 연동됩니다.

const WorldGenScript = preload("res://scenes/world/world_generator.gd")
const BuildingInteriorScript = preload("res://world/interior/building_interior.gd")

const CHUNK_SIZE: int = 16
const SEWER_PITCH: int = 32

var world_seed: int = 1
var world_gen: WorldGenerator = null

func _init(seed_val: int) -> void:
	world_seed = seed_val
	world_gen = WorldGenScript.new(seed_val)

static func _hash_int(x: int, y: int, salt: int) -> int:
	var h: int = ((x * 73856093) ^ (y * 19349663) ^ (salt * 83492791)) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return h

func is_walkable_sewer(ux: int, uy: int) -> bool:
	var kx: int = int(round(float(ux) / float(SEWER_PITCH)))
	var ky: int = int(round(float(uy) / float(SEWER_PITCH)))
	# 1. 주 교차로 허브 (7x7 공간)
	if absi(ux - kx * SEWER_PITCH) <= 3 and absi(uy - ky * SEWER_PITCH) <= 3:
		return true
	# 2. 중간 구간 밀수/정비 감실 (5x5 공간)
	var base_kx: int = int(floor(float(ux) / float(SEWER_PITCH)))
	var base_ky: int = int(floor(float(uy) / float(SEWER_PITCH)))
	if absi(ux - (base_kx * SEWER_PITCH + 16)) <= 2 and absi(uy - ky * SEWER_PITCH) <= 2:
		return true
	if absi(uy - (base_ky * SEWER_PITCH + 16)) <= 2 and absi(ux - kx * SEWER_PITCH) <= 2:
		return true
	# 3. 남북/동서 연속 터널 (폭 3타일)
	if absi(ux - kx * SEWER_PITCH) <= 1 or absi(uy - ky * SEWER_PITCH) <= 1:
		return true
	return false

func is_wall_tile(ux: int, uy: int) -> bool:
	if is_walkable_sewer(ux, uy):
		return false
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if is_walkable_sewer(ux + dx, uy + dy):
				return true
	return false

func _get_wall_mask(ux: int, uy: int) -> int:
	var mask := 0
	if is_wall_tile(ux, uy - 1):
		mask |= TileManager.DIR_N
	if is_wall_tile(ux + 1, uy):
		mask |= TileManager.DIR_E
	if is_wall_tile(ux, uy + 1):
		mask |= TileManager.DIR_S
	if is_wall_tile(ux - 1, uy):
		mask |= TileManager.DIR_W
	return mask

func _get_floor_tile(ux: int, uy: int) -> Vector2i:
	if not is_walkable_sewer(ux, uy):
		if is_wall_tile(ux, uy):
			return TileManager.TILE_CONCRETE
		return Vector2i(-1, -1)
	var kx: int = int(round(float(ux) / float(SEWER_PITCH)))
	var ky: int = int(round(float(uy) / float(SEWER_PITCH)))
	var near_hub: bool = absi(ux - kx * SEWER_PITCH) <= 3 and absi(uy - ky * SEWER_PITCH) <= 3
	if not near_hub:
		# 중간 감실과 교차로를 피한 직선 터널 중앙선(1타일 폭)에 배수 수로 배치, 8타일마다 콘크리트 다리 놓기
		var is_h_center: bool = (uy == ky * SEWER_PITCH) and absi(ux - (int(floor(float(ux) / float(SEWER_PITCH))) * SEWER_PITCH + 16)) > 2
		var is_v_center: bool = (ux == kx * SEWER_PITCH) and absi(uy - (int(floor(float(uy) / float(SEWER_PITCH))) * SEWER_PITCH + 16)) > 2
		if (is_h_center and posmod(ux, 8) != 0) or (is_v_center and posmod(uy, 8) != 0):
			return TileManager.TILE_WATER
	return TileManager.TILE_CONCRETE

func generate_chunk(chunk_pos: Vector2i) -> Dictionary:
	var start_ux: int = chunk_pos.x * CHUNK_SIZE
	var start_uy: int = chunk_pos.y * CHUNK_SIZE
	var total: int = CHUNK_SIZE * CHUNK_SIZE

	var tiles: Array[Vector2i] = []
	var objects: Array[Vector2i] = []
	tiles.resize(total)
	objects.resize(total)
	for i in range(total):
		tiles[i] = Vector2i(-1, -1)
		objects[i] = Vector2i(-1, -1)

	var ladders: Array[Dictionary] = []
	var containers: Array[Dictionary] = []
	var enemies: Array[Dictionary] = []
	var switches: Array[Vector2i] = []

	for ly in range(CHUNK_SIZE):
		for lx in range(CHUNK_SIZE):
			var idx: int = ly * CHUNK_SIZE + lx
			var ux: int = start_ux + lx
			var uy: int = start_uy + ly
			tiles[idx] = _get_floor_tile(ux, uy)
			if is_wall_tile(ux, uy):
				objects[idx] = TileManager.get_wall_tile_for_mask(_get_wall_mask(ux, uy))

	# 교차로 허브 사다리·조명 스위치 배치
	var min_kx: int = int(floor(float(start_ux - 4) / float(SEWER_PITCH))) - 1
	var max_kx: int = int(ceil(float(start_ux + CHUNK_SIZE + 4) / float(SEWER_PITCH))) + 1
	var min_ky: int = int(floor(float(start_uy - 4) / float(SEWER_PITCH))) - 1
	var max_ky: int = int(ceil(float(start_uy + CHUNK_SIZE + 4) / float(SEWER_PITCH))) + 1

	for ky in range(min_ky, max_ky + 1):
		for kx in range(min_kx, max_kx + 1):
			if world_gen and world_gen.has_manhole_at_intersection(kx, ky):
				var ladder_tile := Vector2i(kx * SEWER_PITCH + 2, ky * SEWER_PITCH - 2)
				if ladder_tile.x >= start_ux and ladder_tile.x < start_ux + CHUNK_SIZE and ladder_tile.y >= start_uy and ladder_tile.y < start_uy + CHUNK_SIZE:
					var l_idx: int = (ladder_tile.y - start_uy) * CHUNK_SIZE + (ladder_tile.x - start_ux)
					objects[l_idx] = TileManager.OBJ_DOOR_CLOSED
					ladders.append({
						"tile": ladder_tile,
						"kx": kx,
						"ky": ky,
						"surface_tile": world_gen.get_manhole_surface_tile(kx, ky)
					})
				var sw_tile := Vector2i(kx * SEWER_PITCH - 2, ky * SEWER_PITCH - 2)
				if sw_tile.x >= start_ux and sw_tile.x < start_ux + CHUNK_SIZE and sw_tile.y >= start_uy and sw_tile.y < start_uy + CHUNK_SIZE:
					var s_idx: int = (sw_tile.y - start_uy) * CHUNK_SIZE + (sw_tile.x - start_ux)
					objects[s_idx] = TileManager.OBJ_LIGHT_SWITCH
					switches.append(sw_tile)

			# 중간 감실 2곳 (동측 +16,0 / 남측 0,+16) 전리품 상자 & 지하 적 스폰
			var alcoves: Array[Vector2i] = [
				Vector2i(kx * SEWER_PITCH + 16, ky * SEWER_PITCH),
				Vector2i(kx * SEWER_PITCH, ky * SEWER_PITCH + 16)
			]
			for a_pos in alcoves:
				var c_tile := Vector2i(a_pos.x + 2, a_pos.y - 2)
				if c_tile.x >= start_ux and c_tile.x < start_ux + CHUNK_SIZE and c_tile.y >= start_uy and c_tile.y < start_uy + CHUNK_SIZE:
					var ah: int = _hash_int(a_pos.x, a_pos.y, world_seed + 31)
					var f_type: String = "밀수품 상자" if (ah % 2 == 0) else "하수구 공구함"
					if ah % 5 == 0:
						f_type = "무기함"
					var c_idx: int = (c_tile.y - start_uy) * CHUNK_SIZE + (c_tile.x - start_ux)
					objects[c_idx] = TileManager.OBJ_CRATE if f_type != "하수구 공구함" else TileManager.OBJ_DESK
					var rng := RandomNumberGenerator.new()
					rng.seed = int(world_seed ^ (a_pos.x * 9187) ^ (a_pos.y * 12997))
					var loot: Array = BuildingInteriorScript._roll_furniture_loot(f_type, rng)
					containers.append({
						"tile": c_tile,
						"title": f_type,
						"loot": loot
					})
				var e_tile := Vector2i(a_pos.x, a_pos.y)
				if e_tile.x >= start_ux and e_tile.x < start_ux + CHUNK_SIZE and e_tile.y >= start_uy and e_tile.y < start_uy + CHUNK_SIZE:
					var eh: int = _hash_int(e_tile.x, e_tile.y, world_seed + 79)
					var etype: int = 0
					if eh % 4 == 1:
						etype = 1 # RUNNER
					elif eh % 7 == 0:
						etype = 6 # NIGHT_STALKER
					enemies.append({
						"tile": e_tile,
						"type": etype
					})

	return {
		"tiles": tiles,
		"objects": objects,
		"ladders": ladders,
		"containers": containers,
		"enemies": enemies,
		"switches": switches
	}
