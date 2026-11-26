---
type: sprint
title: Sprint 02 — 验收
status: 已完成
created: 2026-11-25
---

# 验收

## 命令与输出

- `./Scripts/build.sh` → `built: build/WoWCreate.app`。
- `PlistBuddy -c 'Print :CFBundleShortVersionString'` → `0.2.4`。
- `./Scripts/test-classify.sh /tmp/wow-fixtures` → `9 passed, 0 failed, 0 skipped`。

## UI 实测

- 面板窗口 `480×534`，无标题栏按钮；截图确认圆角、深色背景。
- 状态行改为胶囊：浅色底（白 10%）、8pt 状态圆点、白色加粗 13pt；运行中绿点、等待/暂停橙点、停止灰点。
- 日志行改为写入时带显式属性（白 0.92 + 等宽 11pt）。此前用无属性字符串 append，
  NSTextStorage 用默认黑色渲染，这是“日志文字看不清”的真正原因。
- 选中文字属性固定为白字 + 系统选中底色，选中后不再变黑。
- `识别` / `第 N 轮` 为 `0.76` 灰阶。
- 版本三行：
  `当前  v0.2.2 · <sha> · <时间>`
  `磁盘  …  ✓ 已是最新`
  `权限  辅助功能 ✓/✗ · 屏幕录制 ✓/✗`
- 锚定：状态栏按钮未布局（`{{0,-11}}`）时拒绝锚定，改为 50ms 轮询，避免首帧闪到屏幕左缘。
- 运行期间面板 `orderFrontRegardless` 常驻；0.2.3 起任何失焦/点击都不再自动收起，仅手动关闭。
- 弹窗识别：`redRatio(DialogOk) > 0.30` 且 `brightness(NameField) < 45`；非提交触发的弹窗只关闭、不记失败。
- 拟人点击：犹豫 120–380ms；弧线 7–13 步；20% 旁移再回；25% 过冲 16px 后修正；落点 ±5px 抖动；按住 55–130ms。
- 弹窗确定改为 Enter（`KeyCodeReturn`）：录像实测 1156×748 窗口下“确定”按钮归一化 y 0.535–0.565，
  原点击点 0.5576 贴近下沿；Enter 不依赖坐标。录像手动流程为 后退×2 → 登录 → 重新连接，与回退状态机一致。

## 数字

- 分类样本 9 张，9 通过。
- 面板尺寸 480×534；垂直占屏 534/1084。

## failed / skipped

- `skipped`：真实建号端到端（需用户在 WoW 在线时执行）。
- `skipped`：签名稳定化（无可用签名证书，`security find-identity` 为 0）。
- 已知：ad-hoc 签名导致每次重建后需重新授权辅助功能/屏幕录制；本轮最后一次构建后只需授权一次。

## v0.2.5 识别与点击修正（2026-11-25）

### 问题与证据

1. 规则集界面未选中 PvP 时显示“未识别”。用户截图裁窗口后实测
   `redRatio(RuleCancel)=0.544`、`redRatio(RuleSelect)=0.000` —— 未选中时“选择”是灰色禁用态，
   原规则要求两个按钮都 >0.50，因此永不成立。
2. 命名界面未输入名字时显示“未识别”。同一方法实测
   `redRatio(BottomRight)=0.000`、`redRatio(BottomLeft)=0.570` —— “完成”在名字合法前是灰色禁用态，
   原规则要求 `BottomRight > 0.50`。
3. 牧师点击偏左。1156×748 录屏（`/Users/mt16/Desktop/录屏2026-11-25 19.03.36.mov`）帧实测
   牧师图标块 `x 0.583–0.653 / y 0.748–0.822`，中心 `(0.618, 0.785)`；
   原坐标 `x=0.5964` 落在图标左边缘内侧，叠加 ±5px 抖动即可点空。
   同一帧实测男性卡 `x 0.500–0.528 / y 0.063–0.118`，原 `x=0.4807` 实际落在“女性”卡上。

### 改动

- `FlowProfile.m` 规则集判据：`red(RuleCancel) > 0.35 && brightness(NameField) < 10`。
- `FlowProfile.m` 命名判据：`red(BottomLeft) > 0.40 && 10 < brightness(NameField) < 60 && red(DialogOk) < 0.30`。
- `FlowProfile.m` 坐标：男性 `(0.5140, 0.0880)`、牧师 `(0.6180, 0.7850)`、
  主名 `(0.3600, 0.0900)`、副名 `(0.5800, 0.0900)`（主/副名取两种窗口尺寸输入框交集）。
- `FlowEngine.m` 角色创建：性别/种族/职业改为精确点击（落点 ±2px，无过冲、无旁视）并复核再点一次；
  “自定义外观”后 5 秒未进入命名界面则回退重选职业，最多 2 次。
- `FlowEngine.m` 命名界面：非连续识别且未提交时重置步骤，避免从旧步骤继续导致跳过填写。

### 实测数字（`./Scripts/test-classify.sh /tmp/wow-fixtures`）

| 样本 | RuleCancel | RuleSelect | NameField lum | BottomLeft | BottomRight | DialogOk | 判定 |
|---|---|---|---|---|---|---|---|
| rule-set-unselected.png（用户截图） | 0.544 | 0.000 | 0.5 | 0.099 | 0.000 | 0.000 | 规则集选择 ✓ |
| naming-empty.png（用户截图） | 0.590 | 0.000 | 17.1 | 0.570 | 0.000 | 0.000 | 命名界面 ✓ |
| rule-set.png（已选中） | 0.892 | 0.885 | 0.5 | 0.372 | 0.367 | 0.057 | 规则集选择 ✓ |
| naming.png（已填名） | 0.440 | 0.466 | 18.9 | 0.875 | 0.887 | 0.000 | 命名界面 ✓ |
| failure-dialog.png | 0.440 | 0.000 | 18.9 | 0.875 | 0.000 | 0.807 | 阵营不平衡弹窗 ✓ |
| creation.png | 0.440 | 0.413 | 105.0 | 0.875 | 0.804 | 0.000 | 角色创建 ✓ |

```
PASS login / character-list / rule-set / rule-set-unselected / creation / naming / naming-empty /
     failure-dialog / back-creation / back-list / back-login
classify: 11 passed, 0 failed, 0 skipped (total 11)
```

### failed / skipped

- `skipped`：真实建号端到端（需用户在线手动跑一次）。
- 已知：窗口尺寸变化会让姓名条与图标块产生约 1%–2% 的归一化偏移（1660×1094 与 1076×718 对比实测），
  归类判据已按两种尺寸取交集验证；小图标点击用精确落点 + 复核二次点击兜底。

## v0.2.7 姓名未填入（2026-11-25 晚）

### 现象

20:04 那轮日志显示“填写主名 ask / 填写副名 timemachine”都执行了，但截图里两个输入框仍是占位符
“输入主要名字 / 输入次要名字”，`完成` 保持灰色。

### 根因（实测）

不是识别问题，是**点击落点压在了输入框外框上**。用录屏帧 `录屏2026-11-25 19.03.36.mov`（窗口 1156×748pt）
与 fixture（窗口 830×547pt）分别测量命名界面顶部姓名条：

| 来源 | 主名框 x | 副名框 x | 输入框 y |
|---|---|---|---|
| 录屏帧 t=36 | 0.265–0.492 | 0.505–0.732 | 0.077–0.115 |
| fixture naming.png | 0.278–0.458 | 0.515–0.695 | 0.090–0.134 |
| 用户截图裁切 naming-empty | 0.274–0.492 | 0.508–0.725 | 0.092–0.129 |

三个来源一致指向：框中心 y ≈ 0.106，而 v0.2.6 用的是 `y=0.090` —— 正好压在上边缘/外框上，
EditBox 没拿到焦点，随后按键全部落空。x 也没问题（框中心 x 0.368–0.383 / 0.605–0.618）。

### 改动

- `FlowProfile.m`：`FlowPointNameMain` → `(0.3720, 0.1060)`，`FlowPointNameSecondary` → `(0.6120, 0.1060)`。
- `FlowEngine.m`：填完两个名字后校验 `redRatio(BottomRight) > 0.25`（`完成` 由灰变红 = 名字真的进去了）；
  不满足就换一档 y 重新填，最多 3 次，仍失败则停止并给出明确状态“姓名未生效（“完成”未激活）”。
- `FlowEngine.m`：重试时 y 依次取 `0.106 / 0.096 / 0.116 / 0.086`，覆盖窗口比例差异。

