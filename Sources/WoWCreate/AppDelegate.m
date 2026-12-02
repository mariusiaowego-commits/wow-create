#import "AppDelegate.h"
#import "FlowEngine.h"
#import "HotKeyMonitor.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

@interface WoWPanel : NSPanel
@end

@implementation WoWPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface AppDelegate ()
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) FlowEngine *engine;
@property (nonatomic, strong) HotKeyMonitor *hotKey;
@property (nonatomic, strong) NSPanel *panelWindow;
@property (nonatomic, strong) NSButton *panelToggleButton;
@property (nonatomic, strong) NSTextField *panelStatusLabel;
@property (nonatomic, strong) NSView *statusPill;
@property (nonatomic, strong) NSView *statusDot;
@property (nonatomic, strong) NSTextField *panelScreenLabel;
@property (nonatomic, strong) NSTextField *panelCountersLabel;
@property (nonatomic, strong) NSTextField *windowSizeLabel;
@property (nonatomic, strong) NSButton *checkWindowButton;
@property (nonatomic, strong) NSTextField *windowGuideLabel;
@property (nonatomic, strong) NSView *windowCard;
@property (nonatomic, strong) NSView *configCard;
@property (nonatomic, strong) NSTextField *mainNameLabel;
@property (nonatomic, strong) NSTextField *secondaryNameLabel;
@property (nonatomic, strong) NSTextField *hintLabel;
@property (nonatomic, strong) NSScrollView *logScrollView;
@property (nonatomic, strong) NSTextView *panelLogView;
@property (nonatomic, strong) NSTextField *logHeaderLabel;
@property (nonatomic, strong) NSButton *clearLogButton;
@property (nonatomic, strong) NSButton *logCopyButton;
@property (nonatomic, strong) NSButton *dryRunCheckbox;
@property (nonatomic, strong) NSButton *singleStepCheckbox;
@property (nonatomic, strong) NSPopUpButton *strategyPopUp;
@property (nonatomic, strong) NSButton *stepButton;
@property (nonatomic, strong) NSTextField *mainNameField;
@property (nonatomic, strong) NSTextField *secondaryNameField;
@property (nonatomic, strong) NSButton *hotKeyButton;
@property (nonatomic, strong) NSTextField *versionLabel;
@property (nonatomic, strong) NSTextField *permLabel;
@property (nonatomic, strong) NSTextField *headerTitleLabel;
@property (nonatomic, strong) NSTextField *headerSubLabel;
@property (nonatomic, copy) NSString *currentVersion;
@property (nonatomic, strong) NSWindow *hotKeyRecordWindow;
@property (nonatomic, strong) NSTextField *hotKeyRecordLabel;
@property (nonatomic, strong) id localKeyMonitor;
@property (nonatomic, strong) id globalKeyMonitor;
@property (nonatomic, copy, nullable) NSString *lastStatus;
@property (nonatomic, assign) BOOL pendingShowActivating;
@property (nonatomic, assign) NSInteger pendingShowAttempts;
@property (nonatomic, assign) BOOL anchorToClickPoint;
@property (nonatomic, assign) BOOL panelHasCustomOrigin;
@property (nonatomic, assign) BOOL anchoringPanel;
@property (nonatomic, strong, nullable) NSTimer *windowCheckTimer;
@property (nonatomic, strong) dispatch_queue_t windowCheckQueue;
@property (nonatomic, assign) BOOL windowCheckInFlight;
@end

static const CGFloat kPanelWidth = 520.0;
static const CGFloat kPanelHeight = 740.0;
static const CGFloat kPanelMargin = 22.0;
// 探针坐标按 1101×715（宽高比 1.54）标定：窗口太小或比例偏离都会让识别漂移。
static const CGFloat kMinWindowWidth = 1024.0;
static const CGFloat kMinWindowHeight = 667.0;
static const CGFloat kTargetWindowWidth = 1101.0;
static const CGFloat kTargetWindowHeight = 715.0;

static BOOL IsTargetWindowSizeValid(NSSize size) {
  return size.width >= kMinWindowWidth && size.height >= kMinWindowHeight;
}

static BOOL IsTargetWindowRatioValid(NSSize size) {
  if (size.height <= 0.0) return NO;
  CGFloat ratio = size.width / size.height;
  return ratio >= 1.45 && ratio <= 1.65;
}

