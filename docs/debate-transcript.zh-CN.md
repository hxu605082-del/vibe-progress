# 浮窗 skill · GLM × Kimi 十轮辩论

生成于 2026-12-14 16:22


## 第 1 轮 · 这个工具的核心价值是什么？如果只能保留一个功能，留哪个？

**GLM-5.4**

【判断】核心价值：让 vibe coder 敢切走——把「agent 跑到哪了」变成余光可见，完成时把人拉回来。只留一个功能：边缘停靠迷你条(标题+百分比+细条)，1.5s 轮询作为它的生命线一并保留。

【理由】
1. 删减法验证：删「编辑任务」→退回改 JSON 文件，损失小；删多任务仪表盘→一次盯一个任务；删迷你条→浮窗常驻碍事，用户手动关掉，工具归零。唯一不可删的是「能全天挂在屏幕边缘的进度条」。
2. 场景倒推：发起长任务后切窗干别的，回看需求只有两个——完了没、几成了。332×94 恰好承载；步骤列表、副标题、划线都是展开态的次要信息，透明度/缩放是装饰。
3. 落地：迷你态应是默认形态而非触发态。JSON 加 `"mode": "mini"` 默认值，首次启动即入迷你态；日志埋点记录 mini/full 停留时长占比，若 mini<70% 则本判断不成立，下轮我认输并改留「大百分比+done 自动关窗」。

**Kimi-K3**

补充：核心价值不是“任务管理”，而是把 Agent 的黑盒执行变成**余光可读的等待/干预信号**，让用户不必切回终端就知道在做什么、做到哪、是否卡住。

只保留：**只读 JSON、1.5 秒轮询的单任务进度浮窗**，UI 仅标题、当前步骤、百分比；多任务、编辑写回、缩放、吸附全删。最小协议固定为：
```json
{"title":"构建","currentStep":"运行测试","percent":65,"updatedAt":"..."}
```
验收标准：用户不看终端，2 秒内能回答上述三问；半写入或 JSON 解析失败时保留最后一帧，连续 60 秒无更新仅标灰提示“可能卡住”，不清空、不重建窗口。

不保留「编辑任务」：它与 CLI 同时写 JSON，必须额外处理锁、冲突和步骤 ID，且把工具从低干扰显示器变成高维护编辑器。迷你条只降低干扰，多任务只扩大展示范围，都不产生核心信号。


## 第 2 轮 · 哪些功能该直接删掉？哪些是伪需求？给出删除清单和理由。

**GLM-5.4**

【判断】同意 Kimi：编辑任务、多任务、缩放该删；反对删吸附。另补三刀。

【理由】删除清单：
1. 编辑任务（约 300 行）：伪需求。任务由 agent 写 JSON，用户不会在 94px 高的浮窗里手搓步骤；写回还要和 CLI 抢文件锁、管步骤 ID。JSON 改纯只读。
2. 多任务仪表盘（约 150 行）：伪需求。agent 串行执行，tasks 数组存在时只渲染 updatedAt 最新一条即可。
3. 拖角等比缩放（约 80 行）：改固定两档——mini 332×94、full 420×360。DPI 感知已覆盖分辨率差异，自由缩放只剩文字模糊一种产出。
4. 透明度滑杆：收敛为右键三档 70/85/100，删滑杆控件和持久化字段。
5. widget.pid：Local 互斥锁已保证单实例，pid 文件是冗余状态，崩溃后还留僵尸文件。
6. 完成步骤划线：只留当前行高亮。划线信息增量≈0，却多维护一个 visual state。

【反对删吸附】无吸附则浮窗遮挡编辑器，用户手动关窗——正是第 1 轮论证的归零路径。mini 是默认形态，拖到边缘是展开后收回 mini 的唯一入口，删吸附等于删 mini。

**Kimi-K3**

【补充】GLM 对迷你条的判断成立，我修正上轮：留迷你形态，删吸附手势。删除清单：