### 数字

- 分类回归：`./Scripts/test-classify.sh /tmp/wow-fixtures` → `11 passed, 0 failed, 0 skipped`。
- 输入框实测值见上表（3 个来源）。

### failed / skipped

- `skipped`：真实建号端到端（需用户在 WoW 在线时执行；本轮未替用户点击游戏）。
- 已知：用户会频繁调整 WoW 窗口尺寸，坐标按归一化比例给出，实测在 830×547 / 935×612 / 1156×748 / 2213×1410
  四种窗口下归类判据一致；姓名框这类小控件用“完成按钮变红”做闭环校验。

## v0.2.8 — 姓名输入不生效（2026-11-25 晚）

### 结论

失败不在坐标：v0.2.7 已点框中心 `(0.372,0.106)` / `(0.612,0.106)`，点击后游戏鼠标变 I-beam，
但字符始终没进 EditBox。实测机当前输入源是 `com.apple.inputmethod.SCIM.ITABC`（简体拼音），
合成按键先被输入法接走，最符合“字段全空、`完成` 一直灰”的表现。

### 改动（`Sources/WoWCreate/FlowEngine.m`）

- 新增 `TextInputMethod`，按侵入性从低到高逐个尝试并逐个校验：
  1. `Unicode 注入`：键码 + `CGEventKeyboardSetUnicodeString`
  2. `键码直发`：v0.2.7 原有路径
  3. `⌘V 粘贴`：写剪贴板后发 keycode 9 + Command
  4. `⌃V 粘贴`：同键 + Control（WoW EditBox 两种都认）
  5. `切 ABC 后键码`：`TISSelectInputSource` 临时切到 `com.apple.keylayout.US`，输入完切回
  6. `定向进程键码`：`CGEventPostToPid`
- 校验闭环：清空字段 → 采基线截图 → 输入 → 0.34s 后再截图 → 输入框区域（`x±0.10, y±0.024`）
  像素变化率 `changeRatioInRect` ≥ `0.008` 判成功；不达标换下一种方式。
- 命中方式写入 `NSUserDefaults` 键 `wow.nameInputMethod`，下次优先使用；日志打印“方式 + 变化率”。
- 点击改为连点两次（首击可能只激活窗口）；基线在清空之后采集，避免重填同名字被判“无变化”。
- 剪贴板用完还原原内容；整体重填上限 2 次（`kMaxNamingFillRetries`）。

### 数字

- `./Scripts/build.sh` → `built: build/WoWCreate.app`（1 warning，`NSApplicationActivateIgnoringOtherApps` 弃用，既有）。
- `plutil -p build/WoWCreate.app/Contents/Info.plist` → `CFBundleShortVersionString = 0.2.8`，`CFBundleVersion = b04840f-dirty`。
- `./Scripts/test-classify.sh /tmp/wow-fixtures` → `11 passed, 0 failed, 0 skipped`。
- 输入源实测：`defaults read ~/Library/Preferences/com.apple.HIToolbox.plist AppleSelectedInputSources` → `KeyboardLayout Name = U.S.`（用户已切英文）。

### UI 实测

- 重启后 `WoWCreate` PID 95052；`tccutil reset Accessibility/ScreenCapture local.wowcreate.app` 后需用户重新勾选两项权限。

### failed / skipped

- `skipped`：真实建号端到端（用户手动执行）。成功判定仍是“提交后回到角色列表”的保守近似。
- `failed`：本轮无法从 CLI 验证按键注入（终端进程 `AXIsProcessTrusted=0`），只能由 App 自带日志回报生效方式。

## v0.2.9 — “完成”点不到 + 跳过职业选择（2026-11-25 晚）

### 用户实测日志（v0.2.8，20:51–20:53）

```
20:51:57 识别：角色创建 → 选择部落·亡灵
20:51:58 识别：非提交触发的弹窗 → 按 Enter 继续     ← 误判
20:52:02 主名：试 Unicode 注入
20:52:05 主名 ask 已填入（⌘V 粘贴 3.36%）
20:52:08 副名 timemachine 已填入（⌘V 粘贴 5.97%）
20:52:09 识别：命名界面 → 点击“完成”
20:52:21 命名界面未变化 → 重试“完成” (2/4) … (4/4)
20:53:05 提交后界面未变化，已停止
```

日志里**没有“选择牧师”这一行**：流程在选完种族后被误判成弹窗并按了 Enter，直接跳到命名界面，
所以职业根本没被选。填名本身已成功（`⌘V 粘贴 3.36% / 5.97%`，像素校验通过）。

### 根因 1：创建界面被误判成“阵营不平衡弹窗”

弹窗判据是 `redRatio(DialogOk) > 0.30 && brightness(NameField) < 45`。
用户截图里角色模型穿**红色上衣**，该区域整片红 → 命中判据 → 误按 Enter。

实测证据（`/tmp/wscan`）：

| 图 | 区域 | 红色占比 |
|---|---|---|
| creation.png（角色创建） | 部落旗帜 `0.145,0.200,0.090,0.600` | 49264 px（近满幅） |
| naming.png（命名界面） | 同上 | 0 px |

修复：`FlowClassifyScreen` 的弹窗判据追加 `redRatio(HordeBanner) < 0.20`，
创建界面有深红部落大色块 → 不再误判；命名界面无红 → 弹窗照常识别。

### 根因 2：“完成”点击落空（窗口阴影）

实测（`/tmp/wscan` + `/tmp/blobtest`）：

| 目标 | 截图内归一化中心 | 硬编码点击点 |
|---|---|---|
| 完成（naming.png） | `0.8813, 0.9364` | `0.8807, 0.9324` |
| 后退（naming.png） | `0.1180, 0.9364` | — |
| 牧师图标（用户截图2） | `0.6188`（实测列块） | `0.6180` |

坐标本身是对的，说明偏差来自**图像归一化坐标 → 屏幕坐标**这一步：
`kCGWindowBounds` 含 macOS 窗口阴影留白，而截图像素对应的是无阴影的内容区，
换算误差随 y 线性放大 —— 顶部姓名框只偏约 4pt（仍命中，名字能填进去），
底部“完成”偏约 37pt（直接落到按钮下方空白，点空）。

修复：
- `ScreenCapture.contentRectForSnapshot:` 用截图像素尺寸 ÷ 屏幕缩放 反推内容区，
  与 `kCGWindowBounds` 求差得到阴影留白并抵消（两边一致时 inset=0，行为不变）。
- `ScreenCapture.largestRedBlobCenterInRect:` 在截图里做 4 邻接连通域，取最大红块中心，
  `完成 / 自定义外观 / 后退` 一律点实测出来的按钮本体中心，不再依赖硬编码点。
  fixture 验证：naming.png 与 creation.png 均测得 `完成 (0.8813, 0.9355)`、`后退 (0.1180, 0.9355)`。
- 新增诊断日志 `/tmp/wowcreate.log`：每 15 帧记录一次 `bounds / image 尺寸 / contentRect`，
  每次红块点击记录归一化中心与全局坐标，便于事后核对。

### 数字

- `./Scripts/build.sh` → `built: build/WoWCreate.app`
- `./Scripts/test-classify.sh /tmp/wow-fixtures` → `11 passed, 0 failed, 0 skipped`
- `plutil -p build/WoWCreate.app/Contents/Info.plist` → `CFBundleShortVersionString = 0.2.9`

### failed / skipped

- `skipped`：真实建号端到端仍需用户执行；窗口阴影是否为真实偏差量，待 `/tmp/wowcreate.log` 落盘后核对。
- `skipped`：AX（辅助功能 API）读取窗口内容区作为第二来源，本轮未实现，先用图像反推法；
  若日志显示 inset 仍为 0 且点击依旧落空，再补 AX 方案。

## v0.2.10 — 弹窗关不掉导致回退卡死 + “完成”点击太轻（2026-11-25 21:20）

### 用户实测日志（v0.2.9）

```
21:19:31 识别：角色创建 → 选择牧师（复核再点一次）
21:19:33 识别：角色创建 → 点击"自定义外观"
21:19:37 "自定义外观"未进入命名界面 → 回退重选职业（第 1 次）
21:19:42 识别：角色创建 → 点击"自定义外观"
21:19:46 主名 ask 已填入（⌘V 粘贴 3.51%）
21:19:49 副名 timemachine 已填入（⌘V 粘贴 5.97%）
21:19:50 识别：命名界面 → 点击"完成"
21:20:02 命名界面未变化 → 重试"完成" (2/4)
21:20:15 命名界面未变化 → 重试"完成" (3/4)
21:20:25 阵营不平衡弹窗 → 按 Enter 关闭（第 1 次失败）
21:20:27 失败回退：等待界面切换…
21:20:50 失败回退超时（25 秒未回到登录界面），已停止
```

