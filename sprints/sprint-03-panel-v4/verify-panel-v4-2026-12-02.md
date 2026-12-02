---
type: sprint
sprint: 26120201
status: 进行中
---

# Verify · 面板 v4

## 命令与输出

- `./Scripts/build.sh` → `built: /Users/mt16/dev/wow-create/build/WoWCreate.app`（v0.2.35，编译 0 error）。
- 面板窗口实测：`/private/tmp/winswift` → `WoWCreate layer=3 520x740`。
- 截图：`/private/tmp/panel-v4-final.png`（screencapture -l 窗口 ID）。

## UI 实测（按截图）

- 标题行 / 三按钮行 / 状态卡片 / 游戏窗口卡片 / 配置卡片 / 提示 2 行 / 日志头 + 控制台 / 版本 + 权限两行，全部无截断。
- 主名、副名输入框等宽 180pt；卡片间距 14pt，内容边距 22pt。
- 主按钮蓝色、停止键灰、退出更弱；运行中主按钮变红（代码路径）。
- 权限行橙字：`辅助功能 ✗ · 屏幕录制 ✗（授权后需重启 App）` —— 本次重建后 TCC 失效，属预期，需重勾。

## 可复算数字

- 面板宽度 520、高度 740、margin 22、contentWidth 476（AppDelegate.m 常量）。
- 窗口合格阈值 1024×667，目标 1101×715，比例带 1.45–1.65。
- 弹窗宽限 20s、弹窗冷却 30s、恢复冷却 45s、恢复上限 12 轮。

## 独立复核（agy，只读）

第一轮发现 2 个 P0：

- `closeFailureDialogWithLabel` 里误贴了 recovery 重置（会让 12 轮上限失效）→ 已删。
- `handleNaming` 三处恢复只清 `submitStartedAt`、`namingStep` 仍停在 3 → 冷却后空等 → reset 统一补 `namingStep = 2`。
- 弹窗状态单帧抖动就清零 → 改为「连续 3 秒没看到弹窗」才清。
- 弹窗 6 次失败改走统一 `recoverFromStall:`，删除独立 dialogCooldown（两套冷却会互相绕过）。

第二轮发现 15 分钟兜底失效：

- `lastAttemptAt` 被误贴在恢复路径里清 nil → 已删，只在 `submitNameWithAttempt:` 刷新。
- 启动时初值改为 `[NSDate date]`，从未提交也会计时。

最终：`./Scripts/build.sh` 0 error；面板截图 `panel-v4-final2.png` 状态卡片不再重叠。

## failed / skipped

- skipped：真机 WoW 全流程（登录→规则集→PvP→创建→命名→弹窗）本轮未跑，原因是需要用户在场并承担建号风险；由用户实测。
- failed：无。
