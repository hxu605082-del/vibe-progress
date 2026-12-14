# Protocol

The widget reads one JSON file. Everything else — hooks, scripts, other agents — writes it.

`vibe-progress` never modifies the file except from the in-window editor.

## v1 (current)

```json
{
  "v": 1,
  "id": "session-20261214",
  "title": "重构登录模块",
  "status": "running",
  "step": "抽离校验逻辑",
  "detail": "auth/validators.py",
  "percent": 38,
  "updatedAt": "2026-12-14T10:02:00Z"
}
```

| Field | Required | Type | Notes |
|---|---|---|---|
| `v` | — | number | `1`. Missing is treated as legacy. |
| `id` | — | string | Changes when a new task starts; informational. |
| `title` | ✅ | string | Card title. |
| `status` | — | `running` \| `done` \| `failed` | Defaults to `running`. Unknown values are treated as `running`. |
| `step` | — | string | Current action, shown under "当前进行". |
| `detail` | — | string | Secondary line: file path, test counts, etc. |
| `percent` | — | number \| **null** | **`null` is meaningful**: "the total is unknown". The card shows 进行中 instead of a number. |
| `updatedAt` | — | ISO-8601 UTC string | Used for the stale marker; falls back to the file's mtime. |

### Rules for writers

1. **Write atomically**: write `progress.json.tmp`, then `File.Replace` / `Move-Item -Force`.
2. **Never invent `percent`**. If you can't compute it, send `null`.
3. **Set `status` when finished** — `done` or `failed` (with an optional `error` field). Otherwise the card sits on "running" until the 5-minute stale marker appears.
4. **Scope the write in time**: operations that take minutes should be batched; `PostToolUse` is the natural cadence.
5. Unknown fields are preserved by the in-window editor — add your own (`task_id`, `cwd`, …) freely.

### Rendering semantics

| Condition | Card |
|---|---|
| `status=done` | green border; taskbar flashes 3× + 6-second toast if not focused; stays open |
| `status=failed` | red border; footer shows the reason; taskbar flashes + toast once |
| `percent=null` | big "进行中" instead of a number, bar empty |
| `running` + file older than 5 min | footer "已中断？N 分钟未更新" |
| `running` + file older than 1 min | footer "N 分钟未更新" |

> The toast and the taskbar flash only fire on the **transition** into `done`/`failed` — restarting the widget on an already-finished frame stays quiet.

## Validating a frame

```powershell
powershell -File src\widget.ps1 -Validate progress.json
```

Prints `OK  mode=v1  title=…  status=…  percent=…` and exits 0, or lists the problems (missing `title`, `percent` outside 0–100, unknown `status`, bad `updatedAt`) and exits 1. No window is opened, so it is safe in CI and in hook tests.

## Legacy profiles (still supported)

### `stages[]` — step checklist

```json
{
  "title": "重构登录模块",
  "subtitle": "3 个文件",
  "stages": [
    {"name": "读现有代码", "state": "done"},
    {"name": "抽离校验逻辑", "state": "active"},
    {"name": "补单元测试", "state": "pending"}
  ]
}
```

- `state` is one of `pending` / `active` / `done` / `skipped` (`done: true` is also accepted)
- Percentage = `done + skipped` over total
- Finished rows are struck through; the current row is highlighted

### `tasks[]` — dashboard

```json
{
  "title": "今日三件事",
  "tasks": [
    {"title": "重构登录模块", "percent": 62, "detail": "抽离校验逻辑"},
    {"title": "修 #412 内存泄漏", "percent": 30},
    {"title": "写周报", "percent": 100}
  ]
}
```

- A task may use `percent` **or** `stages[]`
- Task-level `status: "failed"` colours that row red
- The big number in the mini bar is the average of all tasks
- In-window editing is disabled in multi-task mode (saving would flatten `tasks`); edit the JSON instead

## Detection order

1. `tasks[]` present and non-empty → dashboard
2. `percent` or `step` present, no `stages` → v1 card
3. `stages[]` present → stages card
4. otherwise → "等待数据"

## Example files

| File | Shows |
|---|---|
| [`examples/v1-simple.progress.json`](../examples/v1-simple.progress.json) | v1, `percent: null` |
| [`examples/stages.progress.json`](../examples/stages.progress.json) | legacy stages |
| [`examples/multi.progress.json`](../examples/multi.progress.json) | multi-task dashboard |