结论：
1. “完成”是点到了的 —— 阵营弹窗在点击后 ~35 秒才出现（服务器响应慢），中间的重试属于重复提交。
2. 真正的 bug 是**弹窗关不掉**：按 Enter 后弹窗仍在（用户 21:20:55 截图里弹窗原样还在）。
   WoW 里 Enter 是“打开聊天输入框”，Lua 弹窗不吃 Enter。弹窗不关 → 屏幕永远停在 FailureDialog →
   回退分支没有该 case → 25 秒超时停机。

### 改动

- 弹窗关闭：Enter → 点“确定”。新增 `FlowRegionDialogOkSearch` `{{0.380,0.510},{0.240,0.100}}`，
  在截图里找最大红块点其中心。
- 回退分支新增 `case FlowScreenFailureDialog`：弹窗还开着时每 3 秒重试点“确定”，且**不消耗回退步数**；
  回退超时 25 秒 → 45 秒。
- 红块点击改“稳按”：悬停 140–260ms（让游戏收到 hover）→ 按住 120–190ms → 松开。
- 提交后等待：`完成` 变灰（请求已发出）时不再连点，改为耐心等服务器 45 秒；仍是红色才重试（最多 4 次）。
- 移除已无调用方的 `pressReturnWithLabel:`。

### 实测证据（真实弹窗截图 `/tmp/wow-real-dialog.png`，由用户 21:20:55 桌面截图裁出 2167×1409）

| 目标 | 实测中心 |
|---|---|
| 确定按钮（真实截图） | `0.4995, 0.5523` |
| 确定按钮（fixture） | `0.4994, 0.5586` |
| 后退按钮（真实截图） | `0.1176, 0.9364` |
| 后退按钮（fixture） | `0.1180, 0.9355` |

真实截图里 `完成` 为灰色（禁用态）→ 红块搜索无命中 → 走区域中心兜底，符合预期。

### 数字

- `./Scripts/build.sh` → `built: build/WoWCreate.app`
- `./Scripts/test-classify.sh /tmp/wow-fixtures` → `11 passed, 0 failed, 0 skipped`
- `plutil -p build/WoWCreate.app/Contents/Info.plist` → `CFBundleShortVersionString = 0.2.10`

### failed / skipped

- `skipped`：真实建号端到端仍需用户执行。
- 说明：用户建议“完成改用 Enter”未采纳 —— WoW 中 Enter 是打开聊天输入框，命名界面按 Enter 会打聊天框而不是提交；
  失败弹窗按 Enter 无效也已被实测证实。

### 诊断日志实测（/tmp/wowcreate.log，v0.2.9 用户实测轮次）

```
21:19:49 redbutton label=识别：命名界面 → 点击"完成" normalized=0.8816,0.9350
21:19:49 redbutton global=1018.6,845.2 content=63,186 1084x705
21:22:21 geometry bounds=63,186 1084x705 image=2168x1410 content=63,186 1084x705
21:22:33 redbutton fallback label=命名界面未变化 → 重试"完成" (4/4)
```

- `bounds 1084×705` 正好等于 `image 2168×1410 ÷ 2` → **kCGWindowBounds 不含阴影**，上一轮的阴影假设被否证。
- 落点 `1018.6,845.2` 与用户桌面截图里按钮真实中心 `1018.5,845.5` 只差 0.3pt → 点击坐标精确。
- 从第一次点击（21:19:49）到阵营弹窗出现（21:20:25）约 36 秒，第二轮同样 ~39 秒 → **服务器回包要 36–40 秒**，
  期间“完成”按钮一直保持红色（不是变灰），所以旧逻辑 12 秒一次的连点只是重复提交。

据此调整：

- 提交后重试节奏 12s → 20s，最多 4 次，末次再等 40s 才判停。
- “自定义外观”跳转判失败 5s → 18s（实测这一跳要 ~13s，5s 太急会白白回退重选职业）。
- 弹窗按钮、底部按钮统一改“稳按”（先悬停 140–260ms，按住 120–190ms 再松开）。

## v0.2.12 — 红袍误判登录界面 + “完成”第一次点击被吞（2026-11-25 21:47–21:50）

### 问题 1：创建界面被识别成登录界面

用户日志：
```
21:47:27 识别：角色创建 → 选择部落·亡灵
21:47:30 识别：登录界面 → 点击"重新连接"      ← 误判
```
角色模型穿**红袍**，红色落在“重新连接”探测区 `FlowRegionLoginButton`（`0.425,0.503,0.148,0.040`）。

实测各界面 `LoginBtn` 红色占比 / `HordeBanner` 红色占比：

| 界面 | LoginBtn | HordeBanner |
|---|---|---|
| login.png / back-login.png | **0.82** | 0.00 |
| creation.png（绿袍） | 0.04 | **0.51** |
| creation-red-robe.png（真实红袍） | **0.51** | **0.49** |
| naming / rule-set / 列表 | 0.00 | 0.00 |

修复：登录判据与规则集判据都追加 `redRatio(HordeBanner) < 0.20` 护栏（创建界面有深红部落大色块，登录界面没有）。
新夹具 `creation-red-robe.png`（用户 21:47 桌面截图裁出 2167×1409，裁剪对齐校验：后退按钮 0.1181 / 完成按钮 0.8820，
与 fixture 的 0.1180 / 0.8813 一致）。

### 问题 2：“完成”第一次点击总是没反应

用户日志：
```
21:50:16 副名：试 ⌘V 粘贴
21:50:17 副名 timemachine 已填入（⌘V 粘贴 5.74%）
21:50:17 识别：命名界面 → 点击"完成"     ← 零间隔
```
副名粘贴完成到点击“完成”**间隔 0 秒**，此时游戏还在提交输入框，第一次鼠标点击被吞掉。

修复：
- 副名填完后 `namingSubmitNotBefore = now + 2.5s`，到点才允许点“完成”。
- 提交重试节奏改为 `{3s, 20s, 20s}`：第一次没反应就 3 秒后补一刀（实测第二次点击即生效），
  之后仍按服务器 36–40 秒的节奏耐心等，最多 4 次点击。

### 数字

- `./Scripts/build.sh` → `built: build/WoWCreate.app`
- `./Scripts/test-classify.sh /tmp/wow-fixtures` → `12 passed, 0 failed, 0 skipped`（新增 creation-red-robe.png）
- `plutil -p build/WoWCreate.app/Contents/Info.plist` → `CFBundleShortVersionString = 0.2.12`

### failed / skipped

- `skipped`：真实建号端到端需用户执行。

## v0.2.13 — 状态驱动重试 + 用 Enter 提交（2026-11-25 21:58）

### 用户反馈

1. “完成”“弹窗确定”要**状态驱动**：识别出没点成功就继续点，不要定时重试；要有最大次数避免死循环。
2. “完成”改用 Enter，鼠标点不靠谱。

实测日志（v0.2.12）：
```
21:58:17 主名 ask 已填入（⌘V 粘贴 3.36%）
21:58:20 副名 timemachine 已填入（⌘V 粘贴 5.74%）
21:58:23 识别：命名界面 → 点击"完成"
21:58:26 命名界面未变化 → 重试"完成" (2/4)
```
两次鼠标点击都没生效——命名输入框此时仍有焦点，第一次点击被输入框吃掉。

### 改动

- 提交尝试序列 `submitNameWithAttempt:`：奇数次 **按 Enter**（EditBox 的 OnEnterPressed，绕开鼠标），
  偶数次点击实测红块。共最多 `MaxSubmitAttempts = 6` 次，全部集中在开始后的 12 秒内。
- 判定“这次没生效”= 界面仍是命名界面 **且** “完成”仍是红色（按钮变灰 = 服务器已收到请求，此时不再点，只等到 60 秒）。
- 尝试耗尽后进入耐心等待（最长 60 秒），超时给明确停止原因，不再无限重试。
- 弹窗“确定”：每 1.5 秒点一次，最多 `MaxDialogAttempts = 5` 次；超限停止并说明原因。
- 回退时机改为**弹窗确认关闭后**（`didEnterScreen` 检测到离开 FailureDialog 时才置 `backoutActive`），
  此前是点完“确定”立刻进回退，弹窗还在就一路等到超时。
