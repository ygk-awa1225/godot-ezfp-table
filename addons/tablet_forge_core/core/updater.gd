# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 在线更新：从仓库（GitHub / Gitee）检查最新版本，并把仓库里的 `addons/` 覆盖安装到当前工程。
##
## 实现要点：
## - 只依赖 HTTPRequest + 仓库归档 zip + Godot 自带 ZIPReader：不用 git、不用外部解压命令，
##   因此安卓 / 鸿蒙端（平板是本套件的主要场景）同样能一键更新。
## - 先下到 `user://` 临时目录并解压，逐条校验路径，只取仓库 `addons/` 前缀下的文件；
##   覆盖本工程 `res://addons/` 前把原文件备份到 `user://tablet_forge/update_backup/<时间戳>/`。
## - 任一文件写失败 → 整批按备份回滚，不会留下「一半新一半旧」的插件。
## - 装完把结果写进 `config.json` 的 `update.pending` 与 `.tablet_forge/update_log.json`，
##   并提示重新载入工程（GDScript 与 plugin.cfg 只有重载入才会生效）。

const Version = preload("res://addons/tablet_forge_core/version.gd")

signal state_changed(info: Dictionary)
signal progress(done: int, total: int, path: String)
signal installed(info: Dictionary)

const VERSION_FILE := "VERSION"
const PREFIX := "addons/"
const MAX_ZIP_BYTES := 64 * 1024 * 1024
const MAX_UNZIP_BYTES := 160 * 1024 * 1024
const MAX_FILES := 900
## 没填分支时依次下载这些分支的归档来探测。
const REF_CANDIDATES := ["main", "master", "dev", "develop"]


var app
var busy: bool = false
var cancel_requested: bool = false
## 最近一次状态，设置页与各插件共用：
## {repo, kind, checking, ok, error, local, remote, has_update, ref, note, installed, restart, updated}
var last: Dictionary = {}


func _init(p_app) -> void:
	app = p_app
	last = {"repo": repo(), "kind": "", "checking": false, "ok": true, "error": "", "local": Version.VERSION,
		"remote": "", "has_update": false, "ref": "", "note": "", "installed": false, "restart": false,
		"updated": 0, "backup": ""}


func _patch(info: Dictionary) -> void:
	for k in info.keys():
		last[k] = info[k]
	state_changed.emit(last)


# ---------------------------------------------------------------------------
# 配置（写进 res://.tablet_forge/config.json 的 update 段）
# ---------------------------------------------------------------------------

func repo() -> String:
	return str(_cfg().get("repo", "")).strip_edges()


func branch() -> String:
	return str(_cfg().get("branch", "")).strip_edges()


func set_repo(raw: String) -> String:
	var v := raw.strip_edges()
	if v != "" and _parse_repo(v).is_empty():
		return "仓库地址格式不对：填 owner/repo，或完整的 GitHub / Gitee 仓库页链接"
	_set_cfg("repo", v)
	_patch({"repo": v, "remote": "", "has_update": false, "ref": "", "note": "", "error": ""})
	return ""


func set_branch(raw: String) -> void:
	_set_cfg("branch", raw.strip_edges())
	_patch({"remote": "", "has_update": false, "ref": "", "note": ""})


func pending_restart() -> bool:
	return not pending_info().is_empty()


func pending_info() -> Dictionary:
	var p = _cfg().get("pending", {})
	return p if typeof(p) == TYPE_DICTIONARY else {}


func _cfg() -> Dictionary:
	var seg = app.config_store.config.get("update", {})
	return seg if typeof(seg) == TYPE_DICTIONARY else {}


func _set_cfg(key: String, value) -> void:
	var seg: Dictionary = _cfg()
	seg[key] = value
	app.config_store.config["update"] = seg
	app.save_config()


