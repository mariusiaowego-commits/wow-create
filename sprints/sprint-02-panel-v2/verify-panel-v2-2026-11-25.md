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
