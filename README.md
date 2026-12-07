# BattleBlitz · 回合制战棋

BattleBlitz 是一款包含主线战役与 2～4 人房间对战的战棋游戏。主客户端使用 Godot 4.7，正式战场采用可旋转的正交三维高差地图；Python 服务端统一判定战斗结果并保存进度。

当前阶段：**内部试玩 Alpha**。更新日期：2026-12-07。功能、已知缺口和最新验证以[项目状态](docs/路线/项目状态.md)为准；这不是正式发行承诺。

## 快速开始

### Windows

1. 安装 Godot 4.7 与兼容 Python 环境，在项目根目录准备后端依赖：

```powershell
python -m venv game/venv
game/venv/Scripts/python.exe -m pip install -r game/requirements.txt -r game/requirements-dev.txt
```

2. 双击 `开始游戏.bat`。启动器会寻找相邻的 Godot 安装，检查本机服务；需要自行启动服务时，先备份已有正式数据库，关闭游戏后仅停止本次启动的服务。
3. 引擎未被自动找到时，明确指定路径：

```powershell
powershell -NoProfile -File tools/run_godot.ps1 -FormalGame -GodotExe '<Godot控制台程序路径>'
```

已有数据库不要直接删除。启动器的备份位于 `game/.tmp/height-demo/backups/`。首次拉取新美术后，按[客户端说明](godot-client/README.md)执行资源导入。

### 手动启动

在 `game/` 目录启动服务：

```powershell
venv/Scripts/python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

再用 Godot 打开 `godot-client/project.godot` 运行主场景。客户端默认连接 `http://127.0.0.1:8000`；联机需在设置中填写可访问的服务端地址。

服务端 `/docs` 提供接口说明，`/healthz` 提供健康检查。`/ui/` 是冻结维护的遗留网页客户端；当前试玩请使用 Godot 客户端。

## 玩法与内容

- 16 类兵种、6 名英雄，物理与魔法属性、反击、士气、技能和异常状态。
- 高差影响地面移动、近战接触、高打低攻击与部分远程射程；具体以[高差规则配置](game/config/elevation_rules.json)为准。
- 建筑占领、收入、招募、指挥官能力，以及英雄和佣兵两条成长路线。
- 6 个正式主线章节共 16 场战斗；内容存在不等于已完成全章通关验收。
- 53 张根目录内置地图；其中 39 张尚依赖旧式默认阵容补全，详见[项目状态](docs/路线/项目状态.md)。
- 房间与 AI、存档恢复、地图编辑器。大厅选图使用二维部署预览，正式战场和编辑器使用高差三维地图。

## 验证

```powershell
# 在 game/ 中运行后端全量检查
venv/Scripts/python.exe -m pytest tests -q
# 在仓库根目录运行客户端检查；godot 需替换为本机引擎程序
godot --headless --path godot-client res://tools/smoke_test.tscn
godot --headless --path godot-client --script res://tools/menu_redesign_test.gd
```

本轮整合后的结果统一记录在[项目状态](docs/路线/项目状态.md)，原始评估保留在[2026-12-07 审计](docs/维护/审计/2026-12-07-游戏开发整体评估.md)。跳过和预期失败不等于功能已通过。

## 文档导航

| 入口 | 用途 |
|---|---|
| [文档索引](docs/README.md) | 按任务寻找专题 |
| [项目状态](docs/路线/项目状态.md) | 当前能力、验收与下一步 |
| [架构](docs/架构/架构.md) | 客户端、服务端与数据关系 |
| [客户端](godot-client/README.md) | 导入资源、启动与测试 |
| [地图规范](docs/参考/地图JSON规范.md) | 地图格式与预设阵容 |
| [正式高差地图](docs/规范/正式高差地图系统.md) | 地图表现、编辑与协议 |
| [变更记录](docs/规划/CHANGELOG.md) | 项目文档变更；客户端历史见 [Godot changelog](godot-client/CHANGELOG.md) |

历史方案、审计和过程记录按日期保留，不能代替当前状态。项目文档的新增与分类遵循[存放规范](docs/规范/文档存放规范.md)。
