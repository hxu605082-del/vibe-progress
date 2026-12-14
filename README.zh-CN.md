# vibe-progress

**一个常驻桌面的迷你进度条，给 Claude Code / Cursor 用。**

不用切窗口，余光就知道 agent 干到哪了。

[English](README.md) · [MIT License](LICENSE)

<img src="assets/demo.gif" width="300" alt="demo">

## 为什么

让 Claude Code 跑一个长任务，你切去干别的。然后只有两个糟糕选择：不停切回终端看，或者盲等。

**vibe-progress** 是桌面上的一张小卡片，三个问题一眼答完：

- **完了没？** 变绿 + 任务栏闪 3 下
- **几成了？** 大百分比 + 进度条
- **卡住了吗？** 当前步骤 + 「N 分钟未更新」

不上云、不注册、没有 App。一个 PowerShell 文件，一个 JSON，三个 Claude Code hook。

## 功能

- **装完就不用管**：`SessionStart` / `PostToolUse` / `Stop` 三个 hook 自动写进度
- **诚实的进度**：agent 不知道总量时 `percent` 写 `null`，卡片显示「进行中」而不是编一个数字
- **迷你条**：拖到屏幕边缘（≤26px）收成 332×94 小条；拖离（>60px）或双击展开
- **不挡事**：无边框置顶、可调透明度、可缩放、记住位置
- **完成有两重提醒**：任务栏闪 3 下 + 右下角气泡 6 秒（点一下回到卡片）
- **不会白屏**：半截 JSON 直接忽略并保留上一帧，冷启动有缓存兜底
- **`-Validate`**：接自己的写入器之前先校验一帧，错了会指出具体问题
- **多任务仪表盘**：JSON 里有 `tasks` 就一行一个任务
- **窗口内编辑**：右键「编辑任务」，原子写回、保留未知字段

## 安装

```powershell
git clone https://github.com/hxu605082-del/vibe-progress.git
cd vibe-progress
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` 会把三条 hook 合并进 `~/.claude/settings.json`（先备份、保留你已有的 hook、可重复运行）。

不想装 hook 也可以直接看效果：

```powershell
powershell -File .\src\widget.ps1 -Data .\examples\v1-simple.progress.json
```

改那个 JSON，卡片 1.5 秒内更新。

## 协议（v1）

```json
{
  "v": 1,
  "title": "重构登录模块",
  "status": "running",
  "step": "抽离校验逻辑",
  "detail": "auth/validators.py",
  "percent": null,
  "updatedAt": "2026-12-14T10:02:00Z"
}
```

完整字段表和旧版 `stages` / `tasks` 写法见 [docs/protocol.md](docs/protocol.md)。

## 截图

| 进行中（未知总量） | 完成 | 迷你条 |
|---|---|---|
| ![running](assets/shot-unknown.png) | ![done](assets/shot-done.png) | ![mini](assets/shot-mini.png) |

| 步骤模式（旧格式） | 多任务 | 完成气泡 |
|---|---|---|
| ![stages](assets/shot-stages.png) | ![multi](assets/shot-multi.png) | ![toast](assets/shot-toast.png) |

## 限制

- **仅 Windows**（WPF）
- **没有背景模糊**：WPF 分层窗口只能整体透明
- **运行时是 PowerShell + WPF**：启动约 1–2 秒，不是原生程序
- 一个窗口一个进度文件；多任务靠 `tasks` 数组，不是多窗口

## 排错

见 [docs/troubleshooting.md](docs/troubleshooting.md)。常见：启动第二次会把已有窗口拉到前台；删掉 `widget_state.json` 可重置位置。

## License

MIT