- 删除不再使用的 `submitCount` 状态。

### 数字

- `./Scripts/build.sh` → `built: build/WoWCreate.app`
- `./Scripts/test-classify.sh /tmp/wow-fixtures` → `12 passed, 0 failed, 0 skipped`
- `plutil -p build/WoWCreate.app/Contents/Info.plist` → `CFBundleShortVersionString = 0.2.13`

### failed / skipped

- `skipped`：真实建号端到端需用户执行；Enter 是否被 EditBox 消费需实机确认（若 Enter 打开聊天框，鼠标点击会在下一步把聊天框关掉，属自愈）。

## v0.2.14 — 弹窗改 Enter + 修“乱点选项菜单”误判（2026-11-25 23:54）

### 用户反馈

1. “点阵营不平衡关闭弹窗也是一直失败，也改成 enter 吧。”
2. “从进入 pvp 规则集开始到这里就乱点当中的‘选项菜单’导致出现了菜单（状态里显示当时在点选择性别）。”

### 根因（实测证据）

**误判 → 点到“选项菜单”**

- 用户 23:47:12 截图（`codex-clipboard-69bf147a`）：WoW 停在**普通服务器角色列表**页 + 弹出“游戏菜单”，状态栏显示当时在“选择男性”。
- 从截图裁出 WoW 窗口（`sips -c 1334 2048 --cropOffset 318 136`，2048×1334）后实测各探针：
  `HordeBanner=0.26/34`、`BottomRight=0.00/16`、`LoginBtn=0.42/44`。
- 旧创建界面判据只有 `redRatio(HordeBanner) > 0.20` → 角色列表页的**深红“系统公告”面板**（0.26）被当成创建界面。
- 随后 `FlowPointMale = (0.5220, 0.0900)`：在角色列表页该点正是顶部 **“选项菜单”** 标签（实测文字中心 `0.474–0.529`）→ 弹出游戏菜单。

**男性图标坐标本身就是错的**

- 创建界面顶部性别面板实测（`creation-red-robe.png` 2167×1409，左图标中心 `1028/2167 = 0.474`，右图标 `0.528`）：
  旧值 `0.522` 落在**女性图标**上。
- “规则集”文字实测跨 `0.576–0.612`，旧值 `0.6157` 压在右缘。

**弹窗计数被重置**

- `/tmp/wowcreate.log`：`23:45:43…23:45:50` 已点满 5/5，`23:46:34` 又从 `1/5` 重新开始 —— `didEnterScreen` 每次重新识别弹窗都归零计数，上限失效。

### 改动

- `FlowProfile.m`：`FlowPointMale → (0.4740, 0.0950)`；`FlowPointRuleSetTab → (0.5940, 0.0841)`。
- `FlowProfile.m`：创建界面判据追加 `redRatio(BottomRight) > 0.40`（右下红色“自定义外观”按钮），角色列表页实测 0.00 → 不再误判。
- `FlowEngine.m`：新增 `closeFailureDialogWithLabel:`，奇数次 **按 Enter**、偶数次点实测红块“确定”，间隔 1.5s，上限 `MaxDialogAttempts = 6`。
- `FlowEngine.m`：弹窗计数改为按“同一段弹窗期”累计（弹窗消失 >3s 或新一轮提交才重置），不再随重新识别归零。
- `FlowEngine.m`：红块点击加力（悬停 200–360ms、按住 160–260ms）；“规则集”标签页改精确点击。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
PASS  login.png          expected=登录界面     actual=登录界面
PASS  character-list.png expected=普通服务器角色列表 actual=普通服务器角色列表
PASS  character-list-menu.png expected=未识别界面  actual=未识别界面   ← 新夹具（角色列表+游戏菜单，旧判据会判成“角色创建”）
PASS  rule-set.png       expected=规则集选择    actual=规则集选择
PASS  rule-set-unselected.png expected=规则集选择 actual=规则集选择
PASS  creation.png       expected=角色创建     actual=角色创建
PASS  creation-red-robe.png expected=角色创建   actual=角色创建
PASS  naming.png         expected=命名界面     actual=命名界面
PASS  naming-empty.png   expected=命名界面     actual=命名界面
PASS  failure-dialog.png expected=阵营不平衡弹窗 actual=阵营不平衡弹窗
PASS  back-creation.png  expected=角色创建     actual=角色创建
PASS  back-list.png      expected=PvP 角色列表 actual=PvP 角色列表
PASS  back-login.png     expected=登录界面     actual=登录界面

classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
$ plutil -p build/WoWCreate.app/Contents/Info.plist | grep ShortVersion
  "CFBundleShortVersionString" => "0.2.14"
```

新夹具 `/tmp/wow-fixtures/character-list-menu.png` = 用户 23:47:12 截图里裁出的 WoW 窗口（2048×1334）。

### UI 实测

- 本轮为纯代码/几何改动，无新增控件；面板版本行会显示 `v0.2.14`（重启后）。
- 视口/像素级验收留待真实 WoW 跑一次（见下）。

### failed / skipped

- `failed`：无。
- `skipped`：真实建号端到端 —— 弹窗 Enter 是否被聊天框吃掉、Enter 与点击交替后能否在 6 次内关掉弹窗，需用户实机跑一次确认。

## v0.2.15 — 回退点击逐级加码（2026-11-26 00:20）

### 用户反馈

“回退的时候也出现了点击按钮没反应哦 最终超时退出点情况”（附 00:11:05 截图：停在命名/外观界面，状态“失败回退超时（45 秒未回到登录界面），已停止”）。

### 实测数据（`/tmp/wowcreate.log`）

```
00:10:09 命名界面 → 按 Enter 提交（第 1/6 次尝试）        ← Enter 提交生效
00:10:13 阵营不平衡弹窗 → 关闭（第 1/6 次尝试）→ 按 Enter   ← Enter 关弹窗生效（v0.2.14 改动见效）
00:10:18 失败回退 → 点击"后退"（剩余 2 步） normalized=0.1182,0.9350 global=189.0,782.6
00:10:21 / 00:10:25 / 00:10:28 / 00:10:31 / 00:10:34 / 00:10:37 / 00:10:40
00:10:44 / 00:10:47 / 00:10:50 / 00:10:53 / 00:10:56 / 00:11:00   ← 同一个点，同一个手势，13 次无效
00:11:02 失败回退超时（45 秒未回到登录界面），已停止
```

- 落点核对：用户截图裁出 WoW 窗口（2048×1334）实测 `BotLeft=0.97`（红色“后退”按钮）、`BotRight=0.92`（“完成”）、
  `NameField` 亮度 24（命名界面判据成立）、`DialogOk=0.00`（弹窗确实已关）。红块中心 0.1182 与按钮像素位置一致 → **坐标没问题，是手势没被游戏认**。
- 同一份日志的 00:08 轮：连点 7 次（00:08:42–00:09:04）之后界面才跳到规则集页（红块位置从 0.1182 变成 0.0723）→
  说明客户端在服务器繁忙时会滞后 20–30s 才消化积压的点击事件，不是坐标问题。

### 改动

- `postFirmClickAtPoint:attempt:`：按尝试次数逐级加码，**每级仍只发一次点击**（回退“一次点击退一步”的计数不能错乱）：
  0 标准（悬停 200–360ms / 按住 160–260ms）→ 1 加长（悬停 500–800ms / 按住 300–450ms）→
  2 先移开再移回（逼出新的 mouse-enter）→ 3 换点位（中心 ±6px）→ 4 双击（两次独立点击）。
- 各调用点传入本按钮的尝试次数：`backoutClickAttempts`（换界面即归零）、`dialogAttempts/2`、`submitAttempts/2`、`creationClicks`。
- 失败回退超时 45s → 75s。
- 诊断日志每条点击补记当时的界面判定名（`redbutton … screen=…`）。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
$ plutil -p build/WoWCreate.app/Contents/Info.plist | grep ShortVersion
  "CFBundleShortVersionString" => "0.2.15"
```

### failed / skipped

- `failed`：无。
- `skipped`：加码手势是否真能命中游戏，需用户实机再跑一次回退确认（本轮只能证明坐标与判定没问题）。

## v0.2.16 — 方案1/方案2 可切换（2026-11-26 00:35）

### 用户反馈