static UInt32 CarbonModifiersFromEvent(NSEvent *event) {
  NSUInteger flags = event.modifierFlags;
  UInt32 modifiers = 0;
  if (flags & NSEventModifierFlagCommand) modifiers |= cmdKey;
  if (flags & NSEventModifierFlagOption) modifiers |= optionKey;
  if (flags & NSEventModifierFlagControl) modifiers |= controlKey;
  if (flags & NSEventModifierFlagShift) modifiers |= shiftKey;
  return modifiers;
}

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
  (void)notification;
  [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

  self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
  self.statusItem.button.toolTip = @"WoWCreate - 点击打开控制面板";
  self.statusItem.button.target = self;
  self.statusItem.button.action = @selector(togglePanel);
  [self updateStatusIconRunning:NO];

  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  UInt32 keyCode = (UInt32)[defaults integerForKey:@"StopHotKeyV2KeyCode"];
  if (keyCode == 0) keyCode = kVK_ANSI_K;
  UInt32 modifiers = (UInt32)[defaults integerForKey:@"StopHotKeyV2Modifiers"];
  if (modifiers == 0) modifiers = controlKey | optionKey | cmdKey | shiftKey;

  self.engine = [[FlowEngine alloc] init];
  self.windowCheckQueue = dispatch_queue_create("local.wowcreate.windowcheck", DISPATCH_QUEUE_SERIAL);
  [self.engine runInputSourceSelfTest];
  __weak AppDelegate *weakSelf = self;
  self.engine.onStateChange = ^(BOOL running, NSString *status) {
    dispatch_async(dispatch_get_main_queue(), ^{
      weakSelf.panelToggleButton.title = running ? @"停止自动化" : @"开启自动化";
      [weakSelf styleFlatButton:weakSelf.panelToggleButton
                      background:running
                        ? [NSColor colorWithSRGBRed:0.85 green:0.32 blue:0.30 alpha:1.0]
                        : [NSColor colorWithSRGBRed:0.24 green:0.50 blue:0.92 alpha:1.0]
                            text:[NSColor whiteColor]];
      weakSelf.panelStatusLabel.stringValue = [NSString stringWithFormat:@"状态：%@", status];
      [weakSelf updateStatusDot:running status:status];
      [weakSelf updateStatusIconRunning:running];
      weakSelf.stepButton.enabled = running && weakSelf.engine.singleStep;
      // 冷却/恢复期间引擎不截图，识别行会停在上一个界面，容易误读；这里显式标出来。
      if ([status containsString:@"冷却"]) {
        weakSelf.panelScreenLabel.stringValue = @"识别：冷却中，暂停截图";
      }
      // 运行中这些值已经写进引擎，改了也不会生效，还会把输入焦点从游戏抢走。
      weakSelf.mainNameField.enabled = !running;
      weakSelf.secondaryNameField.enabled = !running;
      weakSelf.strategyPopUp.enabled = !running;
      weakSelf.hotKeyButton.enabled = !running;
      if (![status isEqualToString:weakSelf.lastStatus]) {
        weakSelf.lastStatus = status;
        [weakSelf appendLog:status];
      }
    });
  };
  self.engine.onFlowUpdate = ^(NSString *screenName, NSInteger cycle, NSInteger failures, NSInteger actions) {
    dispatch_async(dispatch_get_main_queue(), ^{
      weakSelf.panelScreenLabel.stringValue = [NSString stringWithFormat:@"识别：%@", screenName];
      weakSelf.panelCountersLabel.stringValue =
        [NSString stringWithFormat:@"第 %ld 轮 · 失败 %ld · 操作 %ld",
                                   (long)cycle, (long)failures, (long)actions];
    });
  };

  self.hotKey = [[HotKeyMonitor alloc] initWithKeyCode:keyCode modifiers:modifiers];
  self.hotKey.onStop = ^{
    dispatch_async(dispatch_get_main_queue(), ^{
      [weakSelf.engine stop];
    });
  };
  [self.hotKey start];

  self.currentVersion = [self versionStringFromInfo:NSBundle.mainBundle.infoDictionary];

  [self showPanelActivating:NO];
  [self appendLog:[NSString stringWithFormat:@"WoWCreate %@ 已就绪", self.currentVersion ?: @"?"]];
}

- (void)updateStatusIconRunning:(BOOL)running {
  NSImage *image = [NSImage imageWithSystemSymbolName:(running ? @"w.circle.fill" : @"w.circle")
                             accessibilityDescription:@"WoWCreate"];
  image.template = YES;
  self.statusItem.button.image = image;
  self.statusItem.button.imagePosition = NSImageOnly;
  self.statusItem.button.toolTip = running ? @"WoWCreate - 自动化运行中" : @"WoWCreate - 点击打开控制面板";
}

- (void)updateStatusDot:(BOOL)running status:(NSString *)status {
  NSColor *color = [NSColor colorWithWhite:0.55 alpha:1.0];
  if (running) {
    color = [NSColor systemGreenColor];
  } else if ([status containsString:@"等待"] || [status containsString:@"暂停"]) {
    color = [NSColor systemOrangeColor];
  }
  self.statusDot.layer.backgroundColor = color.CGColor;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
  (void)notification;
  [self stopWindowCheckTimer];
  [self.engine stop];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)hasVisibleWindows {
  (void)sender;
  (void)hasVisibleWindows;
  [self showPanel];
  return YES;
}

