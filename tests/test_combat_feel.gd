# res://tests/test_combat_feel.gd
extends SceneTree

## 타격감 연출(CombatFeel) 회귀 테스트: 히트스톱 복원, 적 사망 쓰러짐 연출

var _passed: int = 0
var _failed: int = 0

func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)

func _initialize() -> void:
	print("=== RuinHarvest Combat Feel Tests ===")
	_run.call_deferred()

func _run() -> void:
	CombatFeel.hit_stop(self, 0.05, 0.1)
	_assert(is_equal_approx(Engine.time_scale, 0.1) and CombatFeel.is_hit_stop_active(), "hit_stop slows time")
	CombatFeel.hit_stop(self, 1.0, 0.5)
	_assert(is_equal_approx(Engine.time_scale, 0.1), "nested hit_stop is ignored")
	await create_timer(0.2, true, false, true).timeout
	_assert(is_equal_approx(Engine.time_scale, 1.0) and not CombatFeel.is_hit_stop_active(), "hit_stop restores time scale in real time")

	var enemy_scene: PackedScene = load("res://scenes/entities/enemies/enemy.tscn")
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder # 적 피격 코드가 current_scene의 ParticleSystem을 조회함
	var enemy = enemy_scene.instantiate()
	holder.add_child(enemy)
	await process_frame
	_assert(enemy.is_in_group("enemies"), "enemy joins enemies group")
	enemy.take_damage(99999.0, Vector2.RIGHT)
	await process_frame
	_assert(is_instance_valid(enemy), "dead enemy lingers as a corpse instead of vanishing")
	_assert(not enemy.is_in_group("enemies"), "corpse leaves enemies group immediately")
	_assert(enemy.collision_layer == 0 and enemy.collision_mask == 0, "corpse no longer collides")
	await create_timer(0.4).timeout
	var vis: Node2D = enemy.get_node("Visuals")
	_assert(absf(vis.rotation) > 1.0, "corpse falls over (rotation=%.2f)" % vis.rotation)
	await create_timer(CombatFeel.CORPSE_LINGER_SEC + CombatFeel.CORPSE_FADE_SEC + 0.3).timeout
	_assert(not is_instance_valid(enemy), "corpse frees itself after fading")
	_assert(is_equal_approx(Engine.time_scale, 1.0), "time scale is normal after kill")

	# 보스 시체가 사라진 뒤 레이드 화면이 해제된 보스를 HUD 함수에 넘기지 않아야 한다
	var world: Node2D = (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate()
	root.add_child(world)
	await process_frame
	var fake_boss := Node2D.new()
	world.add_child(fake_boss)
	world.boss_entity = fake_boss
	fake_boss.free()
	await process_frame
	await process_frame
	_assert(typeof(world.boss_entity) == TYPE_NIL, "raid scene drops freed boss reference")
	world.queue_free()
	await process_frame

	print("=== Combat Feel Test Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
