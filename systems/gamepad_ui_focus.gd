# res://systems/gamepad_ui_focus.gd
extends Node

## 게임패드로 메뉴를 조작할 수 있게 포커스를 관리한다(오토로드).
## - 메뉴 화면에서 포커스가 없을 때 패드를 누르면 가장 위(나중에 열린) 창의 첫 버튼에 포커스
##   → 이후 이동은 Godot 기본 ui_up/down/left/right, 선택은 ui_accept(A)
## - 레이드 중 UI가 열려 있지 않으면 포커스를 해제해, 패드 A(상호작용)가 HUD 버튼을 누르지 않게 함

const STICK_THRESHOLD: float = 0.5

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _input(event: InputEvent) -> void:
	if not _is_gamepad_nav_event(event):
		return
	var vp := get_viewport()
	if vp == null:
		return
	if _is_raid_gameplay_active():
		if vp.gui_get_focus_owner() != null:
			vp.gui_release_focus()
		return
	var owner := vp.gui_get_focus_owner()
	if owner != null and owner.is_visible_in_tree():
		return
	var target := find_focus_candidate(get_tree().root)
	if target:
		target.grab_focus()
		vp.set_input_as_handled()

func _is_gamepad_nav_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.pressed
	if event is InputEventJoypadMotion:
		var axis: int = (event as InputEventJoypadMotion).axis
		return (axis == JOY_AXIS_LEFT_X or axis == JOY_AXIS_LEFT_Y) and absf((event as InputEventJoypadMotion).axis_value) >= STICK_THRESHOLD
	return false

## 플레이어가 있고 UI 입력 차단(인벤토리·메뉴 열림)이 아닌 상태 = 실제 조작 중
func _is_raid_gameplay_active() -> bool:
	if get_tree().paused:
		return false
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return false
	return not bool(player.get("ui_input_blocked"))

## 포커스를 줄 버튼을 고른다.
## - 일반 노드(창·레이어)는 자식을 뒤에서부터 본다: 나중에 추가된 = 위에 그려진 창이 우선
## - 컨테이너(VBox·Grid 등)는 앞에서부터 본다: 메뉴 목록의 첫 버튼이 우선
static func find_focus_candidate(node: Node) -> Control:
	if node is BaseButton:
		var b := node as BaseButton
		if b.is_visible_in_tree() and not b.disabled and b.focus_mode != Control.FOCUS_NONE:
			return b
	var count := node.get_child_count()
	var forward := node is Container
	for k in range(count):
		var child := node.get_child(k if forward else count - 1 - k)
		if child is CanvasItem and not (child as CanvasItem).visible:
			continue
		var found := find_focus_candidate(child)
		if found:
			return found
	return null