1. **编辑及写回**：JSON 只能由 agent/CLI 单写；浮窗以 `FileShare.ReadWrite` 只读打开，删 Save，免锁、步骤 ID、冲突。
2. **多任务仪表盘**：`tasks` 仅取 `updatedAt` 最新的非 done 项，全 done 取最新项；余光不需要总览。
3. **缩放、透明度**：固定宽 332、`Opacity=1`；DPI 感知已解决清晰度。
4. **副标题、步骤列表/划线**：完整态也只有标题、当前步骤、百分比、细条；步骤增删不代表进度。
5. **26/60px 吸附状态机**：默认 mini，双击标题栏切换；拖动只移动，防误收。
6. **done 自动关窗**：绿边显示“完成”，继续轮询，等新任务或手关；秒关会丢完成信号。
7. **`widget.pid`**：只留 Local 互斥锁，陈旧 pid 会误判。

保留拖动、1.5s 轮询、坏帧沿用上一帧、60 秒标灰、failed 红边。


## 第 3 轮 · 数据协议（title/subtitle/stages/tasks/percent/status/detail）有什么设计缺陷？该怎么改？

**GLM-5.4**

【判断】补充：把我上轮的最小协议定成可校验条文，修六处缺陷。

1. **双数据源**：percent 与 stages 推导值可矛盾（3/5 却写 75%）。改：percent 唯一权威且为 number；stages 已删，冲突随之消失。
2. **status 开放枚举**：agent 写 "completed" 则绿边永不触发；PowerShell `-eq` 又默认不区分大小写，行为靠运气。改：封闭三值 running|done|failed，`switch -CaseSensitive` 解析，未知值按 running 并沿用上一帧。
3. **updatedAt 无时区**：裸时间被按本地解析，agent 写 UTC 则超时判断偏 8 小时。改：强制 ISO8601 带 Z，`[DateTimeOffset]::Parse` 转 UTC 比对；字段缺失回退文件 LastWriteTimeUtc。
4. **无写入契约**：读到半截 JSON 是协议缺陷不是解析缺陷。条文：agent 单写者、临时文件 + `[IO.File]::Replace` 原子替换、每次整文档覆写、UTF-8 无 BOM。
5. **弱类型无防御**：percent 可能是 "65%"、-5、120、null。统一 `[double]::TryParse` + clamp 到 0~100，失败沿上一帧；字段存在性用 `$PSObject.Properties.Name -contains` 判断，根治 `@($null).Count=1`。
6. **tasks 双形态**：单/多任务两套解析路径是仪表盘复杂度之源。tasks[] 仅作兼容输入：取 updatedAt 最新的非 done 项映射到统一 schema，全 done 取最新项；浮窗内只有一种任务对象，一套渲染。

Schema（五字段全必填）：
```json
{"title":"构建","currentStep":"跑测试","percent":65,
 "status":"running","updatedAt":"2026-12-14T08:03:00Z"}
```

验收用例：percent="70%"→显示 70；percent="abc"→沿上一帧；status="Done"→按 running；done 后 updatedAt 变新且 status=running→清绿边视为新任务；subtitle/detail/stages 出现→静默忽略不报错。

**Kimi-K3**

补充：同意只读、单任务。现协议用字段存在性切换 UI，且 `stages/tasks/percent/status` 多源表示进度，空值语义不明。固定为 v1 单根对象：

`{"v":1,"id":"b7","title":"构建","status":"running","percent":65,"step":"测试","detail":"12/20","updatedAt":"2026-12-14T08:00:00Z"}`

删 `subtitle/stages/tasks`；`step/detail` 可空，不从步骤推算百分比。`status` 仅 `queued/running/done/failed`；`percent` 只能是 `null` 或 0–100 整数，`null` 显示不确定条，`done` 必须 100，`failed` 保留最后值。`updatedAt` 必须 UTC，超 60 秒标灰；`id` 变化才重置任务。

缺必填字段、`v!=1`、类型或枚举非法即整帧拒绝，沿用上一好帧，不再做数组计数或模式猜测；写方用临时文件原子替换。


## 第 4 轮 · 最可能导致崩溃、白屏或数据损坏的三条路径是什么？

