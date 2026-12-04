# res://systems/user_data_paths.gd
class_name UserDataPaths
extends RefCounted

## 세이브·설정 파일의 루트 경로를 결정한다.
## 회귀 테스트(`-s res://tests/*.gd`)로 실행되면 실제 플레이어 데이터를 건드리지 않도록
## user://test_sandbox 아래를 사용한다.

const PLAYER_ROOT: String = "user://"
const TEST_SANDBOX_ROOT: String = "user://test_sandbox/"

static func is_test_run() -> bool:
	for arg in OS.get_cmdline_args():
		var a := String(arg).replace("\\", "/")
		if a.ends_with(".gd") and a.contains("tests/"):
			return true
	return false

static func root() -> String:
	return TEST_SANDBOX_ROOT if is_test_run() else PLAYER_ROOT
