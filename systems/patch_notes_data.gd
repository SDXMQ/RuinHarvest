# res://systems/patch_notes_data.gd
extends RefCounted

## 인게임 패치노트 내장 카탈로그 및 GitHub Releases 병합·BBCode 포맷 유틸리티 (이모지 미사용)

const VersionUtilsScript = preload("res://systems/version_utils.gd")


static func get_local_patch_notes() -> Array[Dictionary]:
	var entries: Array[Dictionary] = [
		{
			"version": "2.0.2",
			"tag": "v2.0.2",
			"date": "2026-11-29",
			"title": "초보자 친화 대형 튜토리얼 · 모달 정렬 · 창 화면 확장 개선",
			"highlights": [
				"상단 대형 코치 배너·인월드 방향 화살표·강조 퀵슬롯으로 튜토리얼 시인성 대폭 강화",
				"패치노트·레거시 버전 관리 모달 창 화면 중앙 정렬 및 동적 리사이즈 대응 수정",
				"1x~2x 해상도 구간 정수 스케일링 검은 여백 고정 해소 및 창 리사이즈 개선"
			],
			"sections": {
				"UI 및 UX 개선": [
					"튜토리얼 UI 전면 개편: 상단 중앙 대형 안내 배너, 핵심 조작 키 하이라이트 박스, 월드 방향 화살표·거리 표시 및 시설 푯말을 추가해 처음 플레이어도 쉽게 따라갈 수 있도록 개선했습니다.",
					"패치노트, 레거시 버전 관리, 세이브 백업 및 튜토리얼 완료 창이 항상 화면 정중앙에 표시되고 창 크기 변경에 맞춰 리사이즈되도록 수정했습니다."
				],
				"디스플레이 수정": [
					"1920x1200/1920x1080/1600x900 구간에서 정수 배율 스케일링 설정 시 검은 여백이 생기며 1x 크기에 고정되던 문제를 해소하고, 설정 창 해상도 선택 시 전체화면 자동 해제 및 자유 창 리사이즈를 지원합니다."
				]
			},
			"source": "builtin"
		},
		{
			"version": "2.0.1",
			"tag": "v2.0.1",
			"date": "2026-11-29",
			"title": "1:2 지하 하수구망 · 튜토리얼 · 레거시 버전 관리 & 안정화",
			"highlights": [
				"중앙 버전 함수(VersionUtils) 도입 및 v2.0.1 동기화",
				"지상 도로와 1:2 축소 비율로 연동되는 연속 지하 하수구 네트워크",
				"인게임 패치노트, 레거시 버전 유지/롤백, 구버전 세이브 자동 백업",
				"세이브 무영향 6단계 인터랙티브 실습 튜토리얼 신설"
			],
			"sections": {
				"신규 기능": [
					"1:2 축소 비율 지하 하수구망(SewerWorld): 지상 교차로의 희소 맨홀을 통해 진입하며, 지하 사다리를 타고 올라가면 대응하는 실제 지상 맨홀 좌표로 출현합니다.",
					"지하 전술 지도(M) 연동: 지하에서 지도를 열면 지상 2배 환산 위치, 탈출구, 주변 맨홀 위치를 함께 표시합니다.",
					"인게임 패치노트 창: 내장 릴리스 노트를 기본 제공하며, 온라인 시 GitHub Releases 본문을 자동 병합합니다.",
					"레거시 버전 유지 및 세이브 백업: 부트 업데이터에서 업데이트 유지/버전 고정을 선택할 수 있으며, 업데이트 전 기존 실행본 백업과 구버전 세이브 자동 백업·복구를 지원합니다.",
					"전용 실습 튜토리얼: 메인 메뉴에서 기동·루팅·사격/재장전·치료·차량/맨홀·탈출 6단계를 안전하게 연습할 수 있습니다."
				],
				"버그 수정": [
					"TC-03 탈출 지점(ExtractionZone)이 플레이어 물리 레이어를 감지하지 못하던 P0 회귀 수정",
					"TC-07 전술 차량 [E] 하차 시 동일 프레임 재탑승 루프, 벽 투과 하차, 탑승 피격 판정 및 차량 HUD 겹침 수정",
					"TC-08 은신처 방어/보수 버튼 공백 텍스트 및 겹침, 방어전 출구문·외곽 경계·상단 HUD·적 내분 버그 수정",
					"TC-05/06 암시장 전체 선택 시 2x2 안전 컨테이너 제외, 맨홀 채널링 이동 취소 및 실내 왕복 차량 보존"
				],
				"밸런스 및 개선": [
					"도로 맨홀을 주간선 교차로 기준 희소 배치(스폰 인근 1개 보장)로 정리해 과밀 스팸 해소",
					"야외 잔디 발소리 음량 밸런스 보정 및 고속 주행 선회 감도 안정화",
					"기지 방어전 외곽 경계 탐조등 업그레이드 밝기 및 조명 반경 실체감 반영"
				]
			},
			"source": "builtin"
		},
		{
			"version": "1.1.0",
			"tag": "v1.1.0",
			"date": "2026-11-23",
			"title": "전술 차량 · 캐릭터 커스터마이징 · 기지 방어전 · 경제 대개편",
			"highlights": [
				"주행 가능한 전술 SUV 차량(연료·트렁크·전조등·로드킬) 추가",
				"성별·피부색·헤어·복장 커스터마이징 및 3일 주기 쉘터 기지 방어전",
				"플리마켓 12슬롯 일괄 위탁, 중첩 컨테이너, Galmuri 픽셀 UI 통합"
			],
			"sections": {
				"신규 기능": [
					"성별 선택 및 캐릭터 외형 커스터마이징과 페이퍼돌 실시간 프리뷰 추가",
					"주행 가능 전술 SUV, 트렁크 8슬롯 보관, 연료 주유 및 차체 수리 추가",
					"쉘터 내구도, 방어 설비 3종 및 3웨이브 기지 방어전 미션 추가",
					"플리마켓 12슬롯 확장, 상인 특화 매입가 및 2D 검색/카테고리 필터 추가"
				],
				"개선": [
					"행동·오브젝트별 19종 절차적 효과음 및 폐차 녹슨 부식 디테일 강화",
					"바위·자연물 알파 윤곽 기반 히트박스 및 광원 차폐체 정밀화"
				]
			},
			"source": "builtin"
		},
		{
			"version": "1.0.1",
			"tag": "v1.0.1",
			"date": "2026-11-18",
			"title": "부트 자동 업데이터 및 빌드 안정화",
			"highlights": [
				"LocalAppData 기반 설치 경로 정리 및 부트 업데이터 적용",
				"익스포트 빌드 다국어(.translation) 및 리맵 에셋 로딩 호환성 수정"
			],
			"sections": {
				"버그 수정": [
					"배포 빌드에서 번역 파일 및 .tres.remap 에셋이 누락되던 문제 해결",
					"무기 모듈 프리셋, 수리 확인창 및 전술 지도 탐색 안개 누적 개선"
				]
			},
			"source": "builtin"
		},
		{
			"version": "1.0.0",
			"tag": "v1.0.0",
			"date": "2026-11-15",
			"title": "RuinHarvest 정식 출시",
			"highlights": [
				"절차적 폐허 오픈월드 + 2D 테트리스 인벤토리 + 은신처 & 무기 개조"
			],
			"sections": {
				"신규 기능": [
					"64타일 주간선 도로망, 다중 방 건물 내부 및 탈출구 3종 구현",
					"모듈형 총기 커스터마이징(리시버·총열·탄창·조준경·소음기) 및 사격장",
					"플리마켓 시세 탄력성, 상인 의뢰, 은신처 시설 업그레이드"
				]
			},
			"source": "builtin"
		}
	]
	return entries