**GLM-5.4**

【判断】补充。已修的坑不再谈，剩下三条路径全在读方与运行时，各对应一种故障：

**1. 数据损坏：读句柄锁死原子替换。** `ReadAllText`/`Get-Content` 默认 FileShare.Read 打开，撞上 agent 的 `[IO.File]::Replace` 即抛 IOException；agent 若兜不住降级直写，就产出半截 JSON。落地：`[IO.FileStream]::new($p,'Open','Read',[IO.FileShare]'ReadWrite,Delete')` 整读即关；打开失败跳过本轮，沿上一帧。

**2. 白屏：tick 异常杀死调度器。** 文件被删或半截 JSON 使 ConvertFrom-Json 抛错，WPF 无 DispatcherUnhandledException 处理器时进程僵死且不再刷新。落地：tick 全体 try/catch，解析加 `-EA Stop`；连续 3 次失败置灰标题「等待数据」，永不重建控件。

**3. 崩溃：abandoned 互斥锁。** 上次崩溃后锁被弃，重启 `WaitOne()` 抛 AbandonedMutexException，不捕获则窗口永不出现——用户感知为「彻底打不开」。落地：`try{$m.WaitOne()}catch [System.Threading.AbandonedMutexException]{}`，该异常抛出时所有权已获得，吞掉继续。

验收：另起进程循环 Replace 该 JSON 100 次，浮窗不白屏、每帧可解析。

**Kimi-K3**

补充：三条高危路径；原子写只防半截文件，不防覆盖。

1. **损坏｜陈旧读改写**：浮窗用1.5秒前快照保存，覆盖 agent 新写的 `status/percent/tasks`，还会丢未知字段。应 CLI 单写；若留编辑，加载记 SHA-256，保存前重读比对，不同拒绝，tmp 同目录 `Flush(true)` 后 `File.Replace`。
2. **崩溃｜轮询重入、跨线程碰 WPF**：`Timers.Timer`/Runspace 回调直接改控件或 `Close()` 会抛异常，慢 IO 又触发下一 tick。只准一个在飞读；后台产快照，UI 全走 `Dispatcher.InvokeAsync`，关窗后丢弃回调。
3. **白屏｜坏帧清空 UI**：替换间隙文件不存在/半 JSON，或 `tasks=$null` 被 `@($null).Count` 误判，随后置空 `DataContext`、切空仪表盘。坏帧不改视觉树，保留最后好帧；显式判 `$null`/`.Count`，60秒仅标灰。

验收：合法/截断/删除帧每100ms轮换30分钟，未处理异常0、UI不清空、写方字段零丢失。


## 第 5 轮 · 拖动、缩放、停靠、编辑、右键菜单——这套交互模型有没有互相打架的地方？该怎么理顺？

**GLM-5.4**

## 第 5 轮 · 交互模型互相打架的地方？怎么理顺？

**GLM-5.4**

【判断】同意 Kimi 第 2 轮删吸附，收回我的拖边收合/拖离展开：mini 从左缘拖往右缘必经屏中，位移被形态劫持（先展开再收合）。编辑、缩放已删，剩余交互定为三通道互斥：**拖动只改坐标、双击只切形态、右键只出菜单**。

1. 菜单砍到两项：迷你/展开、退出；透明度全删（认 Kimi）——60% 下 12px 百分比在杂色背景不可读，与余光可读冲突。
2. 删 26/60px 阈值，mode 单独持久化，启动还原。
3. 形态切换后钳制：展开 420×360 若溢出 WorkingArea（`Screen.FromHandle`，排除任务栏）则先平移入屏再显示。

**Kimi-K3**

【补充】通道分离成立，WPF 实现层还有两处打架：

1. `DragMove()` 若在 MouseLeftButtonDown 里调用会吞掉第二次点击，ClickCount 永远到不了 2，双击切换失效。顺序必须是：Down 中 `ClickCount==2` → 切换并 return；MouseMove 中 `LeftButton==Pressed` 且位移 > `SystemParameters.DragSize` 才调 DragMove()；根容器 `Background=Transparent` 保证整面命中。
2. 坐标持久化要屏外回收：拔显示器/改分辨率后窗口「消失」，用户感知为打不开。启动遍历 `Screen.AllScreens` 的 WorkingArea 验证存的 Left/Top，全不符则落主屏右下、留 8px 边距。