- (void)buildPanelIfNeeded {
  if (self.panelWindow) return;

  CGFloat width = kPanelWidth;
  CGFloat height = kPanelHeight;
  CGFloat margin = kPanelMargin;
  CGFloat contentWidth = width - margin * 2.0;

  WoWPanel *panel = [[WoWPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                styleMask:NSWindowStyleMaskBorderless |
                                                          NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
  panel.opaque = NO;
  panel.backgroundColor = NSColor.clearColor;
  panel.hasShadow = YES;
  panel.delegate = self;
  panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
  panel.movableByWindowBackground = YES;
  panel.becomesKeyOnlyIfNeeded = YES;
  panel.floatingPanel = YES;
  panel.hidesOnDeactivate = NO;

  NSView *content = panel.contentView;
  content.wantsLayer = YES;
  content.layer.cornerRadius = 12;
  content.layer.masksToBounds = YES;
  content.layer.backgroundColor = [NSColor colorWithWhite:0.14 alpha:1.0].CGColor;
  content.layer.borderWidth = 1;
  content.layer.borderColor = [NSColor colorWithWhite:0.30 alpha:1.0].CGColor;

  // 1. 标题行
  NSTextField *headerTitle = [NSTextField labelWithString:@"WoW 建号自动化"];
  headerTitle.frame = NSMakeRect(margin, 702, 300, 18);
  headerTitle.font = [NSFont boldSystemFontOfSize:14];
  headerTitle.textColor = [NSColor colorWithWhite:0.92 alpha:1.0];
  [content addSubview:headerTitle];
  self.headerTitleLabel = headerTitle;

  NSTextField *headerSub = [NSTextField labelWithString:@"给哈来来的册库兄弟"];
  headerSub.frame = NSMakeRect(margin + 308, 704, contentWidth - 308, 16);
  headerSub.alignment = NSTextAlignmentRight;
  headerSub.font = [NSFont systemFontOfSize:10.5];
  headerSub.textColor = [NSColor colorWithWhite:0.45 alpha:1.0];
  [content addSubview:headerSub];
  self.headerSubLabel = headerSub;

  // 2. 操作行
  self.panelToggleButton = [NSButton buttonWithTitle:@"开启自动化" target:self action:@selector(toggleAutomation:)];
  self.panelToggleButton.frame = NSMakeRect(margin, 656, 176, 32);
  [self styleFlatButton:self.panelToggleButton
              background:[NSColor colorWithSRGBRed:0.24 green:0.50 blue:0.92 alpha:1.0]
                    text:[NSColor whiteColor]];
  [content addSubview:self.panelToggleButton];

  self.hotKeyButton = [NSButton buttonWithTitle:@"停止键" target:self action:@selector(changeStopHotKey:)];
  self.hotKeyButton.frame = NSMakeRect(margin + 188, 656, 172, 32);
  [self styleFlatButton:self.hotKeyButton
              background:[NSColor colorWithWhite:1.0 alpha:0.10]
                    text:[NSColor colorWithWhite:0.92 alpha:1.0]];
  [content addSubview:self.hotKeyButton];
  [self updateHotKeyButton];

  NSButton *quitButton = [NSButton buttonWithTitle:@"退出" target:self action:@selector(quitApp:)];
  quitButton.frame = NSMakeRect(width - margin - 104, 656, 104, 32);
  [self styleFlatButton:quitButton
              background:[NSColor colorWithWhite:1.0 alpha:0.06]
                    text:[NSColor colorWithWhite:0.72 alpha:1.0]];
  [content addSubview:quitButton];

  // 3. 状态卡片
  NSView *statusCard = [self makeCardWithFrame:NSMakeRect(margin, 566, contentWidth, 76)];
  [content addSubview:statusCard];
  self.statusPill = statusCard;

  self.statusDot = [[NSView alloc] initWithFrame:NSMakeRect(16, 46, 8, 8)];
  self.statusDot.wantsLayer = YES;
  self.statusDot.layer.cornerRadius = 4;
  [statusCard addSubview:self.statusDot];

  self.panelStatusLabel = [NSTextField labelWithString:@"状态：已停止"];
  self.panelStatusLabel.frame = NSMakeRect(34, 42, 424, 20);
  self.panelStatusLabel.font = [NSFont boldSystemFontOfSize:14];
  self.panelStatusLabel.textColor = [NSColor colorWithWhite:1.0 alpha:1.0];
  self.panelStatusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
  [statusCard addSubview:self.panelStatusLabel];
  [self updateStatusDot:NO status:@"已停止"];

  self.panelCountersLabel = [NSTextField labelWithString:@"第 0 轮 · 失败 0 · 操作 0"];
  self.panelCountersLabel.frame = NSMakeRect(300, 16, 158, 16);
  self.panelCountersLabel.alignment = NSTextAlignmentRight;
  self.panelCountersLabel.font = [NSFont systemFontOfSize:11.5];
  self.panelCountersLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
  [statusCard addSubview:self.panelCountersLabel];

  self.panelScreenLabel = [NSTextField labelWithString:@"识别：等待启动"];
  self.panelScreenLabel.frame = NSMakeRect(34, 16, 258, 16);
  self.panelScreenLabel.font = [NSFont systemFontOfSize:11];
  self.panelScreenLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
  self.panelScreenLabel.lineBreakMode = NSLineBreakByTruncatingTail;
  [statusCard addSubview:self.panelScreenLabel];

  // 4. 窗口尺寸卡片（指引常显，尺寸变化时只换文字、不动版面）
  NSView *windowCard = [self makeCardWithFrame:NSMakeRect(margin, 452, contentWidth, 100)];
  [content addSubview:windowCard];
  self.windowCard = windowCard;

  NSTextField *windowTitle = [NSTextField labelWithString:@"游戏窗口"];
  windowTitle.frame = NSMakeRect(16, 68, 76, 18);
  windowTitle.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
  windowTitle.textColor = [NSColor colorWithWhite:0.55 alpha:1.0];
  [windowCard addSubview:windowTitle];

  self.windowSizeLabel = [NSTextField labelWithString:@"未检测到 WoW 窗口"];
  self.windowSizeLabel.frame = NSMakeRect(100, 66, 290, 20);
  self.windowSizeLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
  self.windowSizeLabel.textColor = [NSColor colorWithWhite:0.65 alpha:1.0];
  self.windowSizeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
  [windowCard addSubview:self.windowSizeLabel];

  self.checkWindowButton = [NSButton buttonWithTitle:@"检测" target:self action:@selector(checkWindowNow:)];
  self.checkWindowButton.frame = NSMakeRect(contentWidth - 72, 62, 56, 22);
  self.checkWindowButton.bezelStyle = NSBezelStyleRounded;
  self.checkWindowButton.controlSize = NSControlSizeSmall;
  self.checkWindowButton.font = [NSFont systemFontOfSize:12];
  [windowCard addSubview:self.checkWindowButton];

  self.windowGuideLabel = [NSTextField labelWithString:
    @"打开 WoW 并停留在连接/选服界面，本行每 2 秒自动复查。"];
  self.windowGuideLabel.frame = NSMakeRect(16, 12, contentWidth - 32, 44);
  self.windowGuideLabel.font = [NSFont systemFontOfSize:11];
  self.windowGuideLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
  self.windowGuideLabel.lineBreakMode = NSLineBreakByWordWrapping;
  self.windowGuideLabel.usesSingleLineMode = NO;
  self.windowGuideLabel.maximumNumberOfLines = 3;
  [windowCard addSubview:self.windowGuideLabel];

  // 5. 配置卡片
  NSView *configCard = [self makeCardWithFrame:NSMakeRect(margin, 340, contentWidth, 98)];
  [content addSubview:configCard];
  self.configCard = configCard;

  self.mainNameLabel = [NSTextField labelWithString:@"主名"];
  self.mainNameLabel.frame = NSMakeRect(16, 63, 32, 18);
  self.mainNameLabel.font = [NSFont systemFontOfSize:12];
  [configCard addSubview:self.mainNameLabel];

  self.mainNameField = [[NSTextField alloc] initWithFrame:NSMakeRect(52, 56, 180, 26)];
  self.mainNameField.font = [NSFont systemFontOfSize:13];
  self.mainNameField.stringValue = [NSUserDefaults.standardUserDefaults stringForKey:@"MainName"] ?: @"ask";
  self.mainNameField.placeholderString = @"ask";
  [configCard addSubview:self.mainNameField];

  self.secondaryNameLabel = [NSTextField labelWithString:@"副名"];
  self.secondaryNameLabel.frame = NSMakeRect(244, 63, 32, 18);
  self.secondaryNameLabel.font = [NSFont systemFontOfSize:12];
  [configCard addSubview:self.secondaryNameLabel];

  self.secondaryNameField = [[NSTextField alloc] initWithFrame:NSMakeRect(280, 56, 180, 26)];
  self.secondaryNameField.font = [NSFont systemFontOfSize:13];
  self.secondaryNameField.stringValue = [NSUserDefaults.standardUserDefaults stringForKey:@"SecondaryName"] ?: @"timemachine";
  self.secondaryNameField.placeholderString = @"timemachine";
  [configCard addSubview:self.secondaryNameField];

  self.dryRunCheckbox = [NSButton checkboxWithTitle:@"演练（不点击）" target:self action:@selector(toggleDryRun:)];
  self.dryRunCheckbox.state = NSControlStateValueOff;
  self.dryRunCheckbox.frame = NSMakeRect(16, 17, 110, 20);
  [configCard addSubview:self.dryRunCheckbox];

  self.singleStepCheckbox = [NSButton checkboxWithTitle:@"单步模式" target:self action:@selector(toggleSingleStep:)];
  self.singleStepCheckbox.state = NSControlStateValueOff;
  self.singleStepCheckbox.frame = NSMakeRect(128, 17, 84, 20);
  [configCard addSubview:self.singleStepCheckbox];

  // 失败后怎么继续：方案1 退回登录重走全流程，方案2 留在命名界面直接再提交。
  self.strategyPopUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(220, 12, 150, 26) pullsDown:NO];
  [self.strategyPopUp addItemsWithTitles:@[@"方案1 回退重连", @"方案2 原地重提"]];
  self.strategyPopUp.font = [NSFont systemFontOfSize:12];
  self.strategyPopUp.target = self;
  self.strategyPopUp.action = @selector(changeStrategy:);
  // 没选过时默认方案2：全键盘操作，不依赖“后退”这类合成点击。
  BOOL strategyChosen = [NSUserDefaults.standardUserDefaults objectForKey:@"wow.strategy"] != nil;
  NSInteger savedStrategy = [NSUserDefaults.standardUserDefaults integerForKey:@"wow.strategy"];
  [self.strategyPopUp selectItemAtIndex:(strategyChosen && savedStrategy == FlowStrategyBackout) ? 0 : 1];
  [configCard addSubview:self.strategyPopUp];

  self.stepButton = [NSButton buttonWithTitle:@"执行一步" target:self action:@selector(stepOnce:)];
  self.stepButton.bezelStyle = NSBezelStyleRounded;
  self.stepButton.frame = NSMakeRect(contentWidth - 100, 12, 84, 26);
  self.stepButton.enabled = NO;
  [configCard addSubview:self.stepButton];

  // 6. 提示文案
  self.hintLabel = [NSTextField labelWithString:
    @"面板常驻不抢焦点；停止键见上方按钮，点击可重录。\n方案2 = 原地重提 20 次 → 回退重连 → 再 20 次，直到建号成功。"];
  self.hintLabel.frame = NSMakeRect(margin, 296, contentWidth, 32);
  self.hintLabel.font = [NSFont systemFontOfSize:11];
  self.hintLabel.textColor = [NSColor colorWithWhite:0.58 alpha:1.0];
  self.hintLabel.lineBreakMode = NSLineBreakByWordWrapping;
  self.hintLabel.usesSingleLineMode = NO;
  self.hintLabel.maximumNumberOfLines = 3;
  [content addSubview:self.hintLabel];

  // 7. 日志区（标题行 + 控制台）
  NSTextField *logHeader = [NSTextField labelWithString:@"运行日志"];
  logHeader.frame = NSMakeRect(margin, 270, 120, 16);
  logHeader.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
  logHeader.textColor = [NSColor colorWithWhite:0.55 alpha:1.0];
  [content addSubview:logHeader];
  self.logHeaderLabel = logHeader;

  NSButton *clearLogButton = [NSButton buttonWithTitle:@"清空" target:self action:@selector(clearLog:)];
  clearLogButton.frame = NSMakeRect(382, 266, 44, 20);
  clearLogButton.bezelStyle = NSBezelStyleInline;
  clearLogButton.bordered = NO;
  clearLogButton.font = [NSFont systemFontOfSize:11];
  clearLogButton.contentTintColor = [NSColor colorWithWhite:0.55 alpha:1.0];
  [content addSubview:clearLogButton];
  self.clearLogButton = clearLogButton;

  NSButton *copyLogButton = [NSButton buttonWithTitle:@"复制" target:self action:@selector(copyLog:)];
  copyLogButton.frame = NSMakeRect(430, 266, 46, 20);
  copyLogButton.bezelStyle = NSBezelStyleInline;
  copyLogButton.bordered = NO;
  copyLogButton.font = [NSFont systemFontOfSize:11];
  copyLogButton.contentTintColor = [NSColor colorWithWhite:0.55 alpha:1.0];
  [content addSubview:copyLogButton];
  self.logCopyButton = copyLogButton;

  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(margin, 78, contentWidth, 184)];
  scroll.hasVerticalScroller = YES;
  scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  scroll.borderType = NSBezelBorder;
  scroll.drawsBackground = YES;
  scroll.backgroundColor = [NSColor colorWithWhite:0.10 alpha:1.0];

  NSTextView *logView = [[NSTextView alloc] initWithFrame:NSZeroRect];
  logView.editable = NO;
  logView.selectable = YES;
  logView.font = [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular];
  logView.textColor = [NSColor colorWithWhite:0.92 alpha:1.0];
  logView.backgroundColor = [NSColor colorWithWhite:0.10 alpha:1.0];
  logView.drawsBackground = YES;
  logView.typingAttributes = @{
    NSForegroundColorAttributeName: [NSColor colorWithWhite:0.92 alpha:1.0],
    NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular]
  };
  logView.selectedTextAttributes = @{
    NSBackgroundColorAttributeName: [NSColor selectedTextBackgroundColor],
    NSForegroundColorAttributeName: [NSColor whiteColor]
  };
  logView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  logView.verticallyResizable = YES;
  logView.horizontallyResizable = NO;
  logView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
  logView.textContainer.widthTracksTextView = YES;
  scroll.documentView = logView;
  [content addSubview:scroll];

  self.logScrollView = scroll;
  self.panelLogView = logView;

  // 8. 底部版本行 + 权限行
  self.versionLabel = [NSTextField labelWithString:@"版本：读取中…"];
  self.versionLabel.frame = NSMakeRect(margin, 44, contentWidth, 14);
  self.versionLabel.font = [NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightRegular];
  self.versionLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
  self.versionLabel.lineBreakMode = NSLineBreakByTruncatingTail;
  [content addSubview:self.versionLabel];

  self.permLabel = [NSTextField labelWithString:@"权限：检查中…"];
  self.permLabel.frame = NSMakeRect(margin, 26, contentWidth, 14);
  self.permLabel.font = [NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightRegular];
  self.permLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
  self.permLabel.lineBreakMode = NSLineBreakByTruncatingTail;
  [content addSubview:self.permLabel];

  self.panelWindow = panel;
  if ([NSUserDefaults.standardUserDefaults stringForKey:@"PanelCustomFrame"].length) {
    self.panelHasCustomOrigin = YES;
  }
}

