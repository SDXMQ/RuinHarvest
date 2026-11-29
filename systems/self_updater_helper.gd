# res://systems/self_updater_helper.gd
extends RefCounted

## 부트 자체 업데이터 버전 메타데이터·에셋 선별·바이너리 검증·PowerShell 패치 스크립트 생성 헬퍼


static func load_local_version_info() -> Dictionary:
	var fallback_ver: String = String(ProjectSettings.get_setting("application/config/version", "1.0.0")).strip_edges()
	if fallback_ver == "":
		fallback_ver = "1.0.0"
	var info: Dictionary = {
		"tag_name": "v" + VersionUtils.normalize_version(fallback_ver),
		"version": VersionUtils.normalize_version(fallback_ver)
	}

	var exe_dir: String = OS.get_executable_path().get_base_dir()
	var ver_file_path: String = exe_dir.path_join("version.json")
	if FileAccess.file_exists(ver_file_path):
		var file: FileAccess = FileAccess.open(ver_file_path, FileAccess.READ)
		if file:
			var parsed: Variant = JSON.parse_string(file.get_as_text().trim_prefix("\ufeff"))
			file.close()
			if parsed is Dictionary:
				var f_tag: String = String(parsed.get("tag_name", "")).strip_edges()
				var f_ver: String = String(parsed.get("version", "")).strip_edges()
				if f_tag != "":
					info["tag_name"] = f_tag
				if f_ver != "":
					info["version"] = f_ver
				elif f_tag != "":
					info["version"] = VersionUtils.normalize_version(f_tag)
	return info


static func select_windows_asset(assets: Array) -> Dictionary:
	for a in assets:
		if a is Dictionary and String(a.get("name", "")).to_lower() == "ruinharvest.exe":
			return a
	for a in assets:
		if a is Dictionary:
			var n: String = String(a.get("name", "")).to_lower()
			if n.ends_with(".exe") and not n.contains("console") and not n.contains("debug"):
				return a
	for a in assets:
		if a is Dictionary:
			var n: String = String(a.get("name", "")).to_lower()
			if n.ends_with(".zip") and (n.contains("win") or n.contains("ruinharvest")) and not n.contains("mac") and not n.contains("darwin") and not n.contains("linux"):
				return a
	for a in assets:
		if a is Dictionary:
			var n: String = String(a.get("name", "")).to_lower()
			if n.ends_with(".zip") and not n.contains("mac") and not n.contains("darwin") and not n.contains("linux"):
				return a
	return {}