1. “还是不行，点很多次都不行，但是我不小心碰了一下鼠标 就后退成功了，这是为什么。目前整个流程就卡在这。”
2. 批注：把“留在命名界面重新提交”作为**方案2**，“每次可以让我选方案1还是2来进行自动化”。

### “碰一下鼠标就成功”的证据链

```
00:22:58 失败回退 → 点击"后退"（剩余 0 步） normalized=0.1182,0.9350 global=221.0,812.6
00:23:04 click level=4 … 00:23:14 click level=2 … 00:23:32 level=2 … 00:23:48 level=2   ← 加码 5 档轮着来
00:23:57 redbutton … screen=角色创建 normalized=0.1182,0.9350   ← 界面终于从命名界面切到角色创建
```

- 落点核对：用户 00:24 截图裁出的 WoW 窗口实测 `BotLeft=0.97`（红色“后退”），红块中心 0.1182 与按钮像素一致 → 坐标没问题。
- 同一落点连点 30 次无效，期间用户物理碰了一下鼠标，下一次点击立刻生效。
- 推断（无法读客户端内部，只能从行为推）：**客户端的命中测试跟随真实硬件光标状态**，合成 `CGEvent` 移动不刷新它缓存的 hover 位置，
  真实鼠标事件才会刷新；此前“能用”的合成点击多半是用户光标恰好停在目标附近。
- 因此方案1 的“后退”这条路在合成点击下不可靠 → 提供方案2 完全绕开它。

### 改动

- `FlowEngine.h`：新增 `FlowStrategy`（`FlowStrategyBackout` / `FlowStrategyResubmit`）与 `strategy` 属性。
- `FlowEngine.m`：弹窗关闭后按策略分流——方案1 维持原回退流程；方案2 置 `resubmitPending`，
  留在命名界面（不重填名字）重新提交一次，失败计数照常累加，成功判定（回到角色列表）不变。
- `FlowEngine.m`：方案2 一轮只发一次创建请求（禁用 12 秒内的重复提交），等服务器判定上限 90 秒；
  “完成”30 秒没恢复可点则停并说明原因。
- `AppDelegate.m`：面板第 4 行加 `NSPopUpButton`（方案1 回退重连 / 方案2 原地重提），
  选择持久化到 `NSUserDefaults wow.strategy`，开跑时写进引擎；提示文案补上两方案含义。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
$ plutil -p build/WoWCreate.app/Contents/Info.plist | grep ShortVersion
  "CFBundleShortVersionString" => "0.2.16"
```

### UI 实测

- 面板截图（AX 树 + 截图，v0.2.16）：第 4 行从左到右 `演练（不点击）` / `单步模式` / `方案1 回退重连`（pop up button）/ `执行一步`，
  下拉框未截断、未与相邻控件重叠；提示行两行完整显示。
- 权限行显示 `辅助功能 ✗ · 屏幕录制 ✗` —— 本次重建后 ad-hoc 签名变化，授权被撤销，需要用户重新勾选（与前几轮同因）。

### failed / skipped

- `failed`：无。
- `skipped`：方案2 的实机跑通需要用户操作真实 WoW；方案1 的“后退”仍依赖合成点击，不保证命中。

## v0.2.17 — computer use 端测“后退点不动”（2026-11-26 08:30）

### 端测过程（真实客户端，WoW 窗口 2048×1334）

| # | 动作 | 结果 |
|---|---|---|
| 1 | CUA 点击命名界面“后退”(240,1269)，默认时长 | 无反应（光标已停在按钮上） |
| 2 | 再来一次，默认时长 | 无反应 |
| 3 | CUA 点击外观面板“脸型→”(1967,556) | **生效**，脸型 9→10、模型跟着变 |
| 4 | CUA 点击“后退”(240,1269)，按住 120ms | **生效**，回到角色创建页 |
| 5 | CUA 点击角色创建页“后退”(242,1247)（= App 红块中心），默认时长 | **生效**，回到规则集页 |

结论：
- 点击能进游戏（第 3 步），不是权限/坐标问题；App 的落点 0.1182,0.9350 与按钮像素一致。
- 命名界面（创建失败后的那个界面）的“后退”**对合成点击半死**：连点 30 次 + 默认时长 2 次都无效，按住 120ms 才过；
  同一个按钮在角色创建页用普通点击就能过 → 与“短时间创建次数过多被限制”的客户端状态一致。
- 游戏系统公告原文（截图可读）：『如您创建角色时提示“此类角色的创建暂时受到限制”，代表您短时间内尝试创建次数过多，需重启客户端后才可恢复』。

### 改动

- 失败回退超时的停止文案补上官方口径（重启客户端）。
- 策略下拉未选择过时默认「方案2 原地重提」：全程只按 Enter（提交、关弹窗），完全不依赖“后退”这类合成点击。

### failed / skipped

- `failed`：无。
- `skipped`：方案2 的完整跑通仍需用户实机验证（本轮只验证了点击机制本身）。

## v0.2.18 — 统一按住 120ms + 方案2 上限 20 次（2026-11-26 08:45）

### 结论（先给判断）

“后退点不动”不是客户端被锁、也不需要重启客户端；是**合成点击的按住时长不够**。
端测（真实客户端，WoW 窗口 2048×1334）：

| # | 动作 | 结果 |
|---|---|---|
| 1 | CUA 点命名界面“后退”(240,1269)，默认时长 ×2 | 无反应（光标已停在按钮上） |
| 2 | CUA 点外观面板“脸型→”(1967,556) | 生效，9→10、模型变化 |
| 3 | CUA 点“后退”，`durationMs: 120` | 生效，回到角色创建页 |
| 4 | CUA 点角色创建页“后退”(242,1247)=App 红块中心，默认时长 | 生效，回到规则集页 |

第 2 步证明合成点击能进游戏（权限、坐标都没问题）；第 1/3 步对比证明命名界面的按钮对短点击不认，按住 120ms 即可。

### 改动

- `Sources/WoWCreate/FlowEngine.m:178` 新增 `kClickHoldMicros = 120 * 1000`；
  `:180` 新增 `MaxResubmits = 20`。
- `postFirmClickAtPoint:`（`:1119` 起）5 档加码统一 `hold = kClickHoldMicros`，只改接近方式；
  `postMouseAtPoint:`（`:1337` 起）按住时长由 55–130ms 改为 120ms。
- 两条路径的 down/up 事件都设 `kCGMouseEventClickState = 1`。
- 删除 v0.2.17 写进回退超时文案的“需重启客户端”说法（用户判断不成立）。
- 方案2 上限：`didEnterScreen`（`:418`）改为 `resubmitCount < MaxResubmits` 才原地重提，否则转方案1 回退并提示
  “原地重提已满 20 次 → 转回退重连”；每次原地重提 `resubmitCount++`（`:667`，状态显示“第 n/20 次”）；
  进入 `FlowScreenLogin`（`:438`）计数归零，回退重连后重新给 20 次。
- `AppDelegate.m:266` 提示文案改为“方案2＝原地重提（最多 20 次，之后自动转方案1 回退重连）”。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)
```

### failed / skipped

- `failed`：无。
- `skipped`：方案2 连做 20 次后转回退的真实端到端未跑（需用户实机，且要连续 20 次失败才触发）；
  本轮只做了代码路径复核与分类回归。

## v0.2.19 — 回退点击改为“大范围扫入”（2026-11-26 09:10）

### 现象与推断

用户实测：回退按钮连点无效，但**手动大幅移动鼠标一次后，下一次自动点击立刻成功**。
结论：按钮的 hover/armed 状态需要一次真实量级的位移才会刷新；v0.2.15 的“移开 30–55px 再移回”幅度不够，
而且移动事件的 `kCGMouseEventDeltaX/Y` 一直是 0，引擎若按 delta 判“指针动了”会当作静止。

### 改动

- `FlowEngine.m:1117` 新增 `sweepInToward:radiusLow:radiusHigh:warpFirst:`：
  从 260–900px 外沿多步扫入落点（每步 16–30ms），落点后补两下 2–6px 修正，全程约 0.8–1.4s。
- `postFirmClickAtPoint:`（`:1165` 起）5 档改为：小扫入 → 420–650 → 甩到窗口外 650–900 →
  `CGWarpMouseCursorPosition` 跳位后扫入 → warp + 换点位 + 双击；按住时长仍统一 120ms。