## 解析仓库为 {kind: github|gitee, repo: owner/name}；识别不了返回空字典。
func _parse_repo(raw: String) -> Dictionary:
	var s := raw.strip_edges().trim_suffix("/")
	if s == "":
		return {}
	if s.contains("://"):
		s = s.substr(s.find("://") + 3)
	if s.begins_with("www."):
		s = s.substr(4)
	var kind := "github"
	var rest := s
	if s.begins_with("gitee.com"):
		kind = "gitee"
		rest = s.substr("gitee.com".length()).trim_prefix("/")
	elif s.begins_with("github.com"):
		rest = s.substr("github.com".length()).trim_prefix("/")
	elif s.contains("/"):
		# 形如 owner/repo 的简写
		rest = s
	else:
		return {}
	var segs: Array = rest.split("/")
	segs = segs.slice(0, mini(segs.size(), 4))
	if segs.size() < 2:
		return {}
	var owner := str(segs[0]).strip_edges()
	var name := str(segs[1]).strip_edges().trim_suffix(".git")
	if owner == "" or name == "" or name == "tree" or name == "releases":
		return {}
	for ch in name:
		if not (ch == "." or ch == "-" or ch == "_"):
			if ch.uri_decode() != ch:
				return {}
	var clean: String = name.replace("%2F", "").replace(" ", "")
	return {"kind": kind, "repo": owner + "/" + clean}


## 单个原始文件地址（读 VERSION / CHANGELOG 用，比下载整包快得多）。
func _raw_url(kind: String, repo_slug: String, ref: String, path: String) -> String:
	if kind == "gitee":
		return "https://gitee.com/%s/raw/%s/%s" % [repo_slug, ref, path]
	return "https://raw.githubusercontent.com/%s/%s/%s" % [repo_slug, ref, path]


## 仓库归档 zip 的下载地址（分支归档，等同网页上的「Download ZIP」）。
func _archive_url(kind: String, repo_slug: String, ref: String) -> String:
	if kind == "gitee":
		return "https://gitee.com/%s/repository/archive.zip?ref=%s" % [repo_slug, ref]
	return "https://codeload.github.com/%s/zip/refs/heads/%s" % [repo_slug, ref]


# ---------------------------------------------------------------------------
# 网络
# ---------------------------------------------------------------------------

## GET 一段内容（自动跟随重定向，每一跳都复检地址是否是公网）。
func _fetch(url: String, to_file: String = "", max_bytes: int = 0) -> Dictionary:
	var current := url.strip_edges()
	for hop in range(6):
		var verr := _public_error(current)
		if verr != "":
			return {"ok": false, "error": verr}
		var req := HTTPRequest.new()
		req.timeout = 90.0
		req.max_redirects = 0
		req.accept_gzip = to_file == ""
		app.host.add_child(req)
		if to_file != "":
			req.download_file = to_file
		var err := req.request(current, PackedStringArray(["User-Agent: PixelForge-Updater/1.0"]), HTTPClient.METHOD_GET)
		if err != OK:
			req.queue_free()
			return {"ok": false, "error": "无法发起请求（错误码 %d）" % err}
		var res: Array = await req.request_completed
		req.queue_free()
		var result := int(res[0])
		var code := int(res[1])
		var headers: PackedStringArray = res[2]
		var body: PackedByteArray = res[3]
		if code in [301, 302, 303, 307, 308]:
			var loc := _header(headers, "location")
			if loc == "" or hop >= 5:
				return {"ok": false, "code": code, "error": "重定向无法完成（缺少 Location 或次数过多）"}
			var nxt := _resolve(current, loc)
			if nxt == "":
				return {"ok": false, "error": "无法解析重定向地址"}
			current = nxt
			continue
		if result != HTTPRequest.RESULT_SUCCESS:
			return {"ok": false, "error": _result_text(result)}
		if max_bytes > 0 and body.size() > max_bytes:
			return {"ok": false, "error": "响应过大（> %d KB）" % int(max_bytes / 1024)}
		if code == 404:
			return {"ok": false, "code": 404, "error": "仓库里没有这个文件 / 分支（404）"}
		if code == 403 or code == 429:
			return {"ok": false, "code": code, "error": "被仓库限流或拒绝（HTTP %d），稍后再试" % code}
		if code < 200 or code >= 300:
			return {"ok": false, "code": code, "error": "HTTP %d" % code}
		return {"ok": true, "code": code, "body": body, "file": to_file}
	return {"ok": false, "error": "重定向次数过多"}