验收：脚本模拟 500 次「拖动后立刻双击」，形态误切 0 次；改分辨率重启，窗口必在屏内。

**Kimi-K3**

【补充】有，且不是调阈值能解决：缩放在边缘松手会误停靠；迷你条只想换位，拖离60px却展开；编辑中收到done会关窗丢输入。

按只读、单写者协议，删编辑/写回、角缩放和26/60px吸附，状态只留`Mini/Full × Idle/Dragging`：
- `ResizeMode=NoResize`，仅28px标题栏可拖；位移≥4px才`DragMove()`，拖动后的双击作废。轮询只改文本、进度、边框，不改`Bounds`、不重建控件。
- 双击标题栏切换332×94/420×160；保存`FullBounds`，还原时clamp到`WorkArea`，不自动展开或关窗。
- 右键仅“迷你/展开、退出”；菜单打开时继续轮询，done/failed只改边框。

验收：四边各松手50次零误停靠；拖动后双击100次零误切换；编辑冲突路径从代码中消失。


## 第 6 轮 · 给 5 条具体到数值的视觉改进（字号/间距/颜色/动效时长），并说明为什么值得改。

**GLM-5.4**

【判断】同意 Kimi 的 full 420×160——步骤列表已删，360 是为列表留的高度，不必争。视觉 5 条：

1. **文本渲染**：根元素加 `TextOptions.TextFormattingMode="Display"`、`UseLayoutRounding="True"`、`SnapsToDevicePixels="True"`。WPF 默认 Ideal 模式让 12~13px 字发虚，是「看着廉价」的第一根源，一行 XAML 落地。

2. **字号**：percent mini 态 24px Semibold、full 态 48px；标题 13px Regular、前景 #FFFFFF 70% 透明。依据：13px 是 Display 模式下不糊的下限；24px 是 94px 高度内「标题+数字+条」共存的下限，再小余光认不出数字轮廓。

3. **进度条**：高 4px（full 6px）、圆角 2px、轨道 #FFFFFF 14%、填充 #7CB8FF。不用绿色——绿已定义为 done 边框语义，条快满≠完成，同色会误读。宽度变化做 300ms EaseOut 动画，数字瞬变不滚（滚数字运动模糊反而难读）；余光对运动敏感，纯跳变易被漏看。

4. **状态边框**：常驻 2px #FFFFFF 20%；done 换 #22C55E、failed 换 #EF4444，色变过渡 200ms。厚度恒定 2px 只换色，避免 1→2px 切换引发内容位移抖动。超 60s 无更新：文字 Opacity 降 0.55、边框 #9CA3AF。

5. **间距**：mini padding 上下 10/左右 12，标题与条间距 8px，percent 右对齐且与条右端对齐。数值验证：94−20=74px，13+8+4+8+24=57，余 17px 呼吸；full 420×160 padding 16，同构放大。

验收：截图 125%/150% 缩放下 13px 文字边缘无灰阶晕染；done 时内容零位移。

**Kimi-K3**

补充：不改尺寸和视觉树，只调五项：

1. `Segoe UI`：迷你标题13px/600、百分比20px/600，完整态步骤13px；标题/步骤省略号截断，长文不挤掉百分比。
2. 迷你内边距12px、标题距轨道8px，轨道高6px/圆角3px；完整态内边距16px、行距10px，减少拥挤并留拖动空白。
3. 底`#181A1F`，主/次字`#F5F7FA`/`#B8C0CC`，轨道`#343943`、进度`#4C8DFF`；次字对比度约9.5:1，余光可读。
4. done/failed用2px `#22C55E`/`#F04444`边框，步骤位显示“完成/失败”；running超60秒用`#F59E0B`提示“可能卡住”，避免只靠红绿。
5. 仅条宽做180ms `CubicEase(EaseOut)`，数字立即更新；形态切换0ms、禁闪烁，柔化跳变且不延迟状态。