- (void)styleFlatButton:(NSButton *)button background:(NSColor *)background text:(NSColor *)text {
  button.bezelStyle = NSBezelStyleInline;
  button.bordered = NO;
  button.wantsLayer = YES;
  button.layer.cornerRadius = 7;
  button.layer.backgroundColor = background.CGColor;
  button.contentTintColor = text;
  button.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
}

- (NSView *)makeCardWithFrame:(NSRect)frame {
  NSView *card = [[NSView alloc] initWithFrame:frame];
  card.wantsLayer = YES;
  card.layer.cornerRadius = 10;
  card.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.055].CGColor;
  card.layer.borderWidth = 1;
  card.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.09].CGColor;
  return card;
}

- (BOOL)anchorPanelToStatusItem {
  NSRect panelFrame = self.panelWindow.frame;
  if (self.panelHasCustomOrigin) {
    NSRect saved = NSRectFromString(
      [NSUserDefaults.standardUserDefaults stringForKey:@"PanelCustomFrame"]);
    if (!NSIsEmptyRect(saved)) {
      NSScreen *host = NSScreen.mainScreen;
      CGFloat best = -1;
      for (NSScreen *candidate in NSScreen.screens) {
        NSRect overlap = NSIntersectionRect(saved, candidate.visibleFrame);
        CGFloat area = NSWidth(overlap) * NSHeight(overlap);
        if (area > best) {
          best = area;
          host = candidate;
        }
      }
      NSRect vf = host.visibleFrame;
      CGFloat x = MIN(MAX(NSMinX(saved), NSMinX(vf)), NSMaxX(vf) - NSWidth(panelFrame));
      CGFloat y = MIN(MAX(NSMinY(saved), NSMinY(vf)), NSMaxY(vf) - NSHeight(panelFrame));
      self.anchoringPanel = YES;
      [self.panelWindow setFrameOrigin:NSMakePoint(x, y)];
      self.anchoringPanel = NO;
      return YES;
    }
  }
  NSPoint anchorPoint = NSZeroPoint;
  NSScreen *screen = nil;
  if (self.anchorToClickPoint) {
    anchorPoint = NSEvent.mouseLocation;
    for (NSScreen *candidate in NSScreen.screens) {
      if (NSPointInRect(anchorPoint, candidate.frame) &&
          anchorPoint.y > NSMaxY(candidate.visibleFrame)) {
        screen = candidate;
        break;
      }
    }
    if (!screen) anchorPoint = NSZeroPoint;
  }
  if (!screen) {
    NSWindow *statusWindow = self.statusItem.button.window;
    if (!statusWindow) return NO;
    NSRect buttonRect = [self.statusItem.button convertRect:self.statusItem.button.bounds toView:nil];
    NSRect statusFrame = [statusWindow convertRectToScreen:buttonRect];
    NSPoint statusMid = NSMakePoint(NSMidX(statusFrame), NSMidY(statusFrame));
    NSScreen *statusScreen = nil;
    for (NSScreen *candidate in NSScreen.screens) {
      if (NSPointInRect(statusMid, candidate.frame) &&
          NSMinY(statusFrame) >= NSMaxY(candidate.visibleFrame) - 1) {
        statusScreen = candidate;
        break;
      }
    }
    if (!statusScreen) return NO;
    screen = statusScreen;
    NSPoint mouse = NSEvent.mouseLocation;
    for (NSScreen *candidate in NSScreen.screens) {
      if (NSPointInRect(mouse, candidate.frame)) {
        screen = candidate;
        break;
      }
    }
    CGFloat localX = NSMidX(statusFrame) - NSMinX(statusScreen.frame);
    anchorPoint = NSMakePoint(NSMinX(screen.frame) + localX, NSMinY(statusFrame));
  }

  NSRect screenFrame = screen.visibleFrame;
  CGFloat x = anchorPoint.x - NSWidth(panelFrame) / 2;
  CGFloat y = NSMaxY(screenFrame) - NSHeight(panelFrame) - 4;
  x = MAX(NSMinX(screenFrame), MIN(x, NSMaxX(screenFrame) - NSWidth(panelFrame)));
  y = MAX(NSMinY(screenFrame), y);
  self.anchoringPanel = YES;
  [self.panelWindow setFrameOrigin:NSMakePoint(x, y)];
  self.anchoringPanel = NO;
  return YES;
}

