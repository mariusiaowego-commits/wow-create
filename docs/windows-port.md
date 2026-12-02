# Windows 移植研究（v1）

> 目标：把现有 macOS 菜单栏建号器做成 Windows 版，给 Windows 用户用。
> 本文是研究结论 + 方案选型 + 需要你提供的机器信息，不含实现代码。

## 1. 结论先行

- **推荐技术栈：.NET 8 + WPF（`net8.0-windows`）+ P/Invoke（user32）+ Vortice.Windows（DXGI）+ Tesseract OCR。**
  现有 3.7k 行 ObjC 是「状态机 + 像素判决 + 合成输入」，逻辑可以 1:1 搬；重写成本主要在平台层（截图/输入/托盘），UI 层用 WPF 重画。
- **最大风险不是技术，是输入注入在 Windows 上"可被看见"。**
  macOS 的 `CGEventPost` 对游戏进程是黑盒；Windows 的 `SendInput` 会带 `LLKHF_INJECTED` / `IMO_INJECTED` 标记，游戏进程（Warden）能读到"这是合成输入"。纯用户态没有可靠办法抹掉这个标记——只能靠"前台 + 拟人节奏 + 低频"降低行为判据，或上虚拟 HID 驱动（另装内核驱动，风险更高）。上线前必须把这条讲清楚。
- **必须新增"校准模式"。** 现有坐标是按 1101×715 标定的归一化值；Windows 用户的分辨率/窗口模式/DPI 千差万别，靠猜必错。做法：用户点一遍 15 个关键点 → 生成 `profile-<分辨率>.json`，之后所有归一化坐标按它走。
- 截图建议 **DXGI Desktop Duplication 为主、WGC 为备**：DXGI 抓整屏再裁窗口，无黄框、帧率足够（2–4 fps 即可）；WGC 在 Win10 会给被捕获窗口加黄框，且 `GraphicsCapturePicker` 需要打包身份。

## 2. 移植面清单（mac → Windows）

| 现有模块 | 现在用的 | Windows 对应 | 工作量 |
|---|---|---|---|
| 窗口枚举 / 尺寸 | `CGWindowListCopyWindowInfo` | `EnumWindows` + `GetClientRect` + `ClientToScreen`；DWM 边框用 `DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS)` | 小 |
| 截图 | `CGWindowListCreateImage`（含跨屏兼容 shim） | DXGI Desktop Duplication 抓显示器 → 按窗口 rect 裁；或 `PrintWindow(PW_RENDERFULLCONTENT)` 兜底 | 中 |
| 像素判决（red/brightness 占比） | `CGImage` + 手写 BGRA 遍历 | 同一套算法，`byte[]`/`Span<byte>` 上跑；**逻辑零改动** | 小 |
| 鼠标点击 | `CGEventCreateMouseEvent` + `CGEventPost`，按住 120ms | `SendInput`（`MOUSEEVENTF_MOVE|ABSOLUTE|LEFTDOWN/UP`），同样按住 120ms；绝对坐标要按主/目标显示器归一化 | 小 |
| 键盘 | `CGEventCreateKeyboardEvent`（Return/Escape/字符） | `SendInput`（`KEYEVENTF_SCANCODE`），文本用 `SendInput` Unicode 或 `WM_CHAR` | 小 |
| 输入方式回退（6 种） | Unicode 注入 / 键码 / ⌘V / ⌃V / 切 ABC / PostToPid | 等价物：Unicode `SendInput` / scancode / `Ctrl+V` / 剪贴板 / 切英文布局 / `PostMessage`（WoW 可能不吃） | 中 |
| 前台校验 | `NSWorkspace.frontmostApplication` | `GetForegroundWindow` + `GetWindowThreadProcessId`，比对 WoW pid | 小 |
| 抢回前台 | `activateFromApplication` | `SetForegroundWindow` + `AttachThreadInput`/`ALT` 技巧（系统会拦，需要重试） | 中 |
| 全局停止键 | Carbon `RegisterEventHotKey` | `RegisterHotKey`（无需管理员）；要"任意组合键"可上 `WH_KEYBOARD_LL` | 小 |
| 托盘图标 | `NSStatusItem` | `Shell_NotifyIcon`（WPF 用 Hardcodet.NotifyIcon.Wpf） | 小 |
| 浮动面板 | 无边框 `NSPanel`，不抢焦点 | 无边框 `Window`：`WS_EX_TOPMOST` + `WS_EX_TOOLWINDOW` + `WS_EX_NOACTIVATE`，不显示任务栏 | 中 |
| 成功判定 OCR | Vision `VNRecognizeTextRequest` | Tesseract（英文数据包）或 PaddleOCR；Windows OCR API 在非打包应用上不稳定 | 中 |
| 配置 | `NSUserDefaults` | `%APPDATA%\WoWCreate\settings.json` | 小 |
| 日志 | `/tmp/wowcreate.log` | `%LOCALAPPDATA%\WoWCreate\logs\wowcreate.log`（滚动） | 小 |
| 权限 | TCC（辅助功能/屏幕录制） | 无 TCC；但 **UIPI**：WoW/战网以管理员运行时，非管理员进程的 `SendInput` 会被静默丢弃 | 小（文档） |