static func is_install_dir_writable() -> bool:
	var install_dir: String = OS.get_executable_path().get_base_dir()
	var probe_path: String = install_dir.path_join(".ruinharvest_write_probe.tmp")
	var f: FileAccess = FileAccess.open(probe_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("ok")
	f.close()
	DirAccess.remove_absolute(probe_path)
	return true


static func get_temp_dir() -> String:
	var t: String = OS.get_environment("TEMP").strip_edges()
	if t == "":
		t = OS.get_environment("TMP").strip_edges()
	if t == "":
		t = ProjectSettings.globalize_path("user://")
	return t


static func verify_downloaded_file(path: String, asset_name: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var length: int = f.get_length()
	if length < 65536:
		f.close()
		return false
	var magic: PackedByteArray = f.get_buffer(2)
	f.close()
	if magic.size() < 2:
		return false
	if asset_name.to_lower().ends_with(".zip"):
		return magic[0] == 0x50 and magic[1] == 0x4B
	return magic[0] == 0x4D and magic[1] == 0x5A


static func esc_ps(val: String) -> String:
	return val.replace("'", "''")


static func sanitize_tag_folder(tag_str: String) -> String:
	var s: String = tag_str.strip_edges()
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", " "]:
		s = s.replace(bad, "_")
	return s if s != "" else "v_legacy"


static func list_local_legacy_backups(install_dir: String = "") -> Array[Dictionary]:
	var base_dir: String = install_dir.strip_edges()
	if base_dir == "":
		base_dir = OS.get_executable_path().get_base_dir()
	var legacy_root: String = base_dir.path_join("legacy")
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(legacy_root):
		return out
	var da := DirAccess.open(legacy_root)
	if da == null:
		return out
	da.list_dir_begin()
	var entry_name: String = da.get_next()
	while entry_name != "":
		if da.current_is_dir() and not entry_name.begins_with("."):
			var sub_dir: String = legacy_root.path_join(entry_name)
			var exe_path: String = sub_dir.path_join("RuinHarvest.exe")
			if FileAccess.file_exists(exe_path):
				var tag_name: String = entry_name
				var ver_str: String = VersionUtils.normalize_version(entry_name)
				var vjson_path: String = sub_dir.path_join("version.json")
				if FileAccess.file_exists(vjson_path):
					var vf := FileAccess.open(vjson_path, FileAccess.READ)
					if vf:
						var parsed: Variant = JSON.parse_string(vf.get_as_text().trim_prefix("\ufeff"))
						vf.close()
						if parsed is Dictionary:
							var pt := String(parsed.get("tag_name", "")).strip_edges()
							var pv := String(parsed.get("version", "")).strip_edges()
							if pt != "":
								tag_name = pt
							if pv != "":
								ver_str = pv
				out.append({
					"tag_name": tag_name,
					"version": ver_str if ver_str != "" else "1.0.0",
					"dir": sub_dir,
					"exe_path": exe_path
				})
		entry_name = da.get_next()
	da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return VersionUtils.compare_versions(String(a.get("version", "0.0.0")), String(b.get("version", "0.0.0"))) > 0
	)
	return out


static func select_release_by_tag(releases: Array, target_tag: String) -> Dictionary:
	var norm_target: String = VersionUtils.normalize_version(target_tag)
	for rel in releases:
		if not (rel is Dictionary) or bool(rel.get("draft", false)):
			continue
		var r_tag: String = String(rel.get("tag_name", "")).strip_edges()
		if r_tag.to_lower() == target_tag.strip_edges().to_lower() or (norm_target != "" and VersionUtils.normalize_version(r_tag) == norm_target):
			return rel
	return {}


static func build_apply_update_ps1(
	old_pid: int,
	install_dir: String,
	download_path: String,
	asset_name: String,
	remote_tag: String,
	clean_ver: String,
	self_script: String,
	prev_tag: String = ""
) -> String:
	var backup_tag: String = sanitize_tag_folder(prev_tag) if prev_tag.strip_edges() != "" else ""
	var lines := PackedStringArray([
		"$ErrorActionPreference = 'Stop'",
		"$oldPid = %d" % old_pid,
		"$installDir = '%s'" % esc_ps(install_dir),
		"$downloadPath = '%s'" % esc_ps(download_path),
		"$assetName = '%s'" % esc_ps(asset_name),
		"$remoteTag = '%s'" % esc_ps(remote_tag),
		"$cleanVer = '%s'" % esc_ps(clean_ver),
		"$selfScript = '%s'" % esc_ps(self_script),
		"$prevTagArg = '%s'" % esc_ps(backup_tag),
		"$targetExe = Join-Path $installDir 'RuinHarvest.exe'",
		"",
		"try { Wait-Process -Id $oldPid -Timeout 20 -ErrorAction SilentlyContinue } catch {}",
		"Start-Sleep -Milliseconds 400",
		"",
		"if (Test-Path -LiteralPath $targetExe) {",
		"    try {",
		"        $verFile = Join-Path $installDir 'version.json'",
		"        $bkTag = $prevTagArg",
		"        if ([string]::IsNullOrWhiteSpace($bkTag) -and (Test-Path -LiteralPath $verFile)) {",
		"            $vm = Get-Content -LiteralPath $verFile -Raw | ConvertFrom-Json",
		"            if ($vm.tag_name) { $bkTag = [string]$vm.tag_name }",
		"        }",
		"        if ([string]::IsNullOrWhiteSpace($bkTag)) { $bkTag = 'v_prev_' + [DateTime]::Now.ToString('yyyyMMddHHmmss') }",
		"        $bkTag = ($bkTag -replace '[\\\\/:*?\"<>|\\s]', '_')",
		"        if ($bkTag -ne ($remoteTag -replace '[\\\\/:*?\"<>|\\s]', '_')) {",
		"            $legacyRoot = Join-Path $installDir 'legacy'",
		"            $bkDir = Join-Path $legacyRoot $bkTag",
		"            New-Item -ItemType Directory -Path $bkDir -Force | Out-Null",
		"            Copy-Item -LiteralPath $targetExe -Destination (Join-Path $bkDir 'RuinHarvest.exe') -Force",
		"            if (Test-Path -LiteralPath $verFile) { Copy-Item -LiteralPath $verFile -Destination (Join-Path $bkDir 'version.json') -Force }",
		"            Get-ChildItem -Path $legacyRoot -Directory | Sort-Object LastWriteTime -Descending | Select-Object -Skip 5 | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue",
		"        }",
		"    } catch {}",
		"}",
		"",
		"$replaced = $false",
		"for ($i = 0; $i -lt 10; $i++) {",
		"    try {",
		"        if ($assetName -match '\\.zip$') {",
		"            $stage = Join-Path $env:TEMP ('rh-upd-' + [guid]::NewGuid().ToString('N'))",
		"            Expand-Archive -LiteralPath $downloadPath -DestinationPath $stage -Force",
		"            $foundExe = Get-ChildItem -Path $stage -Filter '*.exe' -Recurse | Where-Object { $_.Name -notmatch 'console' } | Select-Object -First 1",
		"            if (-not $foundExe) { throw 'No executable found in update archive.' }",
		"            Copy-Item -Path (Join-Path $foundExe.Directory.FullName '*') -Destination $installDir -Recurse -Force",
		"            if ($foundExe.Name -ine 'RuinHarvest.exe') {",
		"                Copy-Item -LiteralPath (Join-Path $installDir $foundExe.Name) -Destination $targetExe -Force",
		"            }",
		"            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue",
		"        } else {",
		"            Copy-Item -LiteralPath $downloadPath -Destination $targetExe -Force",
		"        }",
		"        $replaced = $true",
		"        break",
		"    } catch {",
		"        Start-Sleep -Milliseconds 500",
		"    }",
		"}",
		"",
		"if ($replaced) {",
		"    $verMeta = [ordered]@{ tag_name = $remoteTag; version = $cleanVer; asset_name = $assetName } | ConvertTo-Json",
		"    [System.IO.File]::WriteAllText((Join-Path $installDir 'version.json'), $verMeta, (New-Object System.Text.UTF8Encoding($false)))",
		"    $regPath = 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\RuinHarvest'",
		"    if (Test-Path -Path $regPath) {",
		"        Set-ItemProperty -Path $regPath -Name 'DisplayVersion' -Value $cleanVer -ErrorAction SilentlyContinue",
		"        $totalBytes = (Get-ChildItem -Path $installDir -Recurse -File | Measure-Object -Property Length -Sum).Sum",
		"        $estKb = [int][Math]::Max(1, [Math]::Ceiling($totalBytes / 1024))",
		"        Set-ItemProperty -Path $regPath -Name 'EstimatedSize' -Value $estKb -Type DWord -ErrorAction SilentlyContinue",
		"    }",
		"}",
		"",
		"Remove-Item -LiteralPath $downloadPath -Force -ErrorAction SilentlyContinue",
		"if (Test-Path -LiteralPath $targetExe) {",
		"    Start-Process -FilePath $targetExe -WorkingDirectory $installDir",
		"}",
		"Remove-Item -LiteralPath $selfScript -Force -ErrorAction SilentlyContinue"
	])
	return "\n".join(lines)


static func build_restore_legacy_ps1(
	old_pid: int,
	install_dir: String,
	backup_dir: String,
	target_tag: String,
	clean_ver: String,
	self_script: String
) -> String:
	var lines := PackedStringArray([
		"$ErrorActionPreference = 'Stop'",
		"$oldPid = %d" % old_pid,
		"$installDir = '%s'" % esc_ps(install_dir),
		"$backupDir = '%s'" % esc_ps(backup_dir),
		"$targetTag = '%s'" % esc_ps(target_tag),
		"$cleanVer = '%s'" % esc_ps(clean_ver),
		"$selfScript = '%s'" % esc_ps(self_script),
		"$targetExe = Join-Path $installDir 'RuinHarvest.exe'",
		"$backupExe = Join-Path $backupDir 'RuinHarvest.exe'",
		"",
		"try { Wait-Process -Id $oldPid -Timeout 20 -ErrorAction SilentlyContinue } catch {}",
		"Start-Sleep -Milliseconds 400",
		"if (Test-Path -LiteralPath $backupExe) {",
		"    Copy-Item -LiteralPath $backupExe -Destination $targetExe -Force",
		"    $verMeta = [ordered]@{ tag_name = $targetTag; version = $cleanVer; restored_from_legacy = $true } | ConvertTo-Json",
		"    [System.IO.File]::WriteAllText((Join-Path $installDir 'version.json'), $verMeta, (New-Object System.Text.UTF8Encoding($false)))",
		"    $regPath = 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\RuinHarvest'",
		"    if (Test-Path -Path $regPath) {",
		"        Set-ItemProperty -Path $regPath -Name 'DisplayVersion' -Value $cleanVer -ErrorAction SilentlyContinue",
		"    }",
		"}",
		"if (Test-Path -LiteralPath $targetExe) {",
		"    Start-Process -FilePath $targetExe -WorkingDirectory $installDir",
		"}",
		"Remove-Item -LiteralPath $selfScript -Force -ErrorAction SilentlyContinue"
	])
	return "\n".join(lines)