func _fetch_text(url: String, max_bytes: int = 256 * 1024) -> Dictionary:
	var r: Dictionary = await _fetch(url, "", max_bytes)
	if not bool(r.get("ok", false)):
		return r
	return {"ok": true, "text": (r["body"] as PackedByteArray).get_string_from_utf8()}


func _header(headers: PackedStringArray, key: String) -> String:
	for h in headers:
		if str(h).to_lower().begins_with(key.to_lower() + ":"):
			return str(h).substr(str(h).find(":") + 1).strip_edges()
	return ""


func _resolve(base: String, loc: String) -> String:
	if loc == "":
		return ""
	if loc.begins_with("http://") or loc.begins_with("https://"):
		return loc
	var scheme := base.substr(0, base.find("://"))
	var rest := base.substr(base.find("://") + 3)
	var origin := scheme + "://" + (rest.split("/")[0])
	if loc.begins_with("//"):
		return scheme + ":" + loc
	if loc.begins_with("/"):
		return origin + loc
	return origin + "/" + loc


## 复用工具层的公网校验（默认拦截内网 / localhost，可在 设置→权限与高危 调整）。
func _public_error(url: String) -> String:
	if app.tools != null and app.tools.has_method("_validate_public_url"):
		return str(app.tools.call("_validate_public_url", url))
	return ""


func _result_text(code: int) -> String:
	match code:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "无法连接仓库（检查网络与仓库地址）"
		HTTPRequest.RESULT_TIMEOUT:
			return "请求超时"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS 握手失败"
		HTTPRequest.RESULT_NO_RESPONSE:
			return "仓库没有响应"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "响应体超过大小限制"
	return "网络请求失败（错误码 %d）" % code


# ---------------------------------------------------------------------------
# 检查更新
# ---------------------------------------------------------------------------

## 检查更新：读仓库分支里的 VERSION（很轻，不下整包），与当前版本对比。
func check() -> Dictionary:
	if busy:
		_patch({"ok": false, "error": "正在处理上一次的更新请求"})
		return last
	var info := _parse_repo(repo())
	if info.is_empty():
		_patch({"ok": false, "checking": false, "error": "还没有配置仓库地址：在「安装更新」里填 GitHub / Gitee 仓库地址（owner/repo 也可以）"})
		return last
	busy = true
	cancel_requested = false
	var kind := str(info["kind"])
	var slug := str(info["repo"])
	var refs: Array = [branch()] if branch() != "" else REF_CANDIDATES.duplicate()
	_patch({"checking": true, "ok": true, "error": "", "repo": repo(), "kind": kind, "remote": "", "has_update": false,
		"note": "正在读取仓库的 %s …" % VERSION_FILE})
	var found_ref := ""
	var remote := ""
	var tried: Array[String] = []
	for r in refs:
		if cancel_requested:
			break
		var ref := str(r).strip_edges()
		if ref == "" or ref in tried:
			continue
		tried.append(ref)
		var got: Dictionary = await _fetch_text(_raw_url(kind, slug, ref, VERSION_FILE), 256 * 1024)
		if bool(got.get("ok", false)):
			found_ref = ref
			remote = str(got.get("text", "")).strip_edges().split("\n")[0].strip_edges().trim_prefix("v")
			break
	_patch({"checking": false})
	if found_ref == "":
		busy = false
		_patch({"ok": false, "remote": "", "has_update": false, "ref": "",
			"error": "读不到仓库的 %s（确认仓库地址、分支与是否公开；已探测：%s）" % [VERSION_FILE, "、".join(tried)]})
		return last
	busy = false
	var changed: bool = remote != "" and remote != Version.VERSION
	_patch({
		"ok": true,
		"error": "",
		"ref": found_ref,
		"remote": remote,
		"has_update": changed,
		"note": ("发现新版本 %s（当前版本 %s）· 分支 %s" % [remote, Version.text(), found_ref]) if changed else ("已是最新版本 %s（分支 %s）" % [remote, found_ref]),
	})
	if changed:
		var cl: Dictionary = await _fetch_text(_raw_url(kind, slug, found_ref, "CHANGELOG.md"), 2 * 1024 * 1024)
		if bool(cl.get("ok", false)):
			_patch({"note_text": _changelog_excerpt(str(cl.get("text", "")), remote)})
	return last