- (void)windowDidMove:(NSNotification *)notification {
  if (notification.object != self.panelWindow || self.anchoringPanel) return;
  if (!self.panelWindow.isVisible) return;
  if ((NSEvent.pressedMouseButtons & 1) == 0) return;
  self.panelHasCustomOrigin = YES;
  [NSUserDefaults.standardUserDefaults setObject:NSStringFromRect(self.panelWindow.frame)
                                          forKey:@"PanelCustomFrame"];
}

- (void)togglePanel {
  if (self.panelWindow.isVisible) {
    [self hidePanel];
  } else {
    self.anchorToClickPoint = YES;
    [self showPanel];
    self.anchorToClickPoint = NO;
  }
}

- (void)showPanel {
  [self showPanelActivating:YES];
}

- (void)showPanelActivating:(BOOL)activating {
  [self buildPanelIfNeeded];
  self.engine.panelOpen = YES;
  [self refreshVersionInfo];
  if (![self anchorPanelToStatusItem]) {
    [self.panelWindow orderOut:nil];
    self.pendingShowActivating = activating;
    self.pendingShowAttempts = 0;
    [self schedulePendingShow];
    return;
  }
  self.pendingShowAttempts = 0;
  if (self.engine.isRunning) {
    [self.panelWindow orderFrontRegardless];
  } else if (activating) {
    [self.panelWindow makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
  } else {
    [self.panelWindow orderFrontRegardless];
  }
  [self startWindowCheckTimer];
  [self scheduleReanchor];
}

- (void)schedulePendingShow {
  if (self.pendingShowAttempts >= 40) return;
  self.pendingShowAttempts += 1;
  __weak AppDelegate *weakSelf = self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
    AppDelegate *strongSelf = weakSelf;
    if (!strongSelf || !strongSelf.pendingShowAttempts) return;
    if ([strongSelf anchorPanelToStatusItem]) {
      BOOL activating = strongSelf.pendingShowActivating;
      strongSelf.pendingShowAttempts = 0;
      if (strongSelf.engine.isRunning || !activating) {
        [strongSelf.panelWindow orderFrontRegardless];
      } else {
        [strongSelf.panelWindow makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
      }
      [strongSelf startWindowCheckTimer];
      [strongSelf scheduleReanchor];
    } else {
      [strongSelf schedulePendingShow];
    }
  });
}

