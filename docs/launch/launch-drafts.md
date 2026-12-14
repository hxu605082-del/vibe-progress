# 发布文案草稿

发之前把仓库地址换好：<https://github.com/hxu605082-del/vibe-progress>

---

## Hacker News（Show HN）

**Title:** Show HN: A desktop progress bar for Claude Code and Cursor

**Body:**

I keep tabbing away while Claude Code runs a long task, then either interrupt it to check or wait blindly.

So I built a tiny WPF card that sits on the desktop and answers three questions: is it done, how far along, is it stuck?

- Three Claude Code hooks (`SessionStart`, `PostToolUse`, `Stop`) write a JSON file; the card polls it every 1.5s. No cloud, no account, no app.
- `percent` can be `null` — when the agent can't know the total, the card says "in progress" instead of inventing a number. (I argued this one out with two other models over ten rounds; the protocol is in the repo.)
- Completion flashes the taskbar and shows a 6-second toast, because you've already tabbed away.
- Drag it to a screen edge and it collapses to a 332×94 bar.
- PowerShell 5.1 + WPF only. Zero dependencies. Windows only (sorry).

What it is not: a task manager, a terminal replacement, or cross-platform. It reads one JSON file and stays out of your way.

I'd value feedback on:
- the protocol (what's missing for other agents?)
- the "honest progress" idea — is `null` the right default when an agent doesn't know the total?
- whether this is worth a Cursor/Cline integration too

Repo: https://github.com/hxu605082-del/vibe-progress

---

## V2EX（分享创造）

**标题：** 给 Claude Code 做了个桌面进度条，不用切窗口看它干到哪了

**正文：**

让 agent 跑长任务时我老是切走，然后只有两个选择：不停切回终端看，或者盲等。

做了个小工具：桌面上一张卡片，回答三件事——完了没、几成了、卡住了吗。

- 三个 Claude Code hook 自动写进度：SessionStart 拉起、PostToolUse 记工具名、Stop 标完成
- 不知道总量时 `percent` 写 `null`，显示「进行中」而不是编数字
- 完成时闪任务栏 + 右下角气泡 6 秒
- 拖到屏幕边缘收成 332×94 小条
- 纯 PowerShell 5.1 + WPF，零依赖，只读一个 JSON

只有 Windows。不联网、不要账号、不开 App。

协议和排错都在仓库里，还附了当时和另外两个模型辩论十轮的记录（为什么要删掉编辑器、为什么不做多窗口）。

仓库：https://github.com/hxu605082-del/vibe-progress

想听的意见：这个「进度条协议」还缺什么字段？有没有别的 agent（Cursor / Cline / Aider）值得接？

---

## Reddit — r/ClaudeAI

**Title:** I built a tiny always-on-top progress bar for Claude Code (Windows, PowerShell, no deps)

**Body:**

Long Claude Code runs are a black box once you tab away. I wanted to know *is it done, how far, is it stuck* at a glance, so I made a WPF card driven by three hooks.

- `SessionStart` starts it, `PostToolUse` writes the tool name + file/command, `Stop` marks it done
- `percent: null` renders "in progress" rather than a fake number
- taskbar flash + a 6s toast on completion
- drag to a screen edge → 332×94 mini bar
- zero dependencies: PowerShell 5.1 + WPF, Windows only

It's deliberately small — one JSON file, one reader, hooks as the writer. No account, no cloud, no app.

Repo (MIT): https://github.com/hxu605082-del/vibe-progress

Curious what people think about the honest-progress idea and whether the protocol is missing anything for other agents.