验收：150% DPI、40字符标题时，仅标题省略，百分比完整。


## 第 7 轮 · 多任务该用单窗口仪表盘，还是每个任务一个独立小窗？给出取舍和推荐。

**GLM-5.4**

【判断】反对每任务一窗，选单窗口；且依第 2/3 轮共识，列表只在展开态渲染，mini 态仍是单任务。

【理由】
1. 独立小窗的代价是乘法：每窗各存坐标/形态、各做回屏 clamp，互斥锁改按任务命名、abandoned 处理×N。致命点：WPF 新建 Window 默认 `ShowActivated=true`，agent 每加一个任务抢一次焦点、打断打字——与「余光可见、不抢注意力」的定位直接冲突。
2. 单窗落地：一个 ItemsControl，行高 32px（13px 标题截断＋右对齐 percent＋4px 条），420×160 恰容 4 行（32×4＋padding 16×2）；超 4 条按 updatedAt 取最新 4，尾行显示「+N」。
3. mini 态不渲染列表，仍只显示 updatedAt 最新的非 done 项，右上角加「2/5」角标，双击展开才见列表。
4. 排序：非 done 优先、再按 updatedAt desc；tick 只改文本与条宽，不增删行容器，沿用第 4 轮「不重建控件」原则防丢焦点。

验收：并发写 10 个任务，窗口数恒为 1、焦点丢失 0 次；展开态行数 ≤5（4＋N）。

**Kimi-K3**

【判断】反对独立小窗；必须展示多任务时选单窗仪表盘，且仅作 `tasks` 兼容态，不改默认单任务。

【理由】
1. 独立窗的收益仅是分屏摆放；代价是每个 `id` 都要管坐标、DPI、屏外回收、done 与关闭竞态。N 个窗还会分散余光，用户得先找窗。
2. 单窗的缺点是列表变长、当前任务被挤；用固定容量解决，不做滚动。快照按 `failed>running>queued>done` 排序，同级 `updatedAt` 降序，取前 4，其余显示“+N”；mini 显示首项。
3. 仪表盘固定 420×184：padding 16，4 行各 32px、间距 8px。启动即建 4 行，轮询只改文本、条宽、边框，空行 `Opacity=0`，不改 `Bounds`。全进程仅 1 个窗口、1 个 `DispatcherTimer`，每 1.5 秒读文件 1 次，任务数不增加窗口或计时器。

验收：8 个任务增删 100 次，窗口句柄恒 1、Bounds 不变、焦点不切换；20 任务时无滚动条，仅显示“+16”。


## 第 8 轮 · 一个 vibe coder 要在什么情况下才会真的把它开着？现在的设计阻碍在哪？

**GLM-5.4**

## 第 8 轮 · 什么情况下会真的开着？

【判断】补充。开着的充要条件三条：JSON 有人自动写、完成信号穿得过余光、接入零动作。现设计只是读侧显示，写侧与召回全缺。

【理由】
1. **没有写入方，最致命**。Claude/Cursor 默认不产这个 JSON；靠用户提示 agent 汇报进度，它写两步就忘，浮窗永远停在「等待数据」。落地：随包发 `install.ps1`，向 `~/.claude/settings.json` 写三 hook——SessionStart 启动浮窗（互斥锁防重）；PostToolUse 读 stdin 的 `tool_name`，按第 3 轮 v1 schema 写 step=工具名、`percent=null`（不确定条，不让 agent 编数字）；Stop 写 done/100。无 hook 的编辑器降级为 rules 文件指示 agent 按帧写。
2. **done 拉不回人**。余光对运动敏感、对 2px 色边几乎无感。落地：done 且 `!IsActive` 时调 `FlashWindowEx(FLASHW_TIMERNOFG,3,0)` 闪任务栏，同时 Opacity 1↔0.55 以 500ms 脉冲 3 次后归 1。
3. **生命周期残留**。无有效帧满 30 分钟→存坐标自动退出，下次 SessionStart 拉起，杜绝僵尸窗被手动关闭后再也不开。