- (void)scheduleReanchor {
  __weak AppDelegate *weakSelf = self;
  for (NSNumber *delay in @[@0.2, @0.6, @1.2]) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
      AppDelegate *strongSelf = weakSelf;
      if (!strongSelf || !strongSelf.panelWindow.isVisible) return;
      [strongSelf anchorPanelToStatusItem];
    });
  }
}

- (void)hidePanel {
  self.pendingShowAttempts = 0;
  [self stopWindowCheckTimer];
  [self.panelWindow orderOut:nil];
  self.engine.panelOpen = NO;
  if (self.engine.isRunning && NSApp.isActive) {
    [self activateTargetApplication];
  }
}

- (void)startWindowCheckTimer {
  [self stopWindowCheckTimer];
  [self refreshWindowSize];
  self.windowCheckTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                                                           target:self
                                                         selector:@selector(windowCheckTimerFired:)
                                                         userInfo:nil
                                                          repeats:YES];
}

- (void)stopWindowCheckTimer {
  if (self.windowCheckTimer) {
    [self.windowCheckTimer invalidate];
    self.windowCheckTimer = nil;
  }
}

- (void)windowCheckTimerFired:(NSTimer *)timer {
  (void)timer;
  if (!self.panelWindow.isVisible) {
    [self stopWindowCheckTimer];
    return;
  }
  [self refreshWindowSize];
}

- (void)checkWindowNow:(id)sender {
  (void)sender;
  [self refreshWindowSize];
}

- (void)refreshWindowSize {
  if (!self.windowSizeLabel || self.windowCheckInFlight) return;
  self.windowCheckInFlight = YES;
  __weak AppDelegate *weakSelf = self;
  dispatch_async(self.windowCheckQueue, ^{
    AppDelegate *strongSelf = weakSelf;
    if (!strongSelf) return;
    NSSize size = [strongSelf.engine targetWindowSize];
    dispatch_async(dispatch_get_main_queue(), ^{
      AppDelegate *mainSelf = weakSelf;
      if (!mainSelf) return;
      mainSelf.windowCheckInFlight = NO;
      [mainSelf applyWindowSize:size];
    });
  });
}

- (void)applyWindowSize:(NSSize)size {
  if (!self.windowSizeLabel) return;
  NSFont *baseFont = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
  NSFont *badgeFont = [NSFont boldSystemFontOfSize:12];
  NSColor *okGreen = [NSColor colorWithRed:0.30 green:0.82 blue:0.55 alpha:1.0];
  NSColor *warnOrange = [NSColor colorWithRed:0.95 green:0.62 blue:0.20 alpha:1.0];
  NSString *guide = @"";

  if (size.width <= 0.0 || size.height <= 0.0) {
    NSDictionary *attrs = @{
      NSFontAttributeName: baseFont,
      NSForegroundColorAttributeName: [NSColor colorWithWhite:0.65 alpha:1.0]
    };
    self.windowSizeLabel.attributedStringValue =
      [[NSAttributedString alloc] initWithString:@"未检测到 WoW 窗口" attributes:attrs];
    guide = @"打开 WoW 并停留在连接/选服界面，本行每 2 秒自动复查。\n"
            @"找到窗口后，这里会显示当前尺寸和是否可用。";
  } else {
    long width = lround(size.width);
    long height = lround(size.height);
    BOOL sizeOK = IsTargetWindowSizeValid(size);
    BOOL ratioOK = IsTargetWindowRatioValid(size);
    NSString *prefix = [NSString stringWithFormat:@"窗口 %ld×%ld ", width, height];
    NSString *badge = @"";
    NSColor *textColor = [NSColor colorWithWhite:0.86 alpha:1.0];
    NSColor *badgeColor = okGreen;

    if (sizeOK && ratioOK) {
      badge = @"✓ 合适";
      guide = @"尺寸合适，可以开始。运行中不要再拖动 WoW 窗口。\n"
              @"目标 1101×715（最低 1024×667）。";
    } else if (!sizeOK) {
      badge = @"⚠ 太小";
      badgeColor = warnOrange;
      textColor = warnOrange;
      guide = @"把 WoW 窗口右下角往右下拖：目标 1101×715，最低 1024×667。\n"
              @"松手后 2 秒自动复查，也可以点右侧“检测”。";
    } else {
      badge = @"⚠ 比例偏";
      badgeColor = warnOrange;
      textColor = warnOrange;
      CGFloat ratio = size.height > 0 ? size.width / size.height : 0;
      guide = [NSString stringWithFormat:@"宽高比 %.2f 偏离标定值 1.54，识别坐标会漂移。", ratio];
      guide = [guide stringByAppendingString:@"\n把窗口拉到 1101×715 再开始。"];
    }

    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc] init];
    [attributed appendAttributedString:[[NSAttributedString alloc] initWithString:prefix attributes:@{
      NSFontAttributeName: baseFont,
      NSForegroundColorAttributeName: textColor
    }]];
    [attributed appendAttributedString:[[NSAttributedString alloc] initWithString:badge attributes:@{
      NSFontAttributeName: badgeFont,
      NSForegroundColorAttributeName: badgeColor
    }]];
    self.windowSizeLabel.attributedStringValue = attributed;
  }

  self.windowGuideLabel.stringValue = guide;
}