## CHANGELOG 里对应版本那一节（最多 30 行），给设置页显示「这次更新有什么」。
func _changelog_excerpt(text: String, ver: String) -> String:
	var out: Array[String] = []
	var grabbing := false
	for raw in text.split("\n"):
		var l := str(raw)
		if l.begins_with("## "):
			if grabbing:
				break
			var head := l.trim_prefix("## ").replace("[", "").replace("]", "").replace("v", "").strip_edges()
			if head.begins_with(ver):
				grabbing = true
		elif grabbing and out.size() < 30:
			out.append(l)
	return "\n".join(out).strip_edges()


func _tmp_zip() -> String:
	var d := OS.get_user_data_dir().path_join("tablet_forge/update_tmp")
	DirAccess.make_dir_recursive_absolute(d)
	return d.path_join("repo.zip")


# ---------------------------------------------------------------------------
# 安装更新
# ---------------------------------------------------------------------------

## 下载归档 → 解压 → 备份 → 覆盖 res://addons/ → 记录待重启；失败按备份回滚。
func install() -> Dictionary:
	if busy:
		_patch({"ok": false, "error": "正在处理上一次的更新请求"})
		return last
	var info := _parse_repo(repo())
	if info.is_empty():
		_patch({"ok": false, "error": "还没有配置仓库地址"})
		return last
	var kind := str(info["kind"])
	var slug := str(info["repo"])
	var ref := branch()
	if ref == "":
		ref = str(last.get("ref", ""))
	if ref == "":
		for r in REF_CANDIDATES:
			var probe: Dictionary = await _fetch_text(_raw_url(kind, slug, str(r), VERSION_FILE), 256 * 1024)
			if bool(probe.get("ok", false)):
				ref = str(r)
				break
		_patch({"ref": ref})
	if ref == "":
		_patch({"ok": false, "error": "找不到可用分支（在「分支」里填 main / master 也可以）"})
		return last
	busy = true
	cancel_requested = false
	_patch({"checking": true, "ok": true, "error": "", "repo": repo(), "kind": kind, "note": "正在下载仓库归档（%s 分支）…" % ref})
	var tmp := _tmp_zip()
	var dl: Dictionary = await _fetch(_archive_url(kind, slug, ref), tmp)
	if not bool(dl.get("ok", false)):
		busy = false
		_patch({"checking": false, "ok": false, "error": "下载失败：" + str(dl.get("error", "未知错误"))})
		return last
	var body_size: int = FileAccess.get_size(tmp)
	if body_size > MAX_ZIP_BYTES:
		busy = false
		_patch({"checking": false, "ok": false, "error": "归档过大（%d MB）" % int(body_size / 1024 / 1024)})
		return last
	_patch({"note": "正在解压并安装…"})
	# _install_from_zip 是同步函数（ZIPReader 读完即写盘），这里不能 await 非协程值
	var res: Dictionary = _install_from_zip(tmp, ref)
	busy = false
	DirAccess.remove_absolute(tmp)
	return res


