# BattleBlitz Godot 客户端

Godot 4.7 是主体验客户端。正式战场与地图编辑器使用正交三维高差舞台，大厅选图使用二维部署预览；战斗判定由 Python 服务端负责。

当前功能与验收：[项目状态](../docs/路线/项目状态.md)。系统分层：[架构](../docs/架构/架构.md)。历史版本：[客户端变更记录](CHANGELOG.md)。

## 运行

推荐从仓库根目录运行 `开始游戏.bat`，或明确指定 Godot 程序：

```powershell
powershell -NoProfile -File tools/run_godot.ps1 -FormalGame -GodotExe '<Godot控制台程序路径>'
```

手动启动时，先按[根目录说明](../README.md)运行 Python 服务，再用 Godot 导入本目录的 `project.godot`。主场景为 `res://scenes/main.tscn`。

客户端默认连接 `http://127.0.0.1:8000` 和 `ws://127.0.0.1:8000`，可在设置中更改地址。个人配置保存在 Godot 的 `user://battleblitz.cfg`；不要把个人配置提交到仓库。

## 更新美术后的首次导入

先正常关闭本项目正在运行的 Godot 编辑器及客户端，再执行：

```powershell
# 在仓库根目录执行；godot 替换为实际程序路径
godot --headless --editor --path godot-client --quit
```

运行资源在 `assets/`，导入缓存 `.godot/` 可重新生成，不提交。原始图片需要入库，不能只提交本机 `.ctex` 缓存。

## 检查

默认按改动范围运行相关专项，不必每次执行全部检查或全量后端测试。菜单改动检查对应菜单流程，贴图改动需核对真实渲染效果；发布、共享规则变动和大型重构时再评估扩大范围。具体安排见[下一阶段任务与增量验证](../docs/superpowers/plans/2026-12-07-下一阶段任务与增量验证.md)。

```powershell
godot --headless --path godot-client res://tools/smoke_test.tscn
godot --headless --path godot-client --script res://tools/menu_redesign_test.gd
godot --headless --path godot-client res://tools/menu_management_test.tscn
```

[中文扫描](tools/check_chinese_ui.py)可用 Python 运行，但当前含品牌名、快捷键及内部字段的疑似误报，也仍存在实际混用文字；退出失败不能直接等同于全部匹配均是用户可见问题。

需要运行真实后端的专项：

```powershell
godot --headless --path godot-client res://tools/entry_flow_e2e.tscn
godot --rendering-method gl_compatibility --path godot-client res://tools/landscape_hud_e2e.tscn
```

上述专项可能创建测试房间、档案或地图，请配合独立验收数据库运行。完整通关、购买与装备写入、跨设备联机不由基础检查代替。

## 专题

- [正式高差地图系统](../docs/规范/正式高差地图系统.md)
- [客户端后端接口](../docs/参考/Godot客户端后端接口.md)
- [UI 验收标准](../docs/validation/godot-ui-scorecard.md)
- [菜单改版记录](../docs/superpowers/plans/2026-11-24-premium-ui.md)

移动端、网页导出及公网部署尚无本轮验收结论。