## 3. 技术选型对比

| 方案 | 优点 | 缺点 | 判断 |
|---|---|---|---|
| **C# / .NET 8 + WPF** | 开发最快；`SendInput`/`EnumWindows` P/Invoke 成熟；Vortice 覆盖 DXGI；Tesseract 有 NuGet；单文件发布可行 | 自包含包 ~70–90MB；WPF 视觉要自己画 | **推荐** |
| C++ / Win32 | 最小体积、最贴近 API、帧处理最快 | 开发/调试慢，UI 成本高，崩溃风险高 | 备选（只做核心 DLL） |
| Rust + `windows` crate | 安全、体积小、`windows-capture` 现成 | 生态与 UI 弱，团队不熟 | 不推荐（除非你愿意长期维护 Rust） |
| Electron / Node | UI 快 | 输入/截图都要原生插件，内存大，托盘体验差 | 不推荐 |

**推荐结构**：`WoWCreate.Core`（纯 C#，状态机 + 像素判决，便于单测） + `WoWCreate.Windows`（WPF 壳 + Win32 平台层）。这样以后要换 UI 或做 CLI 都不用动核心。

## 4. 四个关键技术点

### 4.1 截图：DXGI Desktop Duplication
- `IDXGIOutputDuplication::AcquireNextFrame` 拿整屏纹理 → 按目标窗口 rect 裁 → 转 BGRA。
- 优点：无黄框、不依赖窗口 API、窗口被部分遮挡时仍能拿到（只要没被别的窗口盖住）。
- 约束：**面板窗口不能盖在 WoW 上**（会截进画面），所以「左游戏右面板」的布局正好；锁定/息屏时抓不到帧，需要检测并提示。
- 备选：`PrintWindow(hwnd, hdc, PW_RENDERFULLCONTENT)`，D3D 窗口在部分驱动上会黑屏，需要实测。
- 不推荐 WGC 做主路径：Win10 强制黄框；Win11 去边框需要打包身份/用户同意，安装成本高。

### 4.2 输入：SendInput + 前台约束
- `SendInput` 只对**前台窗口**生效（和 mac 版"必须 WoW 在前台"一致），这反而是我们要的行为：切走就停。
- 绝对鼠标坐标要按 `MOUSEEVENTF_VIRTUALDESK` 归一化到虚拟桌面，再映射到目标显示器；多屏/DPI 缩放必须用 `GetDpiForWindow` 换算。
- 按住 120ms：`LEFTDOWN` → `Sleep(120)` → `LEFTUP`，和 mac 版一致。
- 文本输入：优先 `SendInput` Unicode（`KEYEVENTF_UNICODE`），失败再试 scancode / 剪贴板 `Ctrl+V` / 切英文布局；保留 mac 版"像素复核是否真的填进去"的思路。

### 4.3 识别：像素判决照搬，OCR 换 Tesseract
- 14 个归一化区域 + 15 个归一化点全部保留（`FlowProfile` 直接翻译成 JSON/C# 常量）。
- 红占比/亮度阈值不变。
- 成功判定：Tesseract 英文模型识别角色列表姓名条；或先用像素模板匹配（把目标名字渲染成模板）降低依赖。

### 4.4 托盘 + 面板 + 停止键
- 托盘：`Shell_NotifyIcon`，左键切换面板，右键菜单（显示/停止/退出）。
- 面板：`WS_EX_NOACTIVATE` 的无边框置顶窗口，点击面板不抢 WoW 前台；关闭按钮只隐藏。
- 停止键：`RegisterHotKey`（默认 `Ctrl+Alt+Shift+K`，避开常见冲突），注册失败时提示换组合。
- 与 mac 版的差异：Windows 没有"菜单栏"，托盘图标就是入口；底部任务栏图标可保留（用户要求过 mac 版双入口，Windows 版同样可以）。

## 5. 必须新增的工作（mac 版没有的）