static func merge_github_releases(local_notes: Array, remote_releases: Array) -> Array[Dictionary]:
	var by_ver: Dictionary = {}
	for entry in local_notes:
		if not (entry is Dictionary):
			continue
		var norm: String = VersionUtilsScript.normalize_version(String(entry.get("version", entry.get("tag", ""))))
		if norm == "":
			continue
		by_ver[norm] = entry.duplicate(true)

	for rel in remote_releases:
		if not (rel is Dictionary) or bool(rel.get("draft", false)):
			continue
		var r_tag: String = String(rel.get("tag_name", "")).strip_edges()
		var norm: String = VersionUtilsScript.normalize_version(r_tag)
		if norm == "":
			continue
		var pub_raw: String = String(rel.get("published_at", "")).strip_edges()
		var date_str: String = pub_raw.substr(0, 10) if pub_raw.length() >= 10 else ""
		var r_body: String = String(rel.get("body", "")).strip_edges()
		var r_url: String = String(rel.get("html_url", "")).strip_edges()
		var r_name: String = String(rel.get("name", r_tag)).strip_edges()

		if by_ver.has(norm):
			var cur: Dictionary = by_ver[norm]
			if date_str != "":
				cur["date"] = date_str
			if r_url != "":
				cur["html_url"] = r_url
			if r_body != "":
				cur["remote_body"] = r_body
			cur["source"] = "builtin+github"
		else:
			by_ver[norm] = {
				"version": norm,
				"tag": r_tag if r_tag != "" else ("v" + norm),
				"date": date_str if date_str != "" else "-",
				"title": r_name if r_name != "" else ("릴리스 " + r_tag),
				"highlights": [],
				"sections": {},
				"remote_body": r_body,
				"html_url": r_url,
				"source": "github"
			}

	var merged: Array[Dictionary] = []
	for k in by_ver.keys():
		merged.append(by_ver[k])
	merged.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return VersionUtilsScript.compare_versions(String(a.get("version", "0.0.0")), String(b.get("version", "0.0.0"))) > 0
	)
	return merged