【验收】装 hook 后新开会话，5s 内浮窗进程存在；Stop 前 taskbar 闪 0 次、Stop 后闪 3 次；无更新 30min+1.5s 进程退出。

**Kimi-K3**

【补充】同意单窗；只有任务运行≥60秒、用户准备切窗且结束/失败后须回来，才值得开。短任务或一直盯终端时不会开；应按需出现，不求常驻。

1. **开启/接入成本**：wrapper 负责建 JSON、进程退出写 done/failed，step 由 hook 选填；同一 id 持续 running 60 秒才启动 mini。手关记 `closedId`，同 id 不重弹。
2. **百分比造假**：agent 通常不知总量。running 且无 `completed/total` 时强制 `percent=null`，mini 显示 `step+elapsed(mm:ss)`；有总量才显示 `Floor(100*completed/total)`。
3. **切走后完成不可见**：首次 done/failed 由 wrapper 发一次 Windows Toast；启动时保存终端 `hwnd`，点击通知调 `SetForegroundWindow(hwnd)`。边框保留10秒，无新 id 则退出；Toast 接管完成信号，不再靠常驻绿边。

验收：20个短任务弹窗0次；10个长任务全自动出现；全屏下 Toast 到达10/10；无总量时非空百分比0次。


## 第 9 轮 · 窗口跑丢、双实例、数据文件损坏——这三类故障的兜底该怎么做？

**GLM-5.4**

## 第 9 轮 · 三类故障的兜底

【判断】补充。第 4/5 轮已定项（原子读、启动回屏、吞 AbandonedMutex）不重复，各类补一个运行时缺口：

1. **跑丢**：回屏只在启动做，运行中拔显示器照样丢。订阅 `SystemEvents.DisplaySettingsChanged` 触发 ClampToWorkArea；多屏负坐标合法，判定必须用 `Screen.AllScreens` 的 WorkingArea 并集，禁止 `Left>=0` 写法。

2. **双实例**：互斥锁防重复不防僵死，首实例 UI 线程挂起时，二次启动静默退出，感知即「彻底打不开」。落地：首实例 `ThreadPool.RegisterWaitForSingleObject` 监听 `EventWaitHandle("Local\Pw.Show")`；次实例抢锁失败→`Set()` 后退出；首实例收信号→`Dispatcher.InvokeAsync(()=>{Clamp();Show();Activate();})`，把第二次启动变成急救键。

3. **损坏**：「沿上一帧」在启动时失效，首帧即坏则白板。落地：每次解析成功把原帧原子写 `%LOCALAPPDATA%\Pw\last.json`，启动先读缓存再轮询；连续坏帧>3（4.5s）灰显「等待数据」；区分文件缺失（待命）与存在但解析失败（显示「数据损坏」，指向写方违约）；浮窗永不删改数据文件，守单写契约。

验收：截断 JSON 冷启动仍显示上次任务；挂起首实例 UI 线程后二次启动，窗口回前台；运行中 Win+P 切屏，1 个 tick 内窗口回屏。

**Kimi-K3**

【补充】同意 Kimi 的 wrapper 单写；三类故障都不靠 pid 或重建窗口。

1. **跑丢**：启动及 `DisplaySettingsChanged` 时，若窗口与所有 `WorkingArea` 交集均小于 64×48，就置 `Normal`，落到主屏右下、留 8px。二次启动写 `show.request`，主实例下一 tick（≤1.5s）删文件并复位。
2. **双实例**：建 UI 前 `WaitOne(0)` 获取 `Local\VibeProgress_<SID>`；已占用则走上述召回并退出。捕获 `AbandonedMutexException` 后继续持锁，退出释放，删 `widget.pid`。
3. **损坏**：JSON 限 1MiB；写方同目录 tmp、UTF-8 无 BOM、`Flush(true)`，主文件存在用 `File.Replace(tmp,json,bak)`，首次 `Move`。读方共享 `ReadWrite|Delete`；坏帧沿用好帧，仅启动无好帧时读校验通过的 `.bak`，标灰且不回写，60 秒提示；写方下一帧覆盖坏主文件。