- `moveMouseTo:`（`:1342` 起）每个移动事件补 `kCGMouseEventDeltaX/Y` = 该步真实位移。
- 尝试过挂 HID 状态事件源，无法验证且与“点击本来就被接受”矛盾，已回退。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.19"
```

### failed / skipped

- `failed`：无。
- `skipped`：扫入是否能满足游戏的真实位移判据，只能由用户在实机验证；本轮无法在无游戏的进程里复现
  （Swift 测试进程 `AXIsProcessTrusted()=false`，任何源的合成移动都无效）。

## v0.2.20 — 回退前等待创建锁定（2026-11-26 09:20）

### 证据（/tmp/wowcreate.log，v0.2.19 实跑）

- 09:01 循环：提交 09:01:01 → 首次点后退 09:01:19 → 成功 09:01:40（提交后 39s）。
- 08:53 循环：提交 ~08:53:33 → 首次点后退 08:53:50 → 成功 08:54:15（提交后 ~42s）。
- 08:51 循环：提交 08:51:31 → 首次点后退 08:51:46 → 成功 08:52:48（提交后 77s）。
- 08:51 循环 level 0/1/2/3/4 各跑 3 轮全失败；09:01 循环 level 1 在 09:01:22 失败、09:01:40 成功
  → 同一档位成败不同，手势不是变量。
- 与“鼠标大幅移动才生效”的观察合并看：前 42 秒是客户端锁，之后偶尔还要靠位移刷新 hover。

### 改动

- `FlowEngine.m:191` 新增 `kCreationLockSeconds = 42`。
- `FlowEngine.m:447` 回退开始时 `backoutNotBefore = lastSubmitAt + 42s`；`lastSubmitAt` 在
  `handleFailureDialog` 清空 `submittedAt` 前记录。
- `FlowEngine.m:1037` 等待期内不发点击，每 4 秒更新一次“创建请求未结束，N 秒后再点后退”。
- 回退总超时 75s → 100s；到登录界面或重新开始时清空等待状态。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.20"
```

### failed / skipped

- `failed`：无。
- `skipped`：42 秒常量取自 3 次实测（39/42/77s），第 3 例超出常量，说明锁定窗口不是严格固定；
  实机需确认“等到 42s 后第一次点击是否直接成功”。

## v0.2.21 — 回退改用 ESC（2026-11-26 09:35）

### 依据

用户实机确认：命名界面按 ESC 直接返回上一层，鼠标点“后退”则会被吞。

### 改动

- `FlowEngine.m:73` 新增 `KeyCodeEscape = 53`；`:187` 新增 `MaxBackoutEsc = 6`。
- `handleBackoutForScreen:`（`:988` 起）命名界面 / 角色创建改为 `useEscape`：
  `postKeyCode:KeyCodeEscape`，不再取红色按钮坐标、不发鼠标事件。
- ESC 间隔 3.6–4.4s（`nextActionAt`），避免客户端还没切完界面就连按、一次退两层。
- 同一屏 ESC 超过 6 次未切换 → 停止并写明当前界面名，避免无限空按。
- 未识别界面（可能是 ESC 弹出的菜单）最多补 2 次 ESC 关菜单；屏幕恢复识别后计数清零。
- 列表页 / 规则集页仍用鼠标点击“后退/取消”（日志证明可生效，ESC 在角色列表不是返回绑定）。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.21"
```

### failed / skipped

- `failed`：无。
- `skipped`：角色创建屏的 ESC、以及 ESC 是否会把角色列表弹成游戏菜单，需实机确认；
  若 ESC 在角色列表表现不同，再单独映射那一屏的按键。

## v0.2.22 — 回退等待 42s → 2s（2026-11-26 09:50）

### 依据

用户实跑确认：ESC 回退不受客户端创建锁影响，改用 ESC 后没必要等 40 秒。

### 改动

- `kCreationLockSeconds = 42` 改为 `kBackoutSettleSeconds = 2`（`FlowEngine.m:191`），
  只留客户端关弹窗的最短间隔；面板提示改为“等 N 秒后按 ESC 回退”。
- 回退总超时 100s → 60s（2s 等待 + 最多 6 次 ESC，每次 3.6–4.4s，仍有余量）。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.22"
```

### failed / skipped

- `failed`：无。
- `skipped`：2 秒是否足够（客户端在服务器繁忙时可能还没关干净弹窗）需实机确认；
  若偶发“第一次 ESC 没反应”，把等待调回 2.5–3 秒即可。

## v0.2.23 — 2 秒等待被证伪，恢复 42 秒（2026-11-26 09:55）

### 证据（录屏 2026-11-26 09.43.02 + /tmp/wowcreate.log）

| 时间 | 事件 |
|---|---|
| 09:43:42 | 命名界面 → 按 Enter 提交 |
| 09:43:43 | 阵营不平衡弹窗 → 按 Enter 关闭（第 1 次失败） |
| 09:43:48 / 53 / 57 / 44:01 / 05 / 09 | 失败回退 → 按 ESC 返回（第 1–6 次），界面无变化 |
| 09:44:13 | ESC 连续 6 次未生效，已停止 |

- ESC 全部落在**提交后 5–26 秒**；而历史鼠标点击的成功点都在提交后 39–42 秒（08:53 / 09:01 两轮）。
- 逐帧核对：09:43:43 那次弹窗是真的（画面外没有残留），不是误判；把 74s 画面按窗口内容区裁出来
  跑分类探针，`redOk=0.000 brightName=19.5` → 仍判为「命名界面」，分类器排除嫌疑。
- 结论：创建锁同时挡鼠标和 ESC，v0.2.22 的 2 秒等待不成立。

### 改动

- `FlowEngine.m:191` 恢复 `kCreationLockSeconds = 42`（替换 `kBackoutSettleSeconds = 2`）。
- `FlowEngine.m:187` `MaxBackoutEsc` 6 → 8；回退超时 60s → 110s。
- `FlowEngine.m:1069` ESC 每次写诊断日志（attempt / screen / frontmost），下一轮可直接核对。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.23"
```

### failed / skipped

- `failed`：v0.2.22 的“2 秒即可回退”假设被实跑证伪。
- `skipped`：42 秒后 ESC 是否一次成功仍需实机确认（本轮未在 >42s 的窗口里发过 ESC）。

## v0.2.24 — 回退改为逐次换手法（2026-11-26 10:10）

### 证据（v0.2.23 实跑，10:04–10:05）

| 时间 | 事件 |
|---|---|
| 10:04:23 | 角色创建 → 点击“自定义外观” |
| 10:04:37 | 阵营不平衡弹窗 → 按 Enter 关闭（第 1 次失败） |
| 10:04:39–10:05:16 | 等待创建锁 42s（面板每 4 秒刷新倒计时） |
| 10:05:17 / 21 / 25 | ESC 第 1–3 次，`frontmost=1`，界面无变化 |
| 10:05:29 | ESC 第 1/8 次（计数已按新界面重置）→ 界面已是“角色创建” |
| 10:05:33 | 用户手动停止 |

- 42 秒锁定已过、游戏在前台，ESC 仍要第 3 次才生效 → 存在第二个未知因素。
- 无法在本机复现该因素（需要真实客户端交互），所以把“猜”换成“一轮测完”。

### 改动

- `handleBackoutForScreen:` 新增手法阶梯（`performBackoutTechnique:screen:region:`）：
  0 ESC 轻按 / 1 ESC 250ms / 2 ESC 800ms / 3 素点击 120ms / 4 素点击 400ms /
  5 Tab+ESC / 6 双 ESC / 7 小移 90px 后单击。
- 素点击走 `postPlainClickAtPoint:holdMs:approachDistance:`，不复用带扫入的 `postFirmClickAtPoint:`，
  以便验证“扫入本身是不是副作用”。
- 每屏上限 8 次（`MaxBackoutTries`），列表/规则集从第 4 种起；每次写
  `backout tech=N name=… attempt=… screen=… frontmost=…`，面板状态同步显示手法名。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.24"
```

### failed / skipped

- `failed`：无。
- `skipped`：哪种手法生效需实机跑一轮；结果看 `backout tech=` 与紧随其后的界面切换即可判定。

## v0.2.25 — 回退等待 3 秒 + 动作前置聚焦（2026-11-26 10:25）

### 依据

用户判断：回退失败更可能是焦点不在 WoW 窗口上；并要求方案1/方案2 都不要再等 40 秒，2–3 秒即可。

### 改动