static func format_entry_bbcode(entry: Dictionary) -> String:
	var ver_tag: String = String(entry.get("tag", "v" + String(entry.get("version", ""))))
	var title: String = String(entry.get("title", ver_tag))
	var date_str: String = String(entry.get("date", ""))
	var src: String = String(entry.get("source", "builtin"))

	var lines: Array[String] = []
	lines.append("[b][font_size=18][color=#ffd266]%s[/color][/font_size][/b]  [color=#8fa3b8](%s | %s)[/color]" % [ver_tag, date_str, "GitHub 연동" if "github" in src else "내장 노트"])
	lines.append("[b][color=#e8eef5]%s[/color][/b]\n" % title)

	var highlights: Array = entry.get("highlights", [])
	if not highlights.is_empty():
		lines.append("[b][color=#7fd8ff][핵심 요약][/color][/b]")
		for h in highlights:
			lines.append("  - %s" % String(h))
		lines.append("")

	var sections: Dictionary = entry.get("sections", {})
	for sec_name in sections.keys():
		var sec_items: Array = sections[sec_name]
		if sec_items.is_empty():
			continue
		var sec_col := "#8eef97"
		if String(sec_name).contains("버그"):
			sec_col = "#fc9f7f"
		elif String(sec_name).contains("밸런스") or String(sec_name).contains("개선"):
			sec_col = "#8da5f3"
		lines.append("[b][color=%s][%s][/color][/b]" % [sec_col, String(sec_name)])
		for item in sec_items:
			lines.append("  - %s" % String(item))
		lines.append("")

	var r_body: String = String(entry.get("remote_body", "")).strip_edges()
	if r_body != "":
		lines.append("[b][color=#b4c6db][GitHub 릴리스 원문][/color][/b]")
		lines.append(r_body)
		lines.append("")

	return "\n".join(lines)