- (NSString *)versionStringFromInfo:(NSDictionary *)info {
  NSString *version = info[@"CFBundleShortVersionString"] ?: @"?";
  NSString *build = info[@"CFBundleVersion"] ?: @"?";
  NSString *time = info[@"WoWCreateBuildTime"] ?: @"?";
  return [NSString stringWithFormat:@"v%@ · %@ · %@", version, build, time];
}

- (void)refreshVersionInfo {
  if (!self.versionLabel) return;
  if (!self.currentVersion) {
    self.currentVersion = [self versionStringFromInfo:NSBundle.mainBundle.infoDictionary];
  }
  NSString *plistPath = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Contents/Info.plist"];
  NSDictionary *diskInfo = [NSDictionary dictionaryWithContentsOfFile:plistPath];
  NSMutableString *text = [NSMutableString stringWithFormat:@"版本 %@", self.currentVersion];
  if (!diskInfo) {
    [text appendString:@" · 磁盘读取失败（可能正在重建）"];
    self.versionLabel.textColor = [NSColor systemOrangeColor];
  } else {
    NSString *diskVersion = [self versionStringFromInfo:diskInfo];
    if ([diskVersion isEqualToString:self.currentVersion]) {
      [text appendString:@" · 磁盘 ✓ 已是最新"];
      self.versionLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
    } else {
      [text appendString:@" · 磁盘 ⚠ 已更新，重启 App"];
      self.versionLabel.textColor = [NSColor systemOrangeColor];
    }
  }
  self.versionLabel.stringValue = text;

  BOOL axTrusted = AXIsProcessTrusted();
  BOOL screenReady = CGPreflightScreenCaptureAccess();
  NSMutableString *perm = [NSMutableString stringWithString:@"权限 "];
  [perm appendFormat:@"辅助功能 %@ · 屏幕录制 %@", axTrusted ? @"✓" : @"✗",
                           screenReady ? @"✓" : @"✗"];
  if (!axTrusted || !screenReady) {
    [perm appendString:@"（授权后需重启 App）"];
    self.permLabel.textColor = [NSColor systemOrangeColor];
  } else {
    self.permLabel.textColor = [NSColor colorWithWhite:0.62 alpha:1.0];
  }
  self.permLabel.stringValue = perm;
}
- (void)appendLog:(NSString *)message {
  if (!self.panelLogView || !message) return;
  NSString *line = [NSString stringWithFormat:@"%@  %@\n",
                    [NSDateFormatter localizedStringFromDate:[NSDate date]
                                                  dateStyle:NSDateFormatterNoStyle
                                                  timeStyle:NSDateFormatterMediumStyle],
                    message];
  NSDictionary *attributes = @{
    NSForegroundColorAttributeName: [NSColor colorWithWhite:0.92 alpha:1.0],
    NSFontAttributeName: [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular]
  };
  [self.panelLogView.textStorage
    appendAttributedString:[[NSAttributedString alloc] initWithString:line attributes:attributes]];
  [self.panelLogView scrollToEndOfDocument:nil];
}

- (void)clearLog:(id)sender {
  (void)sender;
  self.panelLogView.string = @"";
}

- (void)copyLog:(id)sender {
  (void)sender;
  NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
  [pasteboard clearContents];
  [pasteboard setString:self.panelLogView.string ?: @"" forType:NSPasteboardTypeString];
}

- (void)toggleDryRun:(id)sender {
  (void)sender;
  self.engine.dryRun = self.dryRunCheckbox.state == NSControlStateValueOn;
}

- (void)toggleSingleStep:(id)sender {
  (void)sender;
  self.engine.singleStep = self.singleStepCheckbox.state == NSControlStateValueOn;
  self.stepButton.enabled = self.engine.isRunning && self.engine.singleStep;
}

- (void)stepOnce:(id)sender {
  (void)sender;
  [self.engine stepOnce];
}

- (void)changeStrategy:(id)sender {
  (void)sender;
  NSInteger index = self.strategyPopUp.indexOfSelectedItem;
  [NSUserDefaults.standardUserDefaults setInteger:index forKey:@"wow.strategy"];
  self.engine.strategy = index == FlowStrategyResubmit ? FlowStrategyResubmit : FlowStrategyBackout;
  [self appendLog:index == FlowStrategyResubmit ? @"已选择方案2：原地重提" : @"已选择方案1：回退重连"];
}