1. **校准模式（P0）**：首次运行引导用户依次点击 15 个锚点（登录按钮、规则集标签、PvP 卡片、种族/职业/性别、两个姓名框、完成、后退、弹窗确定…），生成按「分辨率 + 窗口模式 + DPI」命名的 profile；命中不了就提示重新校准。没有它，Windows 版必然"点不准"。
2. **DPI 与多屏（P0）**：进程声明 Per-Monitor V2；所有坐标用客户区坐标 + `ClientToScreen`；分辨率变化（切窗口/改缩放）自动失效当前 profile。
3. **提权处理（P1）**：如果 WoW 以管理员运行，本程序也必须提权（manifest `requireAdministrator` 或启动时检测并提示）。否则 `SendInput` 静默失败，表现为"点了没反应"。
4. **打包与分发（P1）**：单文件自包含 exe（~80MB）或 framework-dependent（需装 .NET 8）；SmartScreen 会拦"未知发布者"，要么买代码签名证书，要么在 README 写清楚"更多信息 → 仍要运行"。
5. **窗口模式约定（P1）**：只支持「窗口化 / 窗口化（无边框）」，不支持独占全屏（截不到、焦点也抢不回来）。

## 6. 风险与合规（必须先讲清）

- **注入可见性**：Windows 的合成输入带 `LLKHF_INJECTED` 标记；游戏进程可通过 `GetCurrentInputMessageSource` 等接口判断。macOS 上不存在同等暴露。纯用户态无法消除。
- **Warden**：暴雪在 Windows 客户端上的检测面更大；自动化建号本身违反用户协议，封号风险由使用者承担。建议默认低频（提交间隔 ≥6–10s 随机）、前台限定、不读游戏内存、不注入 DLL。
- **虚拟 HID（ViGEmBus 等）**：能绕开注入标记，但需要装内核驱动，属于更高风险 + 更高安装成本，默认不做。
- **合规写法**：README 明确"仅用于个人账号、风险自负"，不提供批量/多开能力。

## 7. 里程碑

| 阶段 | 交付 | 验收 |
|---|---|---|
| M1 | WPF 壳 + 托盘 + 面板 + 停止键 + 日志 | 能起、能停、面板不抢焦点 |
| M2 | DXGI 截图 + 像素判决 + 分类回归 | 用录屏/截图跑通 6 屏分类 |
| M3 | SendInput 输入层 + 状态机移植 | 手动走完一轮建号（含失败弹窗） |
| M4 | 校准模式 + OCR 成功判定 + 单文件打包 | 用户机器上一次跑通全流程 |

## 8. 需要你提供的 Windows 信息

按优先级，能给多少给多少：

**A. 机器与环境（决定方案可行性）**
1. `winver` 的 Windows 版本与 build（Win10 22H2 / Win11 23H2…）。
2. 显示器：分辨率、缩放比例（125%/150%）、是否多屏、主屏是哪块、游戏和面板打算怎么摆。
3. 显卡型号与驱动版本（DXGI 抓帧兼容性）。
4. 是否已装 .NET 8 Runtime；能接受装运行时，还是要单文件 exe。
5. 是否有第二台 Windows 机器/虚拟机可用于测试；能否跑我给的构建并回传日志。

**B. 游戏侧（决定坐标与流程）**
6. WoW 客户端类型（正式服/怀旧/经典）与版本号。
7. 窗口模式（窗口化 / 无边框窗口 / 全屏）与游戏内分辨率；`WTF/Config.wtf` 里的 `uiScale`。
8. 战网/WoW 是否以管理员身份运行（任务管理器 → 详细信息 → 是否显示"提升"）。
9. 6 张流程截图（用你实际分辨率）：连接界面、规则集列表、PvP 卡片、角色创建、命名界面、阵营不平衡弹窗；再加一张"创建成功后角色列表"。
10. 输入法状态：默认是中文还是英文；能否接受自动化期间切英文。

**C. 交付与合规**
11. 是否需要中文界面；Windows 显示语言。
12. 是否接受"未知发布者"的 exe（不买签名证书），还是要做签名。
13. 你的风险偏好：只用自己账号、能接受封号风险吗？要不要默认更保守（更慢、更少重试）。

## 9. 参考

- Windows Graphics Capture / DXGI Desktop Duplication：
  https://learn.microsoft.com/windows/win32/direct3ddxgi/desktop-dup-api
  https://learn.microsoft.com/windows/uwp/audio-video-camera/screen-capture
- SendInput / 注入标记：
  https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-sendinput
  https://learn.microsoft.com/windows/win32/api/winuser/ns-winuser-kbdllhookstruct
- UIPI（跨完整性级别输入）：
  https://learn.microsoft.com/windows/win32/winmsg/window-messages
- 托盘图标 / RegisterHotKey：
  https://learn.microsoft.com/windows/win32/api/shellapi/nf-shellapi-shell_notifyiconw
  https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-registerhotkey
- Tesseract OCR：
  https://github.com/tesseract-ocr/tesseract