func _install_from_zip(zip_path: String, ref: String) -> Dictionary:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		_patch({"checking": false, "ok": false, "error": "无法打开下载的 zip（可能仓库地址不对或被限流）"})
		return last
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "").replace("-", "").replace(" ", "")
	var backup := OS.get_user_data_dir().path_join("tablet_forge/update_backup/" + stamp)
	var wanted: Array = []
	var total := 0
	var archive_ver := ""
	for e in zr.get_files():
		var p := str(e).replace("\\", "/")
		if p.ends_with("/") or p.begins_with("__MACOSX/") or p.get_file() == ".DS_Store":
			continue
		if p.contains("..") or p.contains(":") or p.begins_with("/"):
			zr.close()
			_patch({"checking": false, "ok": false, "error": "压缩包里含非法路径：" + p.left(90)})
			return last
		var rel := _strip_root(p)
		# 根目录 VERSION 不进 addons/，单独读出来用作安装后的真实版本号
		if rel == VERSION_FILE:
			archive_ver = zr.read_file(str(e)).get_string_from_utf8().strip_edges().split("\n")[0].strip_edges().trim_prefix("v")
			continue
		if not rel.begins_with(PREFIX):
			continue
		wanted.append({"entry": str(e), "rel": rel})
		total += 1
		if total > MAX_FILES:
			break
	if wanted.is_empty():
		zr.close()
		_patch({"checking": false, "ok": false, "error": "归档的 addons/ 目录是空的 —— 这个仓库看起来不是像素工坊"})
		return last
	var changed: Array = []
	var created: Array = []
	var failed := ""
	for idx in range(wanted.size()):
		if cancel_requested:
			failed = "已取消安装"
			break
		var item: Dictionary = wanted[idx]
		var rel := str(item["rel"])
		var data: PackedByteArray = zr.read_file(str(item["entry"]))
		if data.size() > MAX_UNZIP_BYTES:
			failed = "文件过大：" + rel
			break
		var res_path := "res://" + rel
		if FileAccess.file_exists(res_path) and FileAccess.get_file_as_bytes(res_path) == data:
			continue
		# 备份结果："" = 新文件（原来不存在，回滚时删除）；"ok" = 已备份；其它 = 备份失败原因
		var had: String = _backup_file(res_path, backup)
		if had != "" and had != "ok":
			failed = had
			break
		var werr := _write_res_file(rel, data)
		if werr != "":
			failed = werr
			break
		changed.append(rel)
		if had == "":
			created.append(rel)
		progress.emit(idx + 1, total, rel)
		if idx % 8 == 0:
			_patch({"note": "正在写入 %d/%d …（%s）" % [idx + 1, total, rel]})
	zr.close()
	if failed != "":
		var rolled := _restore_backup(backup, changed, created)
		_patch({"checking": false, "ok": false,
			"error": "安装中断：%s%s" % [failed, "（已回滚 %d 个文件）" % changed.size() if rolled else "（回滚未完成，备份在 %s）" % backup],
			"note": ""})
		return last
	# 以归档里的 VERSION 为准（万一检查后仓库又推了新提交，装完显示的就是真实落盘版本）
	var remote := archive_ver if archive_ver != "" else str(last.get("remote", ""))
	if remote == "":
		remote = ref
	var restart_needed := _needs_restart(changed)
	_patch({
		"checking": false,
		"ok": true,
		"error": "",
		"installed": changed.size() > 0,
		"restart": restart_needed,
		"updated": changed.size(),
		"backup": backup,
		"note": ("已更新 %d 个文件（%s → %s）· 请重新载入工程生效" % [changed.size(), Version.text(), "v" + remote])
		if changed.size() > 0 else "已经是最新，没有文件变化",
	})
	_set_cfg("pending", {"from": Version.VERSION, "to": remote, "ref": ref, "files": changed, "backup": backup,
		"at": int(Time.get_unix_time_from_system())})
	_log({"from": Version.VERSION, "to": remote, "ref": ref, "files": changed.size(), "backup": backup})
	if not changed.is_empty():
		app.notify_files_changed()
	installed.emit(last)
	return last


