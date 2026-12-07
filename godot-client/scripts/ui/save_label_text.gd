extends RefCounted
## save_label_text.gd — 把后端自动存档 label 转成玩家可读文案。
##
## 背景:后端写自动存档时 label 是 f"{mainline_id}-结束" / f"{mainline_id}-准备"
## (见 game/app/routes/mainline/battle_lifecycle.py),直接显示会把内部标识符
## (如 chapter_01_steel_rebellion)暴露在存档页与自动存档 toast 上。
## 手动存档 label 由客户端生成(如「第 3 章 - 手动」),本来就是可读文案,不需要转换。


## 返回玩家可读的自动存档说明。
## label: 后端返回的原始 label;mainline_id: 该存档所属主线 id(可为空)。
static func readable_auto_label(label: String, mainline_id: String = "") -> String:
	var text := label.strip_edges()
	if text == "":
		return "自动存档"
	if text.ends_with("-结束"):
		return "章节结算后自动存档"
	if text.ends_with("-准备"):
		return "战前准备完成后自动存档"
	# 兜底:label 仍带内部 id 前缀时,只保留可读的后半段。
	if mainline_id != "" and text.begins_with(mainline_id):
		var rest := text.substr(mainline_id.length()).trim_prefix("-")
		return rest if rest != "" else "自动存档"
	return text