- `kBackoutSettleSeconds = 3`（`FlowEngine.m:191`）替换 42 秒等待。
- 新增 `ensureTargetFrontmostForce:`（`FlowEngine.m:1378`）：
  `kAXFrontmostAttribute` + `kAXMainAttribute` + `kAXRaiseAction` → `activateWithOptions:` → 等 200–320ms。
- 调用点：`submitNameWithAttempt:`（Enter 提交前）、`closeFailureDialogWithLabel:`（Enter 关弹窗前）、
  `handleBackoutForScreen:`（换手法前；第 2 次起强制置前台）。
- 诊断日志新增 `focus target pid=… force=… frontmost=…`。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.25"
```

### failed / skipped

- `failed`：无。
- `skipped`：置前台是否让 ESC/点击立即生效需实机验证；3 秒是否足够也要看客户端当时的响应速度。

## v0.2.26 — 修 “谁是 WoW” 的判断 bug（2026-11-26 10:40）

### 根因

`applicationIsTarget:` 把 `self.processName`（"World of Warcraft"）和候选名放在一起做 contains 匹配，
等于**任何** app 都能匹配成功：

```objc
NSArray<NSString *> *candidates = @[app.localizedName, app.bundleIdentifier, self.processName];
```

后果：
- `isTargetFrontmost` 恒为 YES → 诊断日志 `frontmost=1` 不可信（10:24–10:26 那批全是假值）。
- v0.2.25 的 `targetApplication` 取 `runningApplications` 里第一个匹配项，实际可能不是 WoW；
  置前台把它推到最前后，WoW 反而失去前台 → **光标变系统箭头、点击/按键全部不生效**。

### 改动

- `applicationIsTarget:`：有 `windowPid` 时只认 pid（来自截图快照，权威）；无 pid 才退回名称/bundle 匹配，
  且不再包含 `self.processName`。
- `targetApplication`：优先 `runningApplicationWithProcessIdentifier:self.windowPid`。
- 诊断日志补 `windowPid=`，并新增 pid 缺失时的 `focus target missing`。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.26"
```

### failed / skipped

- `failed`：v0.2.25 的“置前台”基于错误的身份判断，实测无效且可能反效果。
- `skipped`：修好身份判断后，置前台是否能让 ESC/点击立即生效需实机确认。

## v0.2.27 — 标题栏点击兜底（2026-11-26 10:45）

### 最小复现（/private/tmp/matchbug.m）

```
Finder               old=YES  new=no
WoWCreate            old=YES  new=no
World of Warcraft    old=YES  new=YES
```

旧 `applicationIsTarget:` 把 `self.processName` 当候选，任何 app 都命中 → `frontmost` 恒为真。

### 改动

- `ensureTargetFrontmostForce:` 末尾：若激活后 `isTargetFrontmost` 仍为 false 且窗口有标题栏
  （`targetHasTitleBar`：`windowBounds.height - contentRect.height > 24`），点一下标题栏中点，
  等 220–320ms 再看结果；日志 `focus titlebar click point=… frontmost=…`。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.27"
```

### failed / skipped

- `failed`：无。
- `skipped`：标题栏点击只在“AX 激活失败”时触发，需实机确认是否会走到这一步。

## v0.2.28 — 失焦不再立刻停，先抢回焦点（2026-11-26 10:55）

### 证据（录屏 2026-11-26 10.39.42，v0.2.27）

```
10:39:45 已启动，等待 WoW 窗口…
10:39:48 主名：试 ⌘V 粘贴 → 10:39:49 已填入
10:39:52 副名：试 ⌘V 粘贴 → 10:39:52 已填入
10:39:55 命名界面 → 按 Enter 提交（第 1/6 次）
10:39:57 阵营不平衡弹窗 → 关闭（第 1/6 次，第 1 次失败）→ 按 Enter
10:40:02 失败回退 → 返回上一层（第 1/8 次 · ESC 轻按）
10:40:02 检测到焦点切出，已停止
```

- 关机点：ESC 发出后同一秒被判“焦点切出”。身份判断修好后，这条路径第一次真正生效，
  说明触发源很可能是我们自己置前台产生的激活通知（或面板所在 app 的激活）。

### 改动

- `handleApplicationActivation:`：`focusGuardUntil`（1.5s）内的激活通知一律忽略；
  收到非目标 app 激活时不再立刻停，只记录 `focusLostAt` / `focusLostApp` 并写
  `focus lost to <app>`。
- `tick`：失焦后 1.5 秒尝试 `ensureTargetFrontmostForce:YES` 抢回，成功则继续（计数 ≤5 次），
  失败才 `焦点被 <app> 抢走且收不回，已停止`。
- `ensureTargetFrontmostForce:` 开头设 `focusGuardUntil = now + 1.5s`。
- `isOwnApplication:` 增加 `pid == getpid()` 判断（bundle id 为空时也不会误判）。
- “切出即停止”关闭时保持原行为：只暂停输入，不抢焦点。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.28"
```

### failed / skipped

- `failed`：v0.2.27 的“失焦立即停止”在正常流程里误触发。
- `skipped`：抢回焦点是否足够让后续 ESC/点击生效需实机确认；`focus lost to <app>` 会直接给出抢焦点的 app 名。

## v0.2.29 — 真凶是系统游戏浮层 GameOverlayUI（2026-11-26 11:05）

### 证据

- v0.2.28 实跑停止原因直接写出 app 名：`焦点被 GameOverlayUI 抢走且收不回`（10:54:44）。
- `launchctl print gui/<uid>` 显示 `com.apple.GameOverlayUI`，程序路径
  `/System/Library/CoreServices/GameOverlayUI.app`，`LSUIElement = true`。
- 手动 `kill 25440` 后立即查询：`state = not running`、`job state = exited`，没有自动重启。
- 现象闭环：浮层一变前台 → 游戏不再接管光标（系统箭头）→ 合成点击/ESC 全部无效；
  真实鼠标移动会关闭浮层 → 下一发合成输入恢复正常。这正是用户反复描述的“动一下鼠标就能继续”。

### 改动

- `handleApplicationActivation:` 与 `tick`（`![isTargetFrontmost]` 分支）都判断
  `bundleIdentifier == com.apple.GameOverlayUI`，命中就 `forceTerminate` + 置前台 WoW。
- 新增 `killGameOverlay:`，每轮上限 20 次，日志 `kill overlay pid=… count=…`，
  面板状态“系统游戏浮层抢焦点 → 已结束它并收回焦点”；`overlayKills` 随启动清零。

### 命令与输出

```
$ launchctl print gui/$(id -u)/com.apple.GameOverlayUI | grep 'pid ='
  pid = 25440
$ kill 25440 && sleep 2 && launchctl print ... | grep 'job state'
  job state = exited

$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)

$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app
  "CFBundleShortVersionString" => "0.2.29"
```

### failed / skipped

- `failed`：无。
- `skipped`：浮层被结束后的下一发输入是否立即生效需实机确认；若浮层反复出现，日志里的 `kill overlay count=` 会给出频率。

## v0.2.30 — 假设：合成 ⌘V 的修饰键泄漏（2026-11-26 11:20）

### 证据

- v0.2.29 实跑日志里 8 次回退中有 4 次出现 `kill overlay`，且**每次都在 ESC 发出后约 1 秒内**，
  说明是我们的按键把系统游戏浮层招出来的，而非外部触发。
- 命名流程用 `pasteText:` 合成 ⌘V（`CGEventSetFlags(down, kCGEventFlagMaskCommand)`），
  代码路径里没有任何一处显式抬起 ⌘。合成事件不改变真实键盘状态，但会改写系统修饰位，
  于是后续 `postKeyCode:` 发出的 ESC 实际带 ⌘ → 游戏忽略、系统浮层被 ⌘ 组合键唤起。

### 改动

- 新增 `releaseStuckModifiers`（`Sources/WoWCreate/FlowEngine.m`）：对 55/56/58/59（⌘⇧⌥⌃）
  各发一个 `kCGEventFlagsChanged` 的 key-up，flags 置 0，随后 40ms 缓冲。
