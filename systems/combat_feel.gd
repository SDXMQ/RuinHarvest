# res://systems/combat_feel.gd
class_name CombatFeel
extends RefCounted

## 타격감 연출 헬퍼: 처치 시 히트스톱, 적 사망 쓰러짐 연출.

const KILL_HIT_STOP_SEC: float = 0.055
const KILL_HIT_STOP_SCALE: float = 0.08
const ON_SCREEN_RADIUS_PX: float = 640.0
const CORPSE_LINGER_SEC: float = 2.2
const CORPSE_FADE_SEC: float = 0.8

static var _hit_stop_active: bool = false

## 짧게 게임 시간을 거의 멈춘 뒤(실시간 기준) 원래 속도로 되돌린다. 겹쳐 호출되면 무시.
static func hit_stop(tree: SceneTree, duration_sec: float = KILL_HIT_STOP_SEC, time_scale: float = KILL_HIT_STOP_SCALE) -> void:
	if tree == null or _hit_stop_active or tree.paused or not is_equal_approx(Engine.time_scale, 1.0):
		return
	_hit_stop_active = true
	Engine.time_scale = time_scale
	# ignore_time_scale=true 타이머로 실제 시간 기준 복원
	tree.create_timer(duration_sec, true, false, true).timeout.connect(func():
		Engine.time_scale = 1.0
		_hit_stop_active = false
	)

static func is_hit_stop_active() -> bool:
	return _hit_stop_active

## 적이 죽었을 때: 화면 안이면 히트스톱과 사망음, 그리고 쓰러진 뒤 사라지는 연출.
static func on_enemy_died(enemy: Node2D) -> void:
	if enemy == null or not enemy.is_inside_tree():
		return
	var tree := enemy.get_tree()
	var player := tree.get_first_node_in_group("player") as Node2D
	var near_player: bool = player != null and enemy.global_position.distance_to(player.global_position) <= ON_SCREEN_RADIUS_PX
	if near_player:
		hit_stop(tree)
		var sm = tree.root.get_node_or_null("SoundManager")
		if sm:
			sm.play("enemy_die", 0.9)
	play_corpse_fall(enemy)

## 충돌·그룹·HUD를 끄고 몸체를 옆으로 쓰러뜨린 뒤 서서히 사라지게 하고 해제한다.
static func play_corpse_fall(enemy: Node2D) -> void:
	if enemy.is_in_group("enemies"):
		enemy.remove_from_group("enemies")
	if enemy is CollisionObject2D:
		(enemy as CollisionObject2D).collision_layer = 0
		(enemy as CollisionObject2D).collision_mask = 0
	var shape := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape:
		shape.set_deferred("disabled", true)
	var hud := enemy.get("_hud_overlay") as CanvasItem
	if hud and is_instance_valid(hud):
		hud.visible = false
	enemy.z_index = mini(enemy.z_index, 0) - 1
	var visuals := enemy.get_node_or_null("Visuals") as Node2D
	if visuals == null:
		enemy.queue_free()
		return
	var fall_dir: float = 1.0 if randf() < 0.5 else -1.0
	var tw := enemy.create_tween()
	tw.set_parallel(true)
	tw.tween_property(visuals, "rotation", visuals.rotation + fall_dir * PI * 0.48, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(visuals, "scale", visuals.scale * 0.92, 0.28)
	tw.tween_property(visuals, "modulate", Color(0.6, 0.55, 0.55, 1.0), 0.4)
	tw.chain().tween_interval(CORPSE_LINGER_SEC)
	tw.chain().tween_property(visuals, "modulate:a", 0.0, CORPSE_FADE_SEC)
	tw.chain().tween_callback(enemy.queue_free)