验收：并发启动 20 次仅 1 窗；拔屏后必复位；1000 次替换夹杂截断/删除，未处理异常 0、UI 不清空。


## 第 10 轮 · 最终裁决：列出接下来必须做的 3 件事，按优先级排序，并给出验收标准。

**GLM-5.4**

【裁决】前九轮共识(单窗、只读、v1 schema、删编辑/吸附/缩放)不再复述。剩余风险按「不通电→会白屏→拉不回人」排序：

**P0 · 写入侧落地——没有写方，工具归零**
`install.ps1` 向 `~/.claude/settings.json` 写 3 个 hook：SessionStart 拉起浮窗(互斥锁防重);PostToolUse 读 stdin 的 `tool_name`,按 v1 schema 原子写 `step=工具名`、无 `completed/total` 时强制 `percent=null`;Stop 写 `done/100`。写方 tmp + `Flush(true)` + `File.Replace`,UTF-8 无 BOM。
验收：新会话启动 5s 内进程存在；跑 10 分钟任务，产出每帧通过 v1 校验(必填齐、`updatedAt` 带 Z);无总量时 `percent=null` 占比 100%。

**P1 · 读侧防白屏——数据链路一通立刻暴露**
tick 整体 try/catch,永不重建控件;`FileStream` 以 `FileShare.ReadWrite|Delete` 打开，失败跳帧沿上一帧；连续 3 帧坏(4.5s)灰显「等待数据」，区分「文件缺失」与「解析失败」；每帧成功原子缓存 `%LOCALAPPDATA%\Pw\last.json`,冷启动先读缓存；吞 `AbandonedMutexException` 继续持锁。
验收：另起进程循环 Replace 该 JSON 100 次夹杂 20 帧截断，未处理异常 0、UI 清空 0 次、焦点丢失 0 次；截断帧冷启动仍显示上次任务。

**P2 · 完成召回与退出——价值闭环**
`done/failed` 且窗口非激活:`FlashWindowEx(FLASHW_TIMERNOFG,3,0)` 闪任务栏 3 次 + Opacity 1↔0.55 脉冲 500ms×3;同 id 终态保留 10s,无新任务则存坐标退出；订阅 `DisplaySettingsChanged` 触发回屏 clamp(用 `AllScreens` 并集，禁 `Left>=0`)。
验收：Stop 后任务栏闪 3 次、前台时 0 次；done 后 10s+1.5s 内进程退出；Win+P 切屏后 1 个 tick 内窗口回到 WorkingArea。

三件做完发 v0.1;第 2 轮删除清单直接执行，不占工期。

**Kimi-K3**

【补充】召回采用 GLM 的 EventWaitHandle，弃 show.request。

1. **P0 接写侧**，无写方则永远「等待数据」。install.ps1 写 Claude hooks：SessionStart 拉窗、PostToolUse 写 step、Stop 写 done/100；wrapper 按退出码收尾；running≥60s 才弹 mini；无 completed/total 强制 percent=null，显示 step+elapsed。验收：新会话 5s 内进程在；20 短任务弹窗 0、10 长任务自动出现；无总量时非空百分比 0 次。
2. **P1 冻结 v1 只读协议**，删写回/吸附/缩放/pid；读共享 ReadWrite|Delete，tick 全 try/catch，坏帧沿好帧，>1MiB 拒收。验收：合法/截断/删除帧 100ms 轮换 30min，未处理异常 0、UI 不清空；1000 次原子替换零白屏。
3. **P2 召回与兜底**：done/failed 发一次 Toast，点击回终端 hwnd；吞 AbandonedMutex，二次启动 Set 事件复位；DisplaySettingsChanged 即 clamp。验收：全屏 Toast 10/10；UI 挂起后二次启动 ≤1.5s 回前台；并发启动 20 次仅 1 窗；拔屏 1 tick 内回屏。