## 归档顶层通常有一层 "仓库名-分支/"，去掉它得到工程内相对路径。
func _strip_root(p: String) -> String:
	var segs: Array = p.split("/")
	if segs.size() > 1 and str(segs[0]) != "addons":
		return "/".join(segs.slice(1, segs.size()))
	return p


func _needs_restart(changed: Array) -> bool:
	for rel in changed:
		var r := str(rel)
		if r.ends_with(".gd") or r.ends_with("plugin.cfg") or r.ends_with(".godot"):
			return true
	return false


## 备份原文件：返回 "" 表示原本不存在（新文件），"ok" 表示备份成功，其它为错误原因。
func _backup_file(res_path: String, backup_dir: String) -> String:
	if not res_path.begins_with("res://addons/"):
		return "拒绝备份越界路径：" + res_path.left(80)
	if not FileAccess.file_exists(res_path):
		return ""
	var data := FileAccess.get_file_as_bytes(res_path)
	var dst := backup_dir.path_join(res_path.substr("res://".length()))
	DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return "无法备份原文件（错误码 %d）：%s" % [FileAccess.get_open_error(), res_path]
	f.store_buffer(data)
	f.close()
	return "ok"


## 回滚：有备份的写回原文件；本次新增的文件（created）直接删除，避免残留半套插件。
func _restore_backup(backup_dir: String, changed: Array, created: Array = []) -> bool:
	var ok := true
	# 本次新增的文件直接删除（不管是否出现在 changed 里），避免残留半套插件
	for rel_new in created:
		var abs := ProjectSettings.globalize_path("res://" + str(rel_new))
		if FileAccess.file_exists(abs) and DirAccess.remove_absolute(abs) != OK:
			ok = false
	for rel in changed:
		var r := str(rel)
		if r in created:
			continue
		var src := backup_dir.path_join(r)
		if not FileAccess.file_exists(src):
			ok = false
			continue
		if _write_res_file(r, FileAccess.get_file_as_bytes(src)) != "":
			ok = false
	return ok


func _write_res_file(rel: String, data: PackedByteArray) -> String:
	if not rel.begins_with(PREFIX) or rel.contains("..") or rel.begins_with("/"):
		return "拒绝写入越界路径：" + rel.left(80)
	var abs := ProjectSettings.globalize_path("res://" + rel)
	DirAccess.make_dir_recursive_absolute(abs.get_base_dir())
	var f := FileAccess.open(abs, FileAccess.WRITE)
	if f == null:
		return "无法写入 %s（错误码 %d；平板端 APK 内 res:// 只读时需重新打包，或在桌面端更新后同步回来）" % [rel, FileAccess.get_open_error()]
	f.store_buffer(data)
	f.close()
	if data.size() > 0 and FileAccess.get_size(abs) != data.size():
		return "写入后大小不一致：" + rel
	return ""


func _log(entry: Dictionary) -> void:
	var p: String = app.data_dir.path_join("update_log.json")
	var arr: Array = []
	if FileAccess.file_exists(p):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(parsed) == TYPE_ARRAY:
			arr = parsed
	arr.append(entry)
	while arr.size() > 20:
		arr.pop_front()
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(arr, "  "))
		f.close()


## 当前输入是否是可识别的仓库地址。
func accepts(raw: String) -> bool:
	return not _parse_repo(raw.strip_edges()).is_empty()


## 仓库主页地址（设置页「打开仓库页」用）。
func page_url(raw: String) -> String:
	var info := _parse_repo(raw.strip_edges())
	if info.is_empty():
		return ""
	var host := "github.com" if str(info["kind"]) == "github" else "gitee.com"
	return "https://%s/%s" % [host, str(info["repo"])]


func cancel() -> void:
	cancel_requested = true