- (void)toggleAutomation:(id)sender {
  (void)sender;
  if (self.engine.isRunning) {
    [self.engine stop];
    return;
  }

  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  [defaults setObject:self.mainNameField.stringValue forKey:@"MainName"];
  [defaults setObject:self.secondaryNameField.stringValue forKey:@"SecondaryName"];
  [defaults synchronize];

  self.engine.mainName = self.mainNameField.stringValue;
  self.engine.secondaryName = self.secondaryNameField.stringValue;
  self.engine.dryRun = self.dryRunCheckbox.state == NSControlStateValueOn;
  self.engine.singleStep = self.singleStepCheckbox.state == NSControlStateValueOn;
  self.engine.strategy = self.strategyPopUp.indexOfSelectedItem == FlowStrategyResubmit
    ? FlowStrategyResubmit : FlowStrategyBackout;

  if (!AXIsProcessTrusted()) {
    NSDictionary *options = @{(__bridge id)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    [self appendLog:@"缺少辅助功能权限，已弹出系统授权提示。勾选 WoWCreate 后再点“开启自动化”"];
    return;
  }
  if (!CGPreflightScreenCaptureAccess()) {
    CGRequestScreenCaptureAccess();
    [self appendLog:@"缺少屏幕录制权限，已弹出系统授权提示。授权后请重启 App"];
    return;
  }
  self.stepButton.enabled = self.engine.singleStep;

  NSSize size = [self.engine targetWindowSize];
  if (size.width > 0 && (!IsTargetWindowSizeValid(size) || !IsTargetWindowRatioValid(size))) {
    [self appendLog:[NSString stringWithFormat:
      @"⚠ WoW 窗口当前是 %ld×%ld，不合格容易误判，建议先调到 %ld×%ld",
      (long)lround(size.width), (long)lround(size.height),
      (long)kTargetWindowWidth, (long)kTargetWindowHeight]];
  }

  [self activateTargetApplication];
  self.engine.panelOpen = NO;
  [self.panelWindow orderFrontRegardless];
  [self.engine startWithProcessName:@"World of Warcraft"];
}

- (void)activateTargetApplication {
  for (NSRunningApplication *application in NSWorkspace.sharedWorkspace.runningApplications) {
    NSString *name = application.localizedName.lowercaseString ?: @"";
    if ([name containsString:@"world of warcraft"] ||
        [name containsString:@"魔兽世界"] ||
        [name isEqualToString:@"wow"]) {
      [application unhide];
      if (@available(macOS 14.0, *)) {
        [application activateFromApplication:NSRunningApplication.currentApplication options:0];
      } else {
        [application activateWithOptions:NSApplicationActivateIgnoringOtherApps];
      }
      return;
    }
  }
}

- (void)updateHotKeyButton {
  if (!self.hotKeyButton || !self.hotKey) return;
  NSString *display = [HotKeyMonitor displayStringForKeyCode:self.hotKey.keyCode modifiers:self.hotKey.modifiers];
  self.hotKeyButton.title = [NSString stringWithFormat:@"停止键：%@", display];
}

- (void)changeStopHotKey:(id)sender {
  (void)sender;
  [self stopHotKeyRecordingMonitors];

  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 380, 130)
                                                 styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  window.title = @"设置全局停止键";
  window.delegate = self;

  NSTextField *label = [NSTextField labelWithString:@"按下新组合键（Esc 取消）"];
  label.frame = NSMakeRect(20, 76, 340, 34);
  label.lineBreakMode = NSLineBreakByWordWrapping;
  [[window contentView] addSubview:label];

  NSTextField *note = [NSTextField labelWithString:@"至少包含 Command / Control / Option 之一"];
  note.frame = NSMakeRect(20, 48, 340, 18);
  note.font = [NSFont systemFontOfSize:11];
  note.textColor = [NSColor secondaryLabelColor];
  [[window contentView] addSubview:note];

  self.hotKeyRecordWindow = window;
  self.hotKeyRecordLabel = label;
  [window center];
  [window makeKeyAndOrderFront:nil];

  __weak AppDelegate *weakSelf = self;
  self.localKeyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
    if ([weakSelf handleRecordedKeyEvent:event]) return nil;
    return event;
  }];
  self.globalKeyMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^(NSEvent *event) {
    [weakSelf handleRecordedKeyEvent:event];
  }];
}

- (BOOL)handleRecordedKeyEvent:(NSEvent *)event {
  if (!self.hotKeyRecordWindow.isVisible) return NO;

  UInt32 keyCode = (UInt32)event.keyCode;
  if (keyCode == kVK_Escape) {
    [self cancelHotKeyRecording];
    return YES;
  }

  UInt32 modifiers = CarbonModifiersFromEvent(event);
  if (!(modifiers & (controlKey | optionKey | cmdKey))) {
    self.hotKeyRecordLabel.stringValue = @"请至少带 Command / Control / Option，再按一次";
    return YES;
  }

  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  [defaults setInteger:(NSInteger)keyCode forKey:@"StopHotKeyV2KeyCode"];
  [defaults setInteger:(NSInteger)modifiers forKey:@"StopHotKeyV2Modifiers"];
  [defaults synchronize];
  [self.hotKey setKeyCode:keyCode modifiers:modifiers];
  [self updateHotKeyButton];
  [self appendLog:[NSString stringWithFormat:@"全局停止键已改为 %@",
                   [HotKeyMonitor displayStringForKeyCode:keyCode modifiers:modifiers]]];
  [self cancelHotKeyRecording];
  return YES;
}

- (void)stopHotKeyRecordingMonitors {
  if (self.localKeyMonitor) {
    [NSEvent removeMonitor:self.localKeyMonitor];
    self.localKeyMonitor = nil;
  }
  if (self.globalKeyMonitor) {
    [NSEvent removeMonitor:self.globalKeyMonitor];
    self.globalKeyMonitor = nil;
  }
}

- (void)cancelHotKeyRecording {
  [self stopHotKeyRecordingMonitors];
  [self.hotKeyRecordWindow orderOut:nil];
  self.hotKeyRecordWindow = nil;
  self.hotKeyRecordLabel = nil;
}

- (void)quitApp:(id)sender {
  (void)sender;
  [NSApp terminate:nil];
}

- (BOOL)windowShouldClose:(NSWindow *)window {
  if (window == self.hotKeyRecordWindow) {
    [self cancelHotKeyRecording];
    return NO;
  }
  [self hidePanel];
  return NO;
}
@end