- `pasteText:` 末尾调用它。
- `postKeyCode:` / `postKeyCode:holdMs:` 的 down/up 都显式 `CGEventSetFlags(…, 0)`。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)
```

### failed / skipped

- `skipped`：实机验证“ESC 后不再出现 `kill overlay`、回退一次成功”需用户在线跑一轮。
  若仍失败，按日志判断：`kill overlay` 是否还紧跟 ESC；不再出现则转“点游戏画面内安全点夺焦点”。

## v0.2.31 — 把“⌘ 是否残留”变成可测数字（2026-11-26 11:25）

- 改动：`pasteText:` 前后各取一次 `CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState)`，
  写 `paste mods before=0x… after=0x…`；`postKeyCode:` 每次按键前写 `key <code> mods=0x…`。
- 判据：`0x100000` 是 ⌘、`0x20000` 是 ⇧、`0x80000` 是 ⌥、`0x40000` 是 ⌃。
  - `after` 若含 0x100000 → 0.2.30 的释放没生效，问题在合成路径；
  - `after` 干净但 ESC 前 `mods` 又变脏 → 是别处（例如输入法切回）重新按下修饰键；
  - 全程干净但仍失败 → 修饰键假设不成立，转“点游戏画面内安全点夺焦点”。
- `./Scripts/build.sh` → `built: build/WoWCreate.app`（0.2.31），回归 13/13 仍通过。
- `skipped`：实机一轮验证（需用户在线）。

## v0.2.32 — 去掉 40 次失败上限（2026-11-26 11:35）

### 用户实测结论（v0.2.31）

- 方案1 已能成功回退（用户 11:19 一轮：`第 36–39 次失败` 连续通过）。
- 但 `失败 39 → 40` 时被 `MaxFailureCount` 直接停：`达到失败弹窗上限 40，已停止`，面板截图为证。

### 证据：修饰键日志（v0.2.31 实跑）

```
11:12:12 paste mods before=0x20000000 after=0x20000000
11:12:18 key 36 mods=0x20000000
11:12:20 key 36 mods=0x0
11:15:00 key 36 mods=0x20000000
```

- 全程没有出现 `0x100000`（⌘）残留；`0x20000000` 是会话状态位，不是修饰键。
  所以“⌘ 泄漏”没有被日志证实，但 0.2.30 的显式抬起 + keys flags 清零之后方案1确实通了，
  归因保持“待定”，不再当作已证实结论。

### 改动

- 删除 `MaxFailureCount` / `MaxActionCount` / `MaxCycleCount` / `MaxRunDuration` 四处硬停。
- 新增 `kStallStopSeconds = 600`：`tick` 里 `lastProgressAt` 超过 10 分钟未刷新才停，
  文案“界面连续 10 分钟没有任何变化，已停止（客户端可能卡住）”；`lastProgressAt` 在
  `didEnterScreen`（识别到界面变化）与 `startWithProcessName:` 时刷新。
- 面板说明改为“原地重提 20 次 → 回退重连 → 再来 20 次，循环到建号成功为止”。

### 命令与输出

```
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)
$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app  (0.2.32)
```

### failed / skipped

- `skipped`：实机验证“超过 40 次失败后仍继续”需用户跑长一轮。

## v0.2.33 — 修 12:18 闪退：输入源 API 只能在主线程（2026-11-26 12:25）

### 崩溃报告

- 报告：`~/Library/Logs/DiagnosticReports/WoWCreate-2026-11-26-121824.ips`，进程 0.2.32 (f03f3c1)。
- `Exception Type: EXC_BREAKPOINT (SIGTRAP)`，`Termination Reason: Namespace SIGNAL, Code 5`。
- `Triggered by Thread: 2, Dispatch Queue: local.wowcreate.input`。
- 关键栈：
  `HIToolbox islGetInputSourceListWithAdditions` → `isValidateInputSourceRef`
  → `TSMGetInputSourceProperty` → `WoWCreate SelectInputSource + 96`
  → `-[FlowEngine typeText:method:pid:] + 696`。
- 判定：HIToolbox 输入源 API 内部 `dispatch_assert_queue` 要求主线程，我们在
  `local.wowcreate.input` 后台队列上调用 `TISGetInputSourceProperty` → 断言崩。
  触发点是「恢复原输入源」那一步：本机当前输入源是 `com.apple.inputmethod.SCIM.ITABC`
  （中文输入法，非键位布局），切回它会走 `isValidateInputSourceRef` 校验路径。

### 改动

- `Sources/WoWCreate/FlowEngine.m` 新增 `RunOnMainThreadSync`；
  `CopyCurrentInputSourceID` / `SelectInputSource` 整体搬回主线程执行。
- 新增 `runInputSourceSelfTest`：启动时在输入队列上跑一次只读 TIS 调用，写
  `tis selftest bg current=…`，用于回归验证“后台队列不再崩”。

### 命令与输出

```
$ ./Scripts/build.sh
built: /Users/mt16/dev/wow-create/build/WoWCreate.app   (0.2.33 / 106242e)
$ ./Scripts/test-classify.sh /tmp/wow-fixtures
classify: 13 passed, 0 failed, 0 skipped (total 13)
$ open build/WoWCreate.app && sleep 3
$ awk '/===== MARK v0.2.33/{f=1} f' /tmp/wowcreate.log | rg 'tis selftest'
12:22:31 tis selftest bg current=com.apple.inputmethod.SCIM.ITABC
$ ls -t ~/Library/Logs/DiagnosticReports/WoWCreate* | head -1
.../WoWCreate-2026-11-26-121824.ips      # 仍是修复前那次，无新崩溃
```

### 探针（未能复现断言，仅作旁证）

- `/private/tmp/tisprobe/probe2..5.m`：CLI / GUI 上下文、主线程 / 后台线程、
  选 US 键位 vs 选中文输入法，四种组合都未触发断言（断言与输入源缓存/服务端校验状态相关）。
  结论：不能靠探针复现，只能靠崩溃报告定位；修复采用官方口径（主线程调用）。

### failed / skipped

- `skipped`：实机跑一轮命名流程，确认不再闪退（需用户在线）。
- `failed`：无。

## v0.2.34 — 成功判定 / 停止原因日志 / 日志轮转（2026-11-26 13:20）

### 成功判定（用户口径：回到角色列表，新角色在右边第一位）

- 触发条件不变：`submittedAt` 非空 + 未进入回退 + 识别到 `CharacterList` / `PvPList`
  （`Sources/WoWCreate/FlowEngine.m:446`）。
- 新增 `listImageContainsName:image:`：裁右侧面板（x 0.70–0.99、y 0.11–0.94）做
  `VNRecognizeTextRequest`（fast / en-US + zh-Hans / 关闭语言纠正），
  判据 = 归一化后「包含完整名字」或「最长公共子串 ≥ max(4, 70% 名字长度)」。
- 命中 → `创建成功：角色列表出现 asktimemachine，已停止`；
  未命中 → `疑似成功：已回到角色列表但没识别到 …，已停止`（仍停止，避免重复建号）。

### 证据：离线 OCR 验证（/private/tmp/ocrprobe2）

```
$ /private/tmp/ocrprobe2
== 真实空列表（应 found=0）==
  ocr="pvp" target=asktimemachine lcs=0 need=10
  found=0 err=-
== 合成“列表里有名字”（应 found=1）==
  ocr="asktimemachinpvp" target=asktimemachine lcs=13 need=10
  found=1 err=-
```

- 空列表截图 `back-list.png` 只读出 "PvP"，不会误判成功。
- 合成图证明 70% 容错能吃下 OCR 丢字符（`Asktimemachine` → `Asktimemachin`）。
- 注意：Vision 在沙箱内报 `Failed to create CVPixelBuffer`，必须在沙箱外跑（app 本身不受影响）。

### 停止原因与日志轮转

- `stopWithStatus:` 写 `stop reason=…`（`FlowEngine.m:335`），以后能直接区分「人按的」与「自动停的」。
- `WriteDiag` 超过 2MB 轮转 `/tmp/wowcreate.log.1`。

### 资源实测

```
$ ps -o pid,%cpu,rss,time -p <pid>      # 空闲
37846   0.0 100064   0:00.57
$ /private/tmp/flowbench                 # 全 14 个区域 red+brightness 扫描，1660x1094
classify per tick = 5.25 ms
日志：12:58:00–12:59:24 共 5,227 字节 / 84 秒 ≈ 3.7 KB/min（≈1.8 MB / 8 小时）
```

- 像素分类 ≈5 ms/tick × 2.5 次/秒 ≈ 1.3% 单核；空闲 RSS ≈100 MB；每 tick 无落盘，只有日志追加。

### failed / skipped

- `skipped`：真实建号成功时的 OCR 命中率需一次成功事件确认（用户尚未成功过）。
- `failed`：无。
