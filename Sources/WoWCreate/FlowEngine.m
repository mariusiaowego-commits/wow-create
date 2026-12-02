#import "FlowEngine.h"
#import "FlowProfile.h"
#import "ScreenCapture.h"
#import <ApplicationServices/ApplicationServices.h>
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <math.h>
#import <Vision/Vision.h>

@interface FlowEngine ()
@property (atomic, assign, readwrite) BOOL isRunning;
@property (atomic, assign) BOOL typing;
@property (atomic, copy) NSString *processName;
@property (nonatomic, strong) ScreenCapture *capture;
@property (nonatomic, strong, nullable) NSTimer *timer;
@property (nonatomic, strong) dispatch_queue_t inputQueue;

@property (nonatomic, assign) FlowScreen lastScreen;
@property (nonatomic, strong, nullable) NSDate *nextActionAt;
@property (nonatomic, strong, nullable) NSDate *startedAt;
@property (nonatomic, strong, nullable) NSDate *lastProgressAt;
@property (nonatomic, strong, nullable) NSDate *focusGraceUntil;
@property (nonatomic, assign) BOOL focusAcquired;
@property (nonatomic, strong, nullable) id focusObserver;
@property (nonatomic, strong, nullable) NSDate *focusGuardUntil;
@property (nonatomic, strong, nullable) NSDate *focusLostAt;
@property (nonatomic, copy, nullable) NSString *focusLostApp;
@property (nonatomic, assign) NSInteger focusRecoveries;
@property (nonatomic, assign) NSInteger overlayKills;
@property (nonatomic, assign) CGRect windowBounds;
@property (nonatomic, assign) CGRect contentRect;
@property (nonatomic, assign) NSInteger geometryTicks;

@property (nonatomic, assign) NSInteger creationStep;
@property (nonatomic, assign) NSInteger creationClicks;
@property (nonatomic, strong, nullable) NSDate *creationStepAt;
@property (nonatomic, assign) NSInteger creationRetries;
@property (nonatomic, assign) NSInteger namingStep;
@property (nonatomic, assign) NSInteger namingFillRetries;
@property (nonatomic, assign) BOOL namingBusy;
@property (nonatomic, strong, nullable) NSDate *namingReadyAt;
@property (nonatomic, strong, nullable) NSDate *namingSubmitNotBefore;
@property (nonatomic, assign) NSInteger submitAttempts;
@property (nonatomic, strong, nullable) NSDate *submitLastAt;
@property (nonatomic, strong, nullable) NSDate *submitStartedAt;
@property (nonatomic, assign) NSInteger dialogAttempts;
@property (nonatomic, strong, nullable) NSDate *dialogLastAt;
@property (nonatomic, strong, nullable) NSDate *dialogAbsentSince;
@property (nonatomic, strong, nullable) NSDate *dialogSeenAt;
@property (nonatomic, assign) BOOL dialogWaitLogged;
@property (nonatomic, assign) BOOL dialogGraceExpiredLogged;
@property (nonatomic, assign) NSInteger recoveryRounds;
@property (nonatomic, strong, nullable) NSDate *recoveryCooldownUntil;
@property (nonatomic, copy, nullable) NSString *recoveryReason;
@property (nonatomic, assign) BOOL recoveryLogged;
@property (nonatomic, strong, nullable) NSDate *lastAttemptAt;
@property (nonatomic, assign) BOOL resubmitPending;
@property (nonatomic, strong, nullable) NSDate *resubmitPendingSince;
@property (nonatomic, assign) NSInteger resubmitCount;
@property (nonatomic, assign) BOOL pendingBackout;
@property (nonatomic, assign) pid_t windowPid;
@property (nonatomic, assign) BOOL rulePvPClicked;
@property (nonatomic, assign) BOOL dialogHandled;
@property (nonatomic, assign) BOOL dialogFromSubmit;
@property (nonatomic, assign) BOOL singleStepPaused;
@property (nonatomic, assign, readwrite) NSInteger cycleCount;
@property (nonatomic, assign, readwrite) NSInteger failureCount;
@property (nonatomic, assign, readwrite) NSInteger actionCount;
@property (nonatomic, strong, nullable) NSDate *submittedAt;
@property (nonatomic, assign) BOOL submitButtonReady;

@property (nonatomic, assign) NSInteger backoutRemaining;
@property (nonatomic, assign) BOOL backoutActive;
@property (nonatomic, assign) NSInteger backoutClickAttempts;
@property (nonatomic, assign) NSInteger backoutScreenAttempts;
@property (nonatomic, strong, nullable) NSDate *backoutStartedAt;
@property (nonatomic, assign) FlowScreen backoutLastScreen;
@property (nonatomic, strong, nullable) NSDate *backoutLastClickAt;
@property (nonatomic, strong, nullable) NSDate *backoutNotBefore;
@property (nonatomic, strong, nullable) NSDate *backoutWaitLoggedAt;
@property (nonatomic, strong, nullable) NSDate *lastSubmitAt;
@property (nonatomic, assign) NSInteger backoutUnknownEscs;
@property (nonatomic, strong, nullable) NSDate *unknownDumpAt;
@property (nonatomic, assign) NSInteger unknownDumpCount;
@end

// 只做“卡死”检测：界面连续这么久没有任何变化才停，不用总次数/总时长上限，
// 否则健康的重试循环会被中途掐断（用户要的是循环到建号成功为止）。
static const NSTimeInterval kStallStopSeconds = 600.0;
static const CGKeyCode KeyCodeReturn = 36;
static const CGKeyCode KeyCodeEscape = 53;
static const CGKeyCode KeyCodeTab = 48;

static double RandomBetween(double low, double high) {
  return low + (high - low) * (double)arc4random_uniform(10001) / 10000.0;
}

// 诊断日志：写入 /tmp/wowcreate.log，便于事后核对坐标与几何换算。
static void WriteDiag(NSString *format, ...) {
  va_list arguments;
  va_start(arguments, format);
  NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
  va_end(arguments);
  static NSDateFormatter *formatter = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm:ss";
  });
  NSString *path = @"/tmp/wowcreate.log";
  NSFileManager *manager = NSFileManager.defaultManager;
  // 挂机一晚上日志会一直长：超过 2MB 就轮转一份 .1，避免无限增长。
  NSDictionary *attributes = [manager attributesOfItemAtPath:path error:NULL];
  if (attributes && [attributes[NSFileSize] unsignedLongLongValue] > 2 * 1024 * 1024) {
    NSString *previous = @"/tmp/wowcreate.log.1";
    [manager removeItemAtPath:previous error:NULL];
    [manager moveItemAtPath:path toPath:previous error:NULL];
  }
  if (![manager fileExistsAtPath:path]) {
    [manager createFileAtPath:path contents:nil attributes:nil];
  }
  NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
  if (!handle) return;
  NSString *line = [NSString stringWithFormat:@"%@ %@\n", [formatter stringFromDate:NSDate.date], message];
  [handle seekToEndOfFile];
  [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
  [handle closeFile];
}

static CGPoint RandomPointNear(CGPoint point, double radius) {
  double angle = RandomBetween(0.0, 2.0 * M_PI);
  double distance = radius * sqrt(RandomBetween(0.15, 1.0));
  return CGPointMake(point.x + cos(angle) * distance, point.y + sin(angle) * distance);
}

static CGKeyCode KeyCodeForCharacter(unichar character) {
  switch (character) {
    case 'a': return 0;
    case 's': return 1;
    case 'd': return 2;
    case 'f': return 3;
    case 'h': return 4;
    case 'g': return 5;
    case 'z': return 6;
    case 'x': return 7;
    case 'c': return 8;
    case 'v': return 9;
    case 'b': return 11;
    case 'q': return 12;
    case 'w': return 13;
    case 'e': return 14;
    case 'r': return 15;
    case 'y': return 16;
    case 't': return 17;
    case '1': return 18;
    case '2': return 19;
    case '3': return 20;
    case '4': return 21;
    case '6': return 22;
    case '5': return 23;
    case '=': return 24;
    case '9': return 25;
    case '7': return 26;
    case '-': return 27;
    case '8': return 28;
    case '0': return 29;
    case 'o': return 31;
    case 'u': return 32;
    case 'i': return 34;
    case 'p': return 35;
    case 'l': return 37;
    case 'j': return 38;
    case 'k': return 40;
    case 'n': return 45;
    case 'm': return 46;
    case ' ': return 49;
    default: return UINT16_MAX;
  }
}

// 命名输入失败的根因是按键被输入法/游戏窗口吞掉，单靠一种注入方式无法判断。
// 这里按“侵入性从低到高”排列，逐个尝试并用像素差异判定字符是否真的进了输入框。
typedef NS_ENUM(NSInteger, TextInputMethod) {
  TextInputMethodUnicodeHID = 0,
  TextInputMethodKeycodeHID,
  TextInputMethodPasteCommand,
  TextInputMethodPasteControl,
  TextInputMethodUSLayoutKeycode,
  TextInputMethodKeycodeToPid,
  TextInputMethodCount,
};

static NSString *TextInputMethodName(TextInputMethod method) {
  switch (method) {
    case TextInputMethodUnicodeHID: return @"Unicode 注入";
    case TextInputMethodKeycodeHID: return @"键码直发";
    case TextInputMethodPasteCommand: return @"⌘V 粘贴";
    case TextInputMethodPasteControl: return @"⌃V 粘贴";
    case TextInputMethodUSLayoutKeycode: return @"切 ABC 后键码";
    case TextInputMethodKeycodeToPid: return @"定向进程键码";
    default: return @"未知方式";
  }
}

static const NSInteger kMaxNamingFillRetries = 2;
static const NSInteger MaxSubmitAttempts = 6;
static const NSInteger MaxDialogAttempts = 6;
// 没有“刚提交过创建”的语境时，居中红按钮多半是加载/取消弹窗，点了会取消重连。
static const NSTimeInterval kDialogGraceSeconds = 90.0;
// 夜里无人值守：“界面没响应”不再直接结束自动化，冷却后重置状态再来一轮；
// 连续多轮都恢复不了才停，避免无限空转。
static const NSInteger MaxRecoveryRounds = 12;
static const NSTimeInterval kRecoveryCooldownSeconds = 45.0;
// 防两屏震荡：15 分钟内没有任何新的建号提交/新轮次也停。
static const NSTimeInterval kNoAttemptStopSeconds = 15.0 * 60.0;
// 游戏按钮要按住 120ms 才认（实测：默认时长的合成点击对命名界面“后退”无效，按住 120ms 才生效）。
static const useconds_t kClickHoldMicros = 120 * 1000;
// 方案2 原地重提最多连做 20 次，之后转方案1 回退重连，再继续下一批 20 次。
static const NSInteger MaxResubmits = 20;
// 同一个界面的回退尝试上限：每种手法试一次，防止无限空按。
static const NSInteger MaxBackoutTries = 8;
static const double kNameFieldChangeThreshold = 0.008;
// 弹窗关掉后只留很短的空档让客户端收拾干净，不再等 40 秒。
static const double kBackoutSettleSeconds = 3.0;

// HIToolbox 的输入源 API 只能在主线程调用，后台线程会撞上 dispatch_assert_queue 直接崩
// （崩溃报告：islGetInputSourceListWithAdditions ← SelectInputSource ← typeText:，SIGTRAP）。
// 自动化输入跑在 local.wowcreate.input 队列上，这里统一回主线程执行。
static void RunOnMainThreadSync(dispatch_block_t block) {
  if ([NSThread isMainThread]) {
    block();
    return;
  }
  dispatch_sync(dispatch_get_main_queue(), block);
}

static NSString *CopyCurrentInputSourceID(void) {
  __block NSString *identifier = nil;
  RunOnMainThreadSync(^{
    TISInputSourceRef source = TISCopyCurrentKeyboardInputSource();
    if (!source) return;
    CFTypeRef value = TISGetInputSourceProperty(source, kTISPropertyInputSourceID);
    identifier = value ? [(__bridge NSString *)value copy] : nil;
    CFRelease(source);
  });
  return identifier;
}

// 把输入源切到指定 ID；previousID 回传切换前的 ID（无需切换时为 nil）。
static BOOL SelectInputSource(NSString *identifier, NSString **previousID) {
  if (previousID) *previousID = nil;
  __block BOOL result = NO;
  __block NSString *previous = nil;
  RunOnMainThreadSync(^{
    NSString *current = CopyCurrentInputSourceID();
    if ([current isEqualToString:identifier]) return;
    previous = current;
    NSArray *sources = CFBridgingRelease(TISCreateInputSourceList(NULL, false));
    for (id item in sources) {
      TISInputSourceRef source = (__bridge TISInputSourceRef)item;
      NSString *value = (__bridge NSString *)TISGetInputSourceProperty(source, kTISPropertyInputSourceID);
      if ([value isEqualToString:identifier]) {
        result = TISSelectInputSource(source) == noErr;
        break;
      }
    }
  });
  if (previousID) *previousID = previous;
  return result;
}

@implementation FlowEngine

- (instancetype)init {
  self = [super init];
  if (self) {
    _capture = [[ScreenCapture alloc] init];
    _stopWhenFocusLeaves = YES;
    _mainName = @"ask";
    _secondaryName = @"timemachine";
    _inputQueue = dispatch_queue_create("local.wowcreate.input", DISPATCH_QUEUE_SERIAL);
    _lastScreen = FlowScreenUnknown;
    _backoutLastScreen = FlowScreenUnknown;
    __weak FlowEngine *weakSelf = self;
    _focusObserver = [NSWorkspace.sharedWorkspace.notificationCenter
      addObserverForName:NSWorkspaceDidActivateApplicationNotification
      object:nil
      queue:NSOperationQueue.mainQueue
      usingBlock:^(NSNotification *note) {
        [weakSelf handleApplicationActivation:note];
      }];
  }
  return self;
}

- (void)dealloc {
  if (_focusObserver) {
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:_focusObserver];
  }
}

- (void)startWithProcessName:(NSString *)processName {
  if (self.isRunning) return;
  self.processName = processName;
  self.isRunning = YES;
  self.typing = NO;
  self.lastScreen = FlowScreenUnknown;
  self.nextActionAt = nil;
  self.startedAt = [NSDate date];
  self.lastProgressAt = [NSDate date];
  self.focusGraceUntil = [NSDate dateWithTimeIntervalSinceNow:3.0];
  self.focusAcquired = NO;
  self.creationStep = 0;
  self.creationClicks = 0;
  self.creationStepAt = nil;
  self.creationRetries = 0;
  self.namingStep = 0;
  self.namingFillRetries = 0;
  self.namingBusy = NO;
  self.namingReadyAt = nil;
  self.windowPid = 0;
  self.rulePvPClicked = NO;
  self.dialogHandled = NO;
  self.dialogFromSubmit = NO;
  self.dialogSeenAt = nil;
  self.dialogWaitLogged = NO;
  self.dialogGraceExpiredLogged = NO;
  self.recoveryRounds = 0;
  self.recoveryCooldownUntil = nil;
  self.recoveryReason = nil;
  self.recoveryLogged = NO;
  self.lastAttemptAt = [NSDate date];
  self.dialogAttempts = 0;
  self.dialogLastAt = nil;
  self.dialogAbsentSince = nil;
  self.resubmitPending = NO;
  self.resubmitPendingSince = nil;
  self.resubmitCount = 0;
  self.singleStepPaused = NO;
  self.cycleCount = 0;
  self.failureCount = 0;
  self.actionCount = 0;
  self.submittedAt = nil;
  self.backoutRemaining = 0;
  self.backoutActive = NO;
  self.backoutStartedAt = nil;
  self.backoutClickAttempts = 0;
  self.backoutScreenAttempts = 0;
  self.backoutLastScreen = FlowScreenUnknown;
  self.backoutLastClickAt = nil;
  self.backoutNotBefore = nil;
  self.backoutWaitLoggedAt = nil;
  self.lastSubmitAt = nil;
  self.backoutUnknownEscs = 0;
  self.focusLostAt = nil;
  self.focusLostApp = nil;
  self.focusGuardUntil = nil;
  self.focusRecoveries = 0;
  self.overlayKills = 0;
  [self emitStatus:@"已启动，等待 WoW 窗口…"];
  [self emitFlow];
  self.timer = [NSTimer scheduledTimerWithTimeInterval:0.4
                                                target:self
                                              selector:@selector(tick)
                                              userInfo:nil
                                               repeats:YES];
}

- (void)stop {
  if (!self.isRunning) return;
  [self stopWithStatus:@"已停止"];
}

- (void)stopWithStatus:(NSString *)status {
  if (!self.isRunning) return;
  [self.timer invalidate];
  self.timer = nil;
  self.isRunning = NO;
  self.typing = NO;
  WriteDiag(@"stop reason=%@", status);
  [self emitStatus:status];
}

- (void)stepOnce {
  if (!self.isRunning) return;
  if (self.typing) return;
  self.nextActionAt = nil;
  self.singleStepPaused = NO;
  [self tick];
}

- (void)tick {
  if (!self.isRunning) return;
  if (self.lastAttemptAt && -self.lastAttemptAt.timeIntervalSinceNow >= kNoAttemptStopSeconds) {
    [self stopWithStatus:[NSString stringWithFormat:@"连续 %.0f 分钟没有新的建号尝试，已停止（可能卡在来回切换的界面）",
                                                  kNoAttemptStopSeconds / 60.0]];
    return;
  }
  if (self.lastProgressAt && -self.lastProgressAt.timeIntervalSinceNow >= kStallStopSeconds) {
    [self stopWithStatus:[NSString stringWithFormat:@"界面连续 %.0f 分钟没有任何变化，已停止（客户端可能卡住）",
                                                  kStallStopSeconds / 60.0]];
    return;
  }
  if (self.typing) return;

  WindowSnapshot *snapshot = [self.capture snapshotForTargetAlias:self.processName];
  if (!snapshot) {
    [self emitStatus:@"未找到 WoW 窗口"];
    return;
  }
  self.windowBounds = snapshot.bounds;
  self.contentRect = [self.capture contentRectForSnapshot:snapshot];
  self.windowPid = snapshot.pid;
  self.geometryTicks++;
  if (self.geometryTicks % 15 == 1) {
    [self logGeometry:snapshot];
  }

  if (![self isTargetFrontmost]) {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if ([front.bundleIdentifier isEqualToString:@"com.apple.GameOverlayUI"]) {
      [self killGameOverlay:front];
      return;
    }
    if (self.panelOpen && [self isOwnAppFrontmost]) {
      [self emitStatus:@"控制面板已打开，已暂停输入（关闭面板后自动继续）"];
      return;
    }
    if (!self.stopWhenFocusLeaves) {
      self.focusLostAt = nil;
      [self emitStatus:@"WoW 不在前台，已暂停输入"];
      return;
    }
    if (!self.focusLostAt) self.focusLostAt = [NSDate date];
    if (-self.focusLostAt.timeIntervalSinceNow < 1.5) {
      [self emitStatus:@"WoW 不在前台，稍后尝试抢回焦点"];
      return;
    }
    // 失焦先尝试收回：这正是“前台自动化”该有的行为，收回失败或被反复抢走才停。
    if (self.focusRecoveries < 5) {
      [self ensureTargetFrontmostForce:YES];
      if (self.isTargetFrontmost) {
        self.focusRecoveries++;
        self.focusLostAt = nil;
        self.focusLostApp = nil;
        WriteDiag(@"focus reclaimed count=%ld", (long)self.focusRecoveries);
        [self emitStatus:@"已把焦点抢回 WoW"];
        return;
      }
    }
    [self stopWithStatus:[NSString stringWithFormat:@"焦点被 %@ 抢走且收不回，已停止",
                            self.focusLostApp ?: @"其他应用"]];
    return;
  }
  self.focusAcquired = YES;
  self.focusLostAt = nil;
  self.focusLostApp = nil;

  if (self.singleStepPaused) {
    [self emitStatus:@"单步模式：等待“执行一步”"];
    return;
  }
  if (self.nextActionAt && [self.nextActionAt timeIntervalSinceNow] > 0) return;

  // 恢复冷却期：只等，什么都不做。
  if (self.recoveryCooldownUntil) {
    if ([self.recoveryCooldownUntil timeIntervalSinceNow] > 0) {
      if (!self.recoveryLogged) {
        self.recoveryLogged = YES;
        [self emitStatus:[NSString stringWithFormat:@"%@ → 冷却 %.0f 秒后自动重试（第 %ld/%ld 轮）",
                                                   self.recoveryReason ?: @"卡住",
                                                   kRecoveryCooldownSeconds,
                                                   (long)self.recoveryRounds, (long)MaxRecoveryRounds]];
      }
      return;
    }
    self.recoveryCooldownUntil = nil;
    self.recoveryLogged = NO;
  }

  FlowScreen screen = [self classifySnapshot:snapshot];
  FlowScreen previous = self.lastScreen;
  if (screen != previous) {
    self.lastScreen = screen;
    self.lastProgressAt = [NSDate date];
    [self didEnterScreen:screen from:previous];
    if (!self.isRunning) return;
  }
  // 弹窗尝试次数按“同一段弹窗期”累计：弹窗消失超过 3 秒才算这一段结束。
  // 之前在 didEnterScreen 里重置计数，界面一抖就重新从 1 开始，上限形同虚设。
  if (screen == FlowScreenFailureDialog) {
    self.dialogAbsentSince = nil;
  } else if (self.dialogAbsentSince == nil) {
    self.dialogAbsentSince = [NSDate date];
  } else if (-self.dialogAbsentSince.timeIntervalSinceNow > 3.0) {
    // 连续 3 秒没看到弹窗才算这一段结束：单帧抖动不清状态，否则 90 秒宽限会反复重来。
    self.dialogAbsentSince = nil;
    self.dialogAttempts = 0;
    self.dialogHandled = NO;
    self.dialogFromSubmit = NO;
    self.dialogSeenAt = nil;
    self.dialogWaitLogged = NO;
    self.dialogGraceExpiredLogged = NO;
  }
  [self emitFlow];

  if (self.submittedAt && !self.backoutActive &&
      (screen == FlowScreenCharacterList || screen == FlowScreenPvPList)) {
    NSString *name = [self characterName];
    if ([self listImageContainsName:name image:snapshot.image]) {
      [self stopWithStatus:[NSString stringWithFormat:@"创建成功：角色列表出现 %@，已停止", name]];
    } else {
      [self stopWithStatus:[NSString stringWithFormat:@"疑似成功：已回到角色列表但没识别到 %@，已停止", name]];
    }
    return;
  }

  if (self.backoutActive) {
    if (self.backoutStartedAt && -self.backoutStartedAt.timeIntervalSinceNow > 110.0) {
      if ([self recoverFromStall:@"失败回退超时（110 秒未回到登录界面）" reset:^{
        self.backoutClickAttempts = 0;
        self.backoutScreenAttempts = 0;
        self.backoutUnknownEscs = 0;
        self.backoutLastScreen = FlowScreenUnknown;
        self.backoutStartedAt = [NSDate date];
      }]) {
        return;
      }
      return;
    }
    // 回退时界面识别不出来是最难复盘的故障：留一张现场图，下次可以直接拿去做分类回归。
    if (screen == FlowScreenUnknown &&
        (!self.unknownDumpAt || -self.unknownDumpAt.timeIntervalSinceNow > 30.0)) {
      self.unknownDumpAt = [NSDate date];
      [self dumpSnapshot:snapshot
                     tag:(self.unknownDumpCount++ == 0 ? @"unknown-backout-first"
                                                       : @"unknown-backout")];
    }
    [self handleBackoutForScreen:screen];
    return;
  }

  // 未识别界面必须在回退逻辑之后：回退中截图抖成 Unknown 时，如果先在这里 return，
  // handleBackoutForScreen 里“补 ESC / 点后退”的兜底永远走不到，只能空等到 110 秒看门狗。
  if (screen == FlowScreenUnknown) {
    [self emitStatus:@"未识别当前界面，等待…"];
    return;
  }

  switch (screen) {
    case FlowScreenLogin: [self handleLogin]; break;
    case FlowScreenCharacterList: [self handleCharacterList]; break;
    case FlowScreenRuleSet: [self handleRuleSet]; break;
    case FlowScreenCreation: [self handleCreation]; break;
    case FlowScreenNaming: [self handleNaming]; break;
    case FlowScreenFailureDialog: [self handleFailureDialog]; break;
    case FlowScreenPvPList: [self handlePvPList]; break;
    case FlowScreenUnknown: break;
  }
}

- (FlowScreen)classifySnapshot:(WindowSnapshot *)snapshot {
  CGImageRef image = snapshot.image;
  ScreenCapture *capture = self.capture;
  FlowRatioBlock red = ^double(CGRect rect) {
    return [capture redRatioInRect:rect image:image];
  };
  FlowRatioBlock bright = ^double(CGRect rect) {
    return [capture brightnessInRect:rect image:image];
  };
  self.submitButtonReady = [capture redRatioInRect:FlowRegionRect(FlowRegionBottomRight) image:image] > 0.25;
  return FlowClassifyScreen(red, bright);
}

- (void)dumpSnapshot:(WindowSnapshot *)snapshot tag:(NSString *)tag {
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:snapshot.image];
  NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  NSString *path = [NSString stringWithFormat:@"/tmp/wowcreate-%@.png", tag];
  if (![png writeToFile:path atomically:YES]) return;
  WriteDiag(@"dump %@ -> %@ image=%zux%zu", tag, path,
            CGImageGetWidth(snapshot.image), CGImageGetHeight(snapshot.image));
}

- (void)didEnterScreen:(FlowScreen)screen from:(FlowScreen)previous {
  if (screen != FlowScreenUnknown) self.backoutUnknownEscs = 0;
  if (previous == FlowScreenFailureDialog && self.pendingBackout) {
    self.pendingBackout = NO;
    if (self.strategy == FlowStrategyResubmit && self.resubmitCount < MaxResubmits) {
      // 方案2：弹窗关掉就留在命名界面，重新提交一次，不回退也不重连。
      self.resubmitPending = YES;
      self.resubmitPendingSince = [NSDate date];
    } else {
      if (self.strategy == FlowStrategyResubmit) {
        [self emitStatus:[NSString stringWithFormat:@"原地重提已满 %ld 次 → 转回退重连", (long)MaxResubmits]];
      }
      // 方案1：弹窗确认已关闭，这时才开始回退流程。
      self.backoutActive = YES;
      self.backoutRemaining = 3;
      self.backoutClickAttempts = 0;
      self.backoutScreenAttempts = 0;
      self.unknownDumpCount = 0;
      self.backoutStartedAt = [NSDate date];
      // 创建请求结束前 UI 是锁的，提前点只会被吞，白耗掉手势档位。
      self.backoutNotBefore = [(self.lastSubmitAt ?: [NSDate date]) dateByAddingTimeInterval:kBackoutSettleSeconds];
      self.backoutWaitLoggedAt = nil;
      self.backoutLastScreen = screen;
      self.backoutLastClickAt = [NSDate date];
    }
  }
  switch (screen) {
    case FlowScreenLogin:
      self.submittedAt = nil;
      self.resubmitCount = 0;
      self.backoutActive = NO;
      self.backoutRemaining = 0;
      self.backoutNotBefore = nil;
      self.backoutLastScreen = FlowScreenUnknown;
      self.cycleCount++;
      self.recoveryRounds = 0;
      break;
    case FlowScreenRuleSet:
      self.rulePvPClicked = NO;
      break;
    case FlowScreenCreation:
      self.creationStep = 0;
      self.creationClicks = 0;
      self.creationStepAt = nil;
      self.creationRetries = 0;
      break;
    case FlowScreenNaming:
      if (previous != FlowScreenNaming && !self.submittedAt && !self.resubmitPending) {
        self.namingStep = 0;
        self.namingFillRetries = 0;
        self.namingBusy = NO;
        self.namingReadyAt = nil;
        self.namingSubmitNotBefore = nil;
        self.submittedAt = nil;
      }
      break;
    case FlowScreenFailureDialog:
      // 计数不在这里重置：同屏重新识别弹窗还是同一段弹窗期，由 tick 里的“消失 3 秒”判定。
      break;
    default:
      break;
  }
}

- (void)handleLogin {
  [self clickRegion:FlowRegionLoginButton label:@"识别：登录界面 → 点击“重新连接”" cooldown:RandomBetween(4.5, 6.0)];
}

- (void)handleCharacterList {
  [self clickPoint:FlowPointRuleSetTab
         precision:YES
             label:@"识别：角色列表 → 点击顶部“规则集”"
          cooldown:RandomBetween(2.4, 3.4)];
}

- (void)handleRuleSet {
  if (!self.rulePvPClicked) {
    self.rulePvPClicked = YES;
    [self clickPoint:FlowPointPvPCard label:@"识别：规则集选择 → 选中 PvP" cooldown:RandomBetween(0.8, 1.3)];
    return;
  }
  [self clickRegion:FlowRegionRuleSelect label:@"识别：规则集选择 → 点击“选择”" cooldown:RandomBetween(2.6, 3.6)];
}

- (void)handleCreation {
  if (self.creationStep >= 4) {
    NSTimeInterval waited = self.creationStepAt ? -self.creationStepAt.timeIntervalSinceNow : 0;
    if (waited > 18.0 && self.creationRetries < 2) {
      self.creationRetries++;
      self.creationStep = 2;
      self.creationClicks = 0;
      self.creationStepAt = nil;
      [self emitStatus:[NSString stringWithFormat:@"“自定义外观”未进入命名界面 → 回退重选职业（第 %ld 次）",
                                                  (long)self.creationRetries]];
      return;
    }
    [self emitStatus:@"角色创建：等待界面切换…"];
    return;
  }

  FlowPoint points[] = {FlowPointMale, FlowPointUndead, FlowPointPriest, FlowPointCustomAppearance};
  NSString *labels[] = {
    @"识别：角色创建 → 选择男性",
    @"识别：角色创建 → 选择部落·亡灵",
    @"识别：角色创建 → 选择牧师",
    @"识别：角色创建 → 点击“自定义外观”",
  };
  // 性别/种族/职业是图标块，落点误差会直接点空，用精确点击并复核再点一次。
  BOOL precision[] = {YES, YES, YES, NO};
  NSInteger step = self.creationStep;
  if (precision[step] && self.creationStepAt &&
      -self.creationStepAt.timeIntervalSinceNow < 1.1) {
    return;
  }

  NSInteger targetClicks = precision[step] ? 2 : 1;
  if (self.creationClicks < targetClicks) {
    self.creationClicks++;
    self.creationStepAt = [NSDate date];
    NSString *label = labels[step];
    if (self.creationClicks > 1) {
      label = [label stringByAppendingString:@"（复核再点一次）"];
    }
    if (step == 3) {
      [self clickRedButtonInRegion:FlowRegionRect(FlowRegionBottomRightSearch)
                              label:label
                           cooldown:RandomBetween(0.55, 0.85)
                            attempt:self.creationClicks];
      return;
    }
    [self clickPoint:points[step]
           precision:precision[step]
               label:label
            cooldown:RandomBetween(0.55, 0.85)];
    return;
  }
  self.creationStep = step + 1;
  self.creationClicks = 0;
}

- (void)handleNaming {
  if (self.namingBusy) return;
  switch (self.namingStep) {
    case 0: {
      NSString *name = [self sanitizedName:self.mainName fallback:@"ask"];
      if (self.dryRun) {
        self.namingStep = 1;
        [self emitStatus:[NSString stringWithFormat:@"识别：命名界面 → 演练填写主名 %@", name]];
        [self pauseIfSingleStep];
        break;
      }
      self.namingBusy = YES;
      __weak FlowEngine *weakSelf = self;
      [self fillNameField:FlowPointNameMain
                     text:name
               fieldLabel:@"主名"
               completion:^(BOOL success, NSString *detail) {
                 FlowEngine *engine = weakSelf;
                 if (!engine) return;
                 engine.namingBusy = NO;
                 if (!engine.isRunning) return;
                 if (success) {
                   engine.namingStep = 1;
                   [engine emitStatus:[NSString stringWithFormat:@"主名 %@ 已填入（%@）", name, detail]];
                   [engine pauseIfSingleStep];
                 } else {
                   [engine retryNamingFillWithDetail:[NSString stringWithFormat:@"主名没填进去（%@）", detail]];
                 }
               }];
      break;
    }
    case 1: {
      NSString *name = [self sanitizedName:self.secondaryName fallback:@"timemachine"];
      if (self.dryRun) {
        self.namingStep = 2;
        [self emitStatus:[NSString stringWithFormat:@"识别：命名界面 → 演练填写副名 %@", name]];
        [self pauseIfSingleStep];
        break;
      }
      self.namingBusy = YES;
      __weak FlowEngine *weakSelf = self;
      [self fillNameField:FlowPointNameSecondary
                     text:name
               fieldLabel:@"副名"
               completion:^(BOOL success, NSString *detail) {
                 FlowEngine *engine = weakSelf;
                 if (!engine) return;
                 engine.namingBusy = NO;
                 if (!engine.isRunning) return;
                 if (success) {
                   engine.namingStep = 2;
                   engine.namingReadyAt = nil;
                   // 粘贴后立刻点“完成”会被游戏吞掉（输入框还在提交中），先等它落地。
                   engine.namingSubmitNotBefore = [NSDate dateWithTimeIntervalSinceNow:2.5];
                   [engine emitStatus:[NSString stringWithFormat:@"副名 %@ 已填入（%@）", name, detail]];
                   [engine pauseIfSingleStep];
                 } else {
                   [engine retryNamingFillWithDetail:[NSString stringWithFormat:@"副名没填进去（%@）", detail]];
                 }
               }];
      break;
    }
    case 2: {
      // 两个字段都经像素校验确认有字，“完成”才会由灰变红；变红前再点也是空点。
      if (self.dryRun) {
        self.namingStep = 3;
        self.submittedAt = [NSDate date];
        [self clickPoint:FlowPointSubmit label:@"识别：命名界面 → 演练点击“完成”" cooldown:1.6];
        break;
      }
      if (self.namingSubmitNotBefore && self.namingSubmitNotBefore.timeIntervalSinceNow > 0) {
        return;
      }
      if (!self.submitButtonReady) {
        if (!self.namingReadyAt) {
          self.namingReadyAt = [NSDate date];
          [self emitStatus:@"名字已填入，等待“完成”激活…"];
          return;
        }
        if (-self.namingReadyAt.timeIntervalSinceNow > 4.0) {
          self.namingReadyAt = nil;
          [self retryNamingFillWithDetail:@"两个名字都有字但“完成”仍未激活"];
        }
        return;
      }
      self.namingReadyAt = nil;
      self.namingStep = 3;
      self.namingFillRetries = 0;
      self.submittedAt = [NSDate date];
      self.submitAttempts = 0;
      self.submitStartedAt = [NSDate date];
      // 新一轮提交，重新给弹窗关闭动作计数预算。
      self.dialogAttempts = 0;
      self.dialogHandled = NO;
      [self submitNameWithAttempt:1];
      break;
    }
    default: {
      // 状态驱动：界面没变且“完成”仍是红的 = 这次没生效，立刻换方式再来（有次数上限）。
      if (self.dryRun) return;
      if (self.resubmitPending) {
        // 方案2：阵营弹窗关掉后原地重新提交，名字还在，不需要重填。
        if (!self.submitButtonReady) {
          [self emitStatus:@"方案2：等待“完成”恢复可点…"];
          if (self.resubmitPendingSince && -self.resubmitPendingSince.timeIntervalSinceNow > 30.0) {
            [self recoverFromStall:@"方案2：“完成”30 秒内没有恢复可点" reset:^{
              self.resubmitPending = NO;
              self.submittedAt = nil;
              self.submitAttempts = 0;
              self.submitStartedAt = nil;
              self.namingStep = 2;   // 回到“等完成变红再提交”，否则会停在步骤 3 空等
              self.namingReadyAt = nil;
            }];
          }
          return;
        }
        self.resubmitPending = NO;
        self.resubmitPendingSince = nil;
        self.submitAttempts = 0;
        self.submitStartedAt = [NSDate date];
        self.submittedAt = [NSDate date];
        self.dialogAttempts = 0;
        self.dialogHandled = NO;
        self.resubmitCount++;
        [self emitStatus:[NSString stringWithFormat:@"方案2：弹窗已关闭 → 原地重新提交（第 %ld/%ld 次）",
                                                    (long)self.resubmitCount, (long)MaxResubmits]];
        [self submitNameWithAttempt:1];
        return;
      }
      if (!self.submittedAt) {
        self.submittedAt = [NSDate date];
        return;
      }
      NSTimeInterval sinceAttempt = self.submitLastAt ? -self.submitLastAt.timeIntervalSinceNow : 0;
      NSTimeInterval sinceStart = self.submitStartedAt ? -self.submitStartedAt.timeIntervalSinceNow : 0;
      if (sinceAttempt < 2.5) return;
      NSTimeInterval waitLimit = self.strategy == FlowStrategyResubmit ? 90.0 : 60.0;
      if (!self.submitButtonReady) {
        // 按钮变灰 = 服务器已收到请求，这时再点没有意义。
        if (sinceStart > waitLimit) {
          [self recoverFromStall:[NSString stringWithFormat:@"“完成”已变灰但 %ld 秒内没有服务器回应",
                                                  (long)waitLimit] reset:^{
            // 不清 submittedAt：服务端可能恰在冷却期建号成功，留着它才能在角色列表命中成功判定。
            self.submitAttempts = 0;
            self.submitStartedAt = nil;
            self.namingStep = 2;
            self.namingReadyAt = nil;
          }];
        }
        return;
      }
      // 方案2 一轮只发一次创建请求，等服务器的阵营判定，不重复提交刷服务端。
      if (self.strategy == FlowStrategyBackout &&
          self.submitAttempts < MaxSubmitAttempts && sinceStart < 12.0) {
        [self submitNameWithAttempt:self.submitAttempts + 1];
        return;
      }
      if (sinceStart > waitLimit) {
        [self recoverFromStall:[NSString stringWithFormat:@"“完成”连续 %ld 次无响应",
                                                (long)MaxSubmitAttempts] reset:^{
          self.submitAttempts = 0;
          self.submitStartedAt = nil;
          self.namingStep = 2;
          self.namingReadyAt = nil;
        }];
      }
      break;
    }
  }
}

// 提交尝试：奇数次按 Enter（走 EditBox 的 OnEnterPressed，绕开鼠标），偶数次点“完成”。
- (void)submitNameWithAttempt:(NSInteger)attempt {
  self.lastAttemptAt = [NSDate date];
  self.submitAttempts = attempt;
  self.submitLastAt = [NSDate date];
  if (attempt % 2 == 1) {
    [self emitStatus:[NSString stringWithFormat:@"命名界面 → 按 Enter 提交（第 %ld/%ld 次尝试）",
                                                (long)attempt, (long)MaxSubmitAttempts]];
    if (!self.dryRun) {
      [self ensureTargetFrontmostForce:NO];
      usleep((useconds_t)(RandomBetween(120, 240) * 1000));
      [self postKeyCode:KeyCodeReturn];
    }
    return;
  }
  [self clickRedButtonInRegion:FlowRegionRect(FlowRegionBottomRightSearch)
                          label:[NSString stringWithFormat:@"命名界面 → 点击“完成”（第 %ld/%ld 次尝试）",
                                                      (long)attempt, (long)MaxSubmitAttempts]
                       cooldown:RandomBetween(2.2, 2.8)
                        attempt:attempt / 2];
}

- (void)retryNamingFillWithDetail:(NSString *)detail {
  self.namingFillRetries++;
  if (self.namingFillRetries > kMaxNamingFillRetries) {
    if ([self recoverFromStall:[NSString stringWithFormat:@"%@；所有输入方式均未生效", detail] reset:^{
      self.namingFillRetries = 0;
      self.namingStep = 0;
      self.namingReadyAt = nil;
    }]) {
      return;
    }
    return;
  }
  self.namingStep = 0;
  self.namingReadyAt = nil;
  [self emitStatus:[NSString stringWithFormat:@"%@ → 整体重填（第 %ld 次）",
                                              detail, (long)self.namingFillRetries]];
}

- (void)fillNameField:(FlowPoint)point
                 text:(NSString *)text
           fieldLabel:(NSString *)fieldLabel
           completion:(void (^)(BOOL success, NSString *detail))completion {
  if (self.dryRun || text.length == 0) {
    self.typing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
      self.typing = NO;
      completion(NO, @"演练跳过");
    });
    return;
  }
  self.typing = YES;
  __weak FlowEngine *weakSelf = self;
  dispatch_async(self.inputQueue, ^{
    FlowEngine *engine = weakSelf;
    if (!engine) return;
    BOOL success = NO;
    NSMutableArray<NSString *> *attempts = [NSMutableArray array];
    CGPoint normalized = FlowPointValue(point);
    CGRect fieldRect = CGRectMake(normalized.x - 0.10, normalized.y - 0.024, 0.20, 0.048);
    NSString *clipboardBackup = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
    pid_t pid = engine.windowPid;

    if (engine.isRunning && [engine isTargetFrontmost]) {
      // 第一下点击可能只激活窗口，第二下才真正落在输入框上；对输入框重复点击无副作用。
      for (int index = 0; index < 2; index++) {
        [engine clickNormalizedPoint:normalized];
        usleep((useconds_t)(RandomBetween(110, 190) * 1000));
      }
      usleep(300 * 1000);
      [engine clearFocusedField];
      usleep(160 * 1000);

      WindowSnapshot *baseline = [engine.capture snapshotForTargetAlias:engine.processName];
      NSInteger preferred = [[NSUserDefaults standardUserDefaults] integerForKey:@"wow.nameInputMethod"];
      if (preferred < 0 || preferred >= TextInputMethodCount) preferred = 0;

      for (NSInteger offset = 0; offset < TextInputMethodCount && !success; offset++) {
        if (!engine.isRunning) break;
        TextInputMethod method = (TextInputMethod)((preferred + offset) % TextInputMethodCount);
        if (offset > 0) {
          [engine clearFocusedField];
          usleep(140 * 1000);
        }
        [engine emitStatus:[NSString stringWithFormat:@"%@：试 %@", fieldLabel, TextInputMethodName(method)]];
        [engine typeText:text method:method pid:pid];
        usleep(340 * 1000);

        WindowSnapshot *after = [engine.capture snapshotForTargetAlias:engine.processName];
        double ratio = [engine.capture changeRatioInRect:fieldRect from:baseline.image to:after.image];
        [attempts addObject:[NSString stringWithFormat:@"%@ %.2f%%", TextInputMethodName(method), ratio * 100.0]];
        if (ratio >= kNameFieldChangeThreshold) {
          success = YES;
          [[NSUserDefaults standardUserDefaults] setInteger:method forKey:@"wow.nameInputMethod"];
        }
      }
      if (!success) [engine clearFocusedField];
    } else {
      [attempts addObject:@"WoW 不在前台，未输入"];
    }

    if (clipboardBackup) {
      NSPasteboard *board = NSPasteboard.generalPasteboard;
      [board clearContents];
      [board setString:clipboardBackup forType:NSPasteboardTypeString];
    }

    NSString *detail = success ? attempts.lastObject : [attempts componentsJoinedByString:@"、"];
    dispatch_async(dispatch_get_main_queue(), ^{
      engine.typing = NO;
      completion(success, detail);
    });
  });
}

- (void)clickNormalizedPoint:(CGPoint)normalized {
  CGPoint global = [self globalPointForNormalized:normalized];
  [self postMouseAtPoint:global jitter:2.0];
}

- (void)clearFocusedField {
  [self postCommandKeyCode:0];
  usleep(70 * 1000);
  for (int index = 0; index < 24; index++) {
    [self postKeyCode:51];
    usleep(8 * 1000);
  }
  for (int index = 0; index < 24; index++) {
    [self postKeyCode:117];
    usleep(8 * 1000);
  }
}

- (void)typeText:(NSString *)text method:(TextInputMethod)method pid:(pid_t)pid {
  switch (method) {
    case TextInputMethodUnicodeHID: {
      for (NSUInteger index = 0; index < text.length; index++) {
        unichar character = [text characterAtIndex:index];
        CGKeyCode keyCode = KeyCodeForCharacter(character);
        [self postUnicodeKeyCode:(keyCode == UINT16_MAX ? 0 : keyCode) character:character toPid:0];
        usleep((useconds_t)(RandomBetween(85, 150) * 1000));
      }
      break;
    }
    case TextInputMethodKeycodeHID: {
      for (NSUInteger index = 0; index < text.length; index++) {
        unichar character = [text characterAtIndex:index];
        CGKeyCode keyCode = KeyCodeForCharacter(character);
        if (keyCode == UINT16_MAX) {
          [self postUnicodeKeyCode:0 character:character toPid:0];
        } else {
          [self postKeyCode:keyCode];
        }
        usleep((useconds_t)(RandomBetween(85, 150) * 1000));
      }
      break;
    }
    case TextInputMethodPasteCommand:
      [self pasteText:text flags:kCGEventFlagMaskCommand];
      break;
    case TextInputMethodPasteControl:
      [self pasteText:text flags:kCGEventFlagMaskControl];
      break;
    case TextInputMethodUSLayoutKeycode: {
      NSString *previous = nil;
      SelectInputSource(@"com.apple.keylayout.US", &previous);
      usleep(260 * 1000);
      for (NSUInteger index = 0; index < text.length; index++) {
        unichar character = [text characterAtIndex:index];
        CGKeyCode keyCode = KeyCodeForCharacter(character);
        if (keyCode == UINT16_MAX) {
          [self postUnicodeKeyCode:0 character:character toPid:0];
        } else {
          [self postKeyCode:keyCode];
        }
        usleep((useconds_t)(RandomBetween(85, 150) * 1000));
      }
      usleep(120 * 1000);
      if (previous.length > 0) SelectInputSource(previous, NULL);
      break;
    }
    case TextInputMethodKeycodeToPid: {
      for (NSUInteger index = 0; index < text.length; index++) {
        unichar character = [text characterAtIndex:index];
        CGKeyCode keyCode = KeyCodeForCharacter(character);
        [self postKeyCode:(keyCode == UINT16_MAX ? 0 : keyCode) toPid:pid];
        usleep((useconds_t)(RandomBetween(85, 150) * 1000));
      }
      break;
    }
    default:
      break;
  }
}

- (void)pasteText:(NSString *)text flags:(CGEventFlags)flags {
  NSPasteboard *board = NSPasteboard.generalPasteboard;
  [board clearContents];
  [board setString:text forType:NSPasteboardTypeString];
  usleep(90 * 1000);
  CGEventFlags modsBefore = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
  CGEventRef down = CGEventCreateKeyboardEvent(NULL, 9, true);
  CGEventSetFlags(down, flags);
  CGEventRef up = CGEventCreateKeyboardEvent(NULL, 9, false);
  CGEventSetFlags(up, flags);
  CGEventPost(kCGHIDEventTap, down);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
  // 合成的 ⌘ 修饰键不会自己复位：不显式抬起，后续所有按键都会变成 ⌘+X
  // （实测表现为 ESC/Enter 失效，还会招出系统游戏浮层）。
  [self releaseStuckModifiers];
  CGEventFlags modsAfter = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
  WriteDiag(@"paste mods before=0x%llx after=0x%llx",
            (unsigned long long)modsBefore, (unsigned long long)modsAfter);
}

// 把可能残留的修饰键（⌘⌥⇧⌃）显式抬起，并把修饰状态清零。
- (void)releaseStuckModifiers {
  const CGKeyCode modifiers[] = {55, 56, 58, 59};  // Cmd, Shift, Option, Control
  for (size_t i = 0; i < sizeof(modifiers) / sizeof(modifiers[0]); i++) {
    CGEventRef up = CGEventCreateKeyboardEvent(NULL, modifiers[i], false);
    CGEventSetType(up, kCGEventFlagsChanged);
    CGEventSetFlags(up, 0);
    CGEventPost(kCGHIDEventTap, up);
    CFRelease(up);
  }
  usleep(40 * 1000);
}

// 卡死类故障的统一出口：不结束自动化，冷却后重置状态再来一轮。
// 返回 YES 表示已进入恢复流程，调用方应立即 return。
- (BOOL)recoverFromStall:(NSString *)reason reset:(void (^)(void))reset {
  if (self.recoveryRounds >= MaxRecoveryRounds) {
    [self stopWithStatus:[NSString stringWithFormat:@"连续 %ld 轮恢复失败（最后：%@），已停止",
                                                  (long)MaxRecoveryRounds, reason]];
    return NO;
  }
  self.recoveryRounds++;
  self.recoveryReason = reason;
  self.recoveryCooldownUntil = [NSDate dateWithTimeIntervalSinceNow:kRecoveryCooldownSeconds];
  self.recoveryLogged = NO;
  WriteDiag(@"stall reason=%@ round=%ld/%ld cooldown=%.0fs", reason,
            (long)self.recoveryRounds, (long)MaxRecoveryRounds, kRecoveryCooldownSeconds);
  if (reset) reset();
  return YES;
}

- (void)handleFailureDialog {

  // 没有“刚提交过创建”的语境时，这个居中红按钮多半是加载/取消弹窗。
  // 点它等于取消正在进行的重连，会把流程来回打翻 —— 先等它自己消失。
  if (!self.dialogFromSubmit && !self.submittedAt) {
    if (!self.dialogSeenAt) self.dialogSeenAt = [NSDate date];
    NSTimeInterval age = -self.dialogSeenAt.timeIntervalSinceNow;
    if (age < kDialogGraceSeconds) {
      if (!self.dialogWaitLogged) {
        self.dialogWaitLogged = YES;
        [self emitStatus:@"疑似加载弹窗，等待它自己消失（不点击，避免取消重连）…"];
      }
      return;
    }
    if (!self.dialogGraceExpiredLogged) {
      self.dialogGraceExpiredLogged = YES;
      [self emitStatus:[NSString stringWithFormat:@"弹窗已持续 %.0f 秒且无提交语境，按失败弹窗处理", age]];
    }
  }

  // 状态驱动：弹窗还在就继续尝试关闭，最多 MaxDialogAttempts 次，避免死循环。
  if (!self.dialogHandled) {
    self.dialogHandled = YES;
    if (self.submittedAt) {
      self.dialogFromSubmit = YES;
      self.lastSubmitAt = self.submittedAt;
      self.submittedAt = nil;
      self.failureCount++;
      self.pendingBackout = YES;
    }
  }
  if (self.dialogLastAt && -self.dialogLastAt.timeIntervalSinceNow < 1.5) {
    [self emitStatus:@"等待阵营不平衡弹窗关闭…"];
    return;
  }
  [self closeFailureDialogWithLabel:@"阵营不平衡弹窗 → 关闭"];
}

// 关弹窗：先按 Enter（走弹窗默认按钮），没关掉再点“确定”，两者交替。
// 次数按同一段弹窗期累计；超上限走统一恢复冷却，避免无限循环点同一个按钮。
- (void)closeFailureDialogWithLabel:(NSString *)label {
  if (self.dialogAttempts >= MaxDialogAttempts) {
    // 夜里无人值守：不再硬停，走统一的恢复冷却（受恢复轮次上限约束），避免两套冷却互相绕过。
    [self recoverFromStall:[NSString stringWithFormat:@"阵营不平衡弹窗连续 %ld 次未关闭",
                                                    (long)MaxDialogAttempts] reset:^{
      self.dialogAttempts = 0;
      self.dialogHandled = NO;
      self.dialogSeenAt = nil;
    }];
    return;
  }
  self.dialogAttempts++;
  self.dialogLastAt = [NSDate date];
  NSString *text = [NSString stringWithFormat:@"%@（第 %ld/%ld 次尝试%@）",
                                             label,
                                             (long)self.dialogAttempts, (long)MaxDialogAttempts,
                                             self.pendingBackout
                                               ? [NSString stringWithFormat:@"，第 %ld 次失败", (long)self.failureCount]
                                               : @""];
  if (self.dialogAttempts % 2 == 1) {
    if (self.dryRun) {
      [self emitStatus:[NSString stringWithFormat:@"%@ → 按 Enter｜演练，不点击", text]];
      self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:1.6];
      return;
    }
    [self emitStatus:[NSString stringWithFormat:@"%@ → 按 Enter", text]];
    [self ensureTargetFrontmostForce:NO];
    usleep((useconds_t)(RandomBetween(140, 260) * 1000));
    [self postKeyCode:KeyCodeReturn];
    self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:1.6];
    return;
  }
  [self clickRedButtonInRegion:FlowRegionRect(FlowRegionDialogOkSearch)
                          label:[NSString stringWithFormat:@"%@ → 点击“确定”", text]
                       cooldown:RandomBetween(1.6, 2.2)
                        attempt:self.dialogAttempts / 2];
}

- (void)handlePvPList {
  [self clickPoint:FlowPointRuleSetTab
         precision:YES
             label:@"识别：PvP 角色列表 → 点击顶部“规则集”"
          cooldown:RandomBetween(2.4, 3.4)];
}

- (void)handleBackoutForScreen:(FlowScreen)screen {
  if (screen == FlowScreenLogin) {
    self.backoutActive = NO;
    self.backoutRemaining = 0;
    self.backoutNotBefore = nil;
    self.backoutLastScreen = FlowScreenUnknown;
    [self emitStatus:@"已回退到登录界面，准备下一轮"];
    return;
  }

  CGRect rect = CGRectZero;
  NSString *label;
  switch (screen) {
    case FlowScreenNaming:
    case FlowScreenCreation:
      rect = FlowRegionRect(FlowRegionBottomLeftSearch);
      label = @"失败回退 → 返回上一层";
      break;
    case FlowScreenPvPList:
    case FlowScreenCharacterList:
      rect = FlowRegionRect(FlowRegionListBack);
      label = @"失败回退 → 点击“后退”";
      break;
    case FlowScreenRuleSet:
      rect = FlowRegionRect(FlowRegionRuleCancel);
      label = @"失败回退 → 点击“取消”";
      break;
    case FlowScreenFailureDialog:
      // 同样先排除加载/取消弹窗：点它会取消正在进行的重连，流程会原地打转。
      if (!self.dialogFromSubmit && !self.submittedAt) {
        if (!self.dialogSeenAt) self.dialogSeenAt = [NSDate date];
        if (-self.dialogSeenAt.timeIntervalSinceNow < kDialogGraceSeconds) {
          [self emitStatus:@"回退中遇到疑似加载弹窗，等它消失（不点击）…"];
          return;
        }
      }
      // 弹窗还开着时先把它关掉，否则回退永远等不到界面切换。
      [self closeFailureDialogWithLabel:@"失败回退 → 关闭阵营不平衡弹窗"];
      return;
    default: {
      if (screen != FlowScreenUnknown) {
        [self emitStatus:@"失败回退：等待界面切换…"];
        return;
      }
      // 未识别界面：可能是 ESC 菜单或客户端切场景。前两次先补 ESC，之后改点“后退”位置，
      // 不再无限等待（旧逻辑一直等到 110 秒超时）。走公共路径，等结算窗口、抢焦点都照常执行。
      rect = FlowRegionRect(FlowRegionListBack);
      label = @"失败回退：界面未识别 → 点“后退”位置";
      break;
    }
  }

  if (self.backoutNotBefore && self.backoutNotBefore.timeIntervalSinceNow > 0) {
    if (!self.backoutWaitLoggedAt || -self.backoutWaitLoggedAt.timeIntervalSinceNow > 4.0) {
      self.backoutWaitLoggedAt = [NSDate date];
      [self emitStatus:[NSString stringWithFormat:@"等 %.0f 秒后按 ESC 回退",
                                  ceil(self.backoutNotBefore.timeIntervalSinceNow)]];
    }
    return;
  }

  // 统一按时间节流：界面识别在相邻帧之间抖动时也不能连发；更不能因为“换了个界面”就清零尝试次数
  // ——旧逻辑在 命名界面 ↔ 角色创建 之间抖动时，8 次上限永远到不了，回退会空转到 110 秒超时。
  if (self.backoutLastClickAt && -self.backoutLastClickAt.timeIntervalSinceNow < 2.5) {
    return;
  }
  // 手法索引按单屏计（换屏从该屏首选手法起），总次数按整段回退累计（防界面抖动绕过上限）。
  if (screen != self.backoutLastScreen) self.backoutScreenAttempts = 0;
  self.backoutLastScreen = screen;
  self.backoutLastClickAt = [NSDate date];
  self.backoutScreenAttempts++;
  self.backoutClickAttempts++;
  // 关弹窗不消耗回退步数，否则弹窗要重试几次就没路可退了。
  if (screen != FlowScreenFailureDialog) {
    self.backoutRemaining = MAX(0, self.backoutRemaining - 1);
  }
  if (self.backoutClickAttempts > MaxBackoutTries) {
    if ([self recoverFromStall:[NSString stringWithFormat:@"回退连续 %ld 次未生效（当前界面：%@）",
                                            (long)MaxBackoutTries, FlowScreenName(screen)] reset:^{
      self.backoutClickAttempts = 0;
      self.backoutScreenAttempts = 0;
      self.backoutUnknownEscs = 0;
      self.backoutLastScreen = FlowScreenUnknown;
      self.backoutStartedAt = [NSDate date];
    }]) {
      return;
    }
    return;
  }
  NSInteger tech;
  if (screen == FlowScreenUnknown && self.backoutUnknownEscs < 2) {
    self.backoutUnknownEscs++;
    tech = self.backoutUnknownEscs == 1 ? 0 : 1;
    label = @"失败回退：界面未识别 → 按 ESC 关闭可能弹出的菜单";
  } else if (screen == FlowScreenUnknown) {
    tech = 3 + MAX(0, self.backoutScreenAttempts - 3) % 5;
  } else {
    // 创建类界面先试键盘（ESC），列表/规则集直接用点击（那里 ESC 不是返回绑定）。
    BOOL creationLike = (screen == FlowScreenNaming || screen == FlowScreenCreation);
    NSInteger base = creationLike ? 0 : 3;
    tech = base + (self.backoutScreenAttempts - 1) % (MaxBackoutTries - base);
  }
  NSString *techName = [self backoutTechniqueName:tech];
  [self emitStatus:[NSString stringWithFormat:@"%@（第 %ld/%ld 次 · %@）",
                                              label,
                                              (long)self.backoutClickAttempts,
                                              (long)MaxBackoutTries,
                                              techName]];
  WriteDiag(@"backout tech=%ld name=%@ attempt=%ld screen=%@ frontmost=%d",
            (long)tech, techName, (long)self.backoutClickAttempts,
            FlowScreenName(screen), self.isTargetFrontmost ? 1 : 0);
  // 第一次用轻量检查，之后强制置前台：用户实测焦点不在游戏上时点击/按键都不生效。
  [self ensureTargetFrontmostForce:(self.backoutClickAttempts > 1)];
  [self performBackoutTechnique:tech screen:screen region:rect];
  // 客户端切换界面有时要几秒，间隔放长，避免同一屏连发多下多退了一层。
  self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:RandomBetween(3.6, 4.4)];
}

- (NSString *)backoutTechniqueName:(NSInteger)tech {
  switch (tech) {
    case 0: return @"ESC 轻按";
    case 1: return @"ESC 按住 250ms";
    case 2: return @"ESC 按住 800ms";
    case 3: return @"素点击 120ms";
    case 4: return @"素点击 400ms";
    case 5: return @"Tab 后 ESC";
    case 6: return @"双 ESC";
    default: return @"小移后单击";
  }
}

// 同一界面里逐次换手法：键盘失败就试按住更久、Tab 让焦点离开输入框、双 ESC；
// 仍然失败就换回点击（不带扫入，复刻 computer use 那种一次就生效的点击）。
- (void)performBackoutTechnique:(NSInteger)tech screen:(FlowScreen)screen region:(CGRect)region {
  switch (tech) {
    case 0:
      [self postKeyCode:KeyCodeEscape holdMs:60];
      return;
    case 1:
      [self postKeyCode:KeyCodeEscape holdMs:250];
      return;
    case 2:
      [self postKeyCode:KeyCodeEscape holdMs:800];
      return;
    case 5:
      [self postKeyCode:KeyCodeTab holdMs:60];
      usleep((useconds_t)(RandomBetween(120, 200) * 1000));
      [self postKeyCode:KeyCodeEscape holdMs:60];
      return;
    case 6:
      [self postKeyCode:KeyCodeEscape holdMs:60];
      usleep((useconds_t)(RandomBetween(100, 160) * 1000));
      [self postKeyCode:KeyCodeEscape holdMs:60];
      return;
    default: {
      CGPoint global = [self redButtonCenterInRegion:region];
      if (CGPointEqualToPoint(global, CGPointZero)) {
        global = [self globalPointForNormalized:CGPointMake(CGRectGetMidX(region), CGRectGetMidY(region))];
      }
      [self postPlainClickAtPoint:global
                           holdMs:(tech == 4 ? 400 : 120)
                 approachDistance:(tech == 7 ? 90.0 : 0.0)];
      return;
    }
  }
}

- (CGPoint)redButtonCenterInRegion:(CGRect)region {
  WindowSnapshot *snapshot = [self.capture snapshotForTargetAlias:self.processName];
  if (!snapshot) return CGPointZero;
  CGPoint normalized = [self.capture largestRedBlobCenterInRect:region image:snapshot.image];
  if (normalized.x <= 0.0) return CGPointZero;
  return [self globalPointForNormalized:normalized];
}

- (void)clickRegion:(FlowRegion)region label:(NSString *)label cooldown:(NSTimeInterval)cooldown {
  [self clickRect:FlowRegionRect(region) label:label cooldown:cooldown];
}

- (void)clickRect:(CGRect)rect label:(NSString *)label cooldown:(NSTimeInterval)cooldown {
  CGPoint point = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
  [self clickPointValue:point label:label cooldown:cooldown];
}

- (void)clickPoint:(FlowPoint)point label:(NSString *)label cooldown:(NSTimeInterval)cooldown {
  [self clickPoint:point precision:NO label:label cooldown:cooldown];
}

- (void)clickPoint:(FlowPoint)point
         precision:(BOOL)precision
             label:(NSString *)label
          cooldown:(NSTimeInterval)cooldown {
  [self clickPointValue:FlowPointValue(point) precision:precision label:label cooldown:cooldown];
}

- (void)clickPointValue:(CGPoint)normalized label:(NSString *)label cooldown:(NSTimeInterval)cooldown {
  [self clickPointValue:normalized precision:NO label:label cooldown:cooldown];
}

- (void)clickPointValue:(CGPoint)normalized
              precision:(BOOL)precision
                  label:(NSString *)label
               cooldown:(NSTimeInterval)cooldown {
  if (self.dryRun) {
    [self emitStatus:[NSString stringWithFormat:@"%@｜演练，不点击", label]];
    self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:1.6];
    return;
  }
  self.actionCount++;
  [self emitStatus:label];
  CGPoint global = [self globalPointForNormalized:normalized];
  [self postMouseAtPoint:global jitter:(precision ? 2.0 : 5.0)];
  self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:cooldown];
  [self pauseIfSingleStep];
}

// 用窗口内容区（已抵消阴影留白）把图内归一化坐标换算成屏幕坐标。
- (CGPoint)globalPointForNormalized:(CGPoint)normalized {
  CGRect rect = CGRectIsEmpty(self.contentRect) ? self.windowBounds : self.contentRect;
  return CGPointMake(rect.origin.x + rect.size.width * normalized.x,
                     rect.origin.y + rect.size.height * normalized.y);
}

// 直接在截图里找红色按钮本体再点它的中心，避免硬编码坐标随窗口尺寸/阴影漂移。
- (void)clickRedButtonInRegion:(CGRect)region
                          label:(NSString *)label
                       cooldown:(NSTimeInterval)cooldown
                        attempt:(NSInteger)attempt {
  if (self.dryRun) {
    [self emitStatus:[NSString stringWithFormat:@"%@｜演练，不点击", label]];
    self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:1.6];
    return;
  }
  self.actionCount++;
  [self emitStatus:label];
  WindowSnapshot *snapshot = [self.capture snapshotForTargetAlias:self.processName];
  CGPoint normalized = snapshot ? [self.capture largestRedBlobCenterInRect:region image:snapshot.image] : CGPointZero;
  if (normalized.x <= 0.0) {
    normalized = CGPointMake(CGRectGetMidX(region), CGRectGetMidY(region));
    WriteDiag(@"redbutton fallback label=%@", label);
  } else {
    WriteDiag(@"redbutton label=%@ screen=%@ normalized=%.4f,%.4f",
              label, FlowScreenName(self.lastScreen), normalized.x, normalized.y);
  }
  CGPoint global = [self globalPointForNormalized:normalized];
  WriteDiag(@"redbutton global=%.1f,%.1f content=%.0f,%.0f %.0fx%.0f",
            global.x, global.y,
            self.contentRect.origin.x, self.contentRect.origin.y,
            self.contentRect.size.width, self.contentRect.size.height);
  [self postFirmClickAtPoint:global attempt:attempt];
  self.nextActionAt = [NSDate dateWithTimeIntervalSinceNow:cooldown];
  [self pauseIfSingleStep];
}

// 实测：命名界面的“后退”在合成微动后点不动，手动大幅甩一次鼠标后下一次合成点击立刻生效 ——
// 按钮要靠一次真实量级的位移来刷新 hover/armed 状态。所以每档点击前都先做一次大范围扫入，
// 档位只改扫动半径与落点；每档仍只发一次点击，回退计数不会错乱。
// 0 扫入 260–420px → 1 扫入 420–650px → 2 甩到窗口外 650–900px 再扫回 →
// 3 先 warp 到远处（WindowServer 级真实跳位）再扫入 → 4 warp + 换点位 + 双击。
- (void)sweepInToward:(CGPoint)point
            radiusLow:(double)low
           radiusHigh:(double)high
            warpFirst:(BOOL)warpFirst {
  CGRect rect = CGRectIsEmpty(self.contentRect) ? self.windowBounds : self.contentRect;
  CGRect safe = CGRectInset(rect, 36.0, 36.0);
  CGPoint far = CGPointZero;
  BOOL found = NO;
  if (safe.size.width > 120.0 && safe.size.height > 120.0) {
    for (int i = 0; i < 10; i++) {
      double angle = RandomBetween(0.0, 2.0 * M_PI);
      double radius = RandomBetween(low, high);
      CGPoint candidate = CGPointMake(point.x + cos(angle) * radius, point.y + sin(angle) * radius);
      if (CGRectContainsPoint(safe, candidate)) {
        far = candidate;
        found = YES;
        break;
      }
    }
    if (!found) {
      // 圆环落不进内容区，就退到离落点最远的那条边。
      CGFloat dx = (point.x < CGRectGetMidX(safe)) ? CGRectGetMaxX(safe) - point.x : CGRectGetMinX(safe) - point.x;
      CGFloat dy = (point.y < CGRectGetMidY(safe)) ? CGRectGetMaxY(safe) - point.y : CGRectGetMinY(safe) - point.y;
      far = CGPointMake(point.x + dx * 0.92, point.y + dy * 0.92);
    }
  } else {
    far = CGPointMake(point.x - 260.0, point.y - 160.0);
  }
  WriteDiag(@"sweep far=%.0f,%.0f target=%.0f,%.0f",
            far.x, far.y, point.x, point.y);
  if (warpFirst) {
    // CGWarpMouseCursorPosition 直接把系统光标搬到远处，绕过事件队列，最接近“用户甩了一下鼠标”。
    CGWarpMouseCursorPosition(far);
    usleep((useconds_t)(RandomBetween(120, 200) * 1000));
  }
  [self moveMouseTo:far delayLow:16 delayHigh:30];
  usleep((useconds_t)(RandomBetween(120, 240) * 1000));
  [self moveMouseTo:point delayLow:12 delayHigh:24];
  usleep((useconds_t)(RandomBetween(180, 320) * 1000));
  // 落到按钮后再补两下小幅修正，制造新的 mouse-move。
  CGPoint nudge = CGPointMake(point.x + RandomBetween(-6.0, 6.0),
                              point.y + RandomBetween(-5.0, 5.0));
  [self moveMouseTo:nudge delayLow:14 delayHigh:26];
  usleep((useconds_t)(RandomBetween(70, 150) * 1000));
  [self moveMouseTo:point delayLow:14 delayHigh:26];
  usleep((useconds_t)(RandomBetween(120, 240) * 1000));
}

- (void)postFirmClickAtPoint:(CGPoint)point attempt:(NSInteger)attempt {
  NSInteger level = attempt > 0 ? (attempt - 1) % 5 : 0;
  CGPoint target = point;
  const useconds_t hold = kClickHoldMicros;
  switch (level) {
    case 0:
      [self sweepInToward:point radiusLow:260 radiusHigh:420 warpFirst:NO];
      break;
    case 1:
      [self sweepInToward:point radiusLow:420 radiusHigh:650 warpFirst:NO];
      break;
    case 2:
      // 甩出窗口再扫回来：等价于用户把鼠标甩到画面外再回位。
      [self sweepInToward:point radiusLow:650 radiusHigh:900 warpFirst:NO];
      break;
    case 3:
      [self sweepInToward:point radiusLow:650 radiusHigh:900 warpFirst:YES];
      break;
    default:
      target = RandomPointNear(point, 6.0);
      [self sweepInToward:target radiusLow:420 radiusHigh:650 warpFirst:YES];
      break;
  }
  WriteDiag(@"click level=%ld point=%.1f,%.1f", (long)level, target.x, target.y);
  CGEventRef down = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, target, kCGMouseButtonLeft);
  CGEventSetIntegerValueField(down, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, down);
  usleep(hold);
  CGEventRef up = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, target, kCGMouseButtonLeft);
  CGEventSetIntegerValueField(up, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
  if (level == 4) {
    // 双击：两次独立点击，让游戏把第二次也认成按钮按下。
    usleep((useconds_t)(RandomBetween(90, 150) * 1000));
    CGEventRef down2 = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, target, kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, down2);
    usleep(hold);
    CGEventRef up2 = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, target, kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, up2);
    CFRelease(down2);
    CFRelease(up2);
  }
  usleep((useconds_t)(RandomBetween(60, 130) * 1000));
}

- (void)logGeometry:(WindowSnapshot *)snapshot {
  WriteDiag(@"geometry bounds=%.0f,%.0f %.0fx%.0f image=%zux%zu content=%.0f,%.0f %.0fx%.0f",
            snapshot.bounds.origin.x, snapshot.bounds.origin.y,
            snapshot.bounds.size.width, snapshot.bounds.size.height,
            CGImageGetWidth(snapshot.image), CGImageGetHeight(snapshot.image),
            self.contentRect.origin.x, self.contentRect.origin.y,
            self.contentRect.size.width, self.contentRect.size.height);
}

- (void)pauseIfSingleStep {
  if (self.singleStep && !self.dryRun) self.singleStepPaused = YES;
}

// 成功判定的目标名字：游戏里显示的是主名+副名拼在一起（ask + timemachine）。
- (NSString *)characterName {
  return [NSString stringWithFormat:@"%@%@",
                                    [self sanitizedName:self.mainName fallback:@"ask"],
                                    [self sanitizedName:self.secondaryName fallback:@"timemachine"]];
}

static NSString *NormalizedText(NSString *text) {
  NSMutableString *out = [NSMutableString string];
  for (NSUInteger i = 0; i < text.length; i++) {
    unichar c = [text characterAtIndex:i];
    if (c >= 'A' && c <= 'Z') c = (unichar)(c - 'A' + 'a');
    if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) [out appendFormat:@"%C", c];
  }
  return out;
}

// OCR 会把游戏字体读丢一两个字符（实测 "Asktimemachine" → "Asktimemachin"），
// 所以用最长公共子串兜底：命中 ≥70% 名字长度就算找到。
static NSUInteger LongestCommonSubstring(NSString *a, NSString *b) {
  NSUInteger best = 0;
  NSUInteger bLength = b.length;
  if (a.length == 0 || bLength == 0) return 0;
  NSUInteger *previous = calloc(bLength + 1, sizeof(NSUInteger));
  NSUInteger *current = calloc(bLength + 1, sizeof(NSUInteger));
  for (NSUInteger i = 1; i <= a.length; i++) {
    for (NSUInteger j = 1; j <= bLength; j++) {
      current[j] = ([a characterAtIndex:i - 1] == [b characterAtIndex:j - 1])
                       ? previous[j - 1] + 1
                       : 0;
      if (current[j] > best) best = current[j];
    }
    NSUInteger *swap = previous;
    previous = current;
    current = swap;
    memset(current, 0, (bLength + 1) * sizeof(NSUInteger));
  }
  free(previous);
  free(current);
  return best;
}

// 成功判定：角色列表右侧面板里 OCR 出目标名字。只在“提交后直接回到列表”时跑一次，
// OCR 只作验证，识别不到时不改判定结果（仍然停止，但状态写明“疑似”）。
- (BOOL)listImageContainsName:(NSString *)name image:(CGImageRef)image {
  if (name.length == 0 || !image) return NO;
  size_t width = CGImageGetWidth(image);
  size_t height = CGImageGetHeight(image);
  CGRect crop = CGRectMake(width * 0.70, height * 0.11, width * 0.29, height * 0.83);
  CGImageRef panel = CGImageCreateWithImageInRect(image, crop);
  if (!panel) return NO;

  VNRecognizeTextRequest *request = [[VNRecognizeTextRequest alloc] init];
  request.recognitionLevel = VNRequestTextRecognitionLevelFast;
  request.recognitionLanguages = @[@"en-US", @"zh-Hans"];
  request.usesLanguageCorrection = NO;
  VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:panel options:@{}];
  NSError *error = nil;
  BOOL found = NO;
  if ([handler performRequests:@[request] error:&error]) {
    NSMutableString *all = [NSMutableString string];
    for (VNRecognizedTextObservation *observation in request.results) {
      VNRecognizedText *candidate = [observation topCandidates:1].firstObject;
      if (candidate.string) [all appendString:candidate.string];
    }
    NSString *target = NormalizedText(name);
    NSString *seen = NormalizedText(all);
    NSUInteger need = MAX((NSUInteger)4, (NSUInteger)ceil(target.length * 0.7));
    found = [seen containsString:target] || LongestCommonSubstring(seen, target) >= need;
  }
  CFRelease(panel);
  WriteDiag(@"success check name=%@ found=%d err=%@", name, (int)found,
            error.localizedDescription ?: @"(none)");
  return found;
}

- (NSString *)sanitizedName:(NSString *)input fallback:(NSString *)fallback {
  NSMutableString *cleaned = [NSMutableString string];
  NSString *lowered = input.lowercaseString;
  for (NSUInteger i = 0; i < lowered.length; i++) {
    unichar c = [lowered characterAtIndex:i];
    if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
      [cleaned appendFormat:@"%C", c];
    }
  }
  return cleaned.length > 0 ? cleaned : fallback;
}

- (void)postCommandKeyCode:(CGKeyCode)keyCode {
  CGEventRef down = CGEventCreateKeyboardEvent(NULL, keyCode, true);
  CGEventSetFlags(down, kCGEventFlagMaskCommand);
  CGEventRef up = CGEventCreateKeyboardEvent(NULL, keyCode, false);
  CGEventSetFlags(up, kCGEventFlagMaskCommand);
  CGEventPost(kCGHIDEventTap, down);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
}

- (BOOL)isTargetFrontmost {
  NSRunningApplication *frontmost = NSWorkspace.sharedWorkspace.frontmostApplication;
  return [self applicationIsTarget:frontmost];
}

- (nullable NSRunningApplication *)targetApplication {
  if (self.windowPid > 0) {
    NSRunningApplication *application =
        [NSRunningApplication runningApplicationWithProcessIdentifier:self.windowPid];
    if (application) return application;
  }
  for (NSRunningApplication *application in NSWorkspace.sharedWorkspace.runningApplications) {
    if ([self applicationIsTarget:application]) return application;
  }
  return nil;
}

// 合成键盘事件只发给前台应用的 key window：窗口没 key 时 ESC / Enter 会被静默丢弃。
// 用户实测“焦点在游戏上才点得动”，所以每个动作前先置前台并 raise 游戏窗口。
- (void)ensureTargetFrontmostForce:(BOOL)force {
  if (!force && self.isTargetFrontmost) return;
  NSRunningApplication *application = [self targetApplication];
  if (!application) {
    WriteDiag(@"focus target missing windowPid=%d", (int)self.windowPid);
    return;
  }
  // 置前台会连带触发激活通知，这段窗口期内不让“焦点切出”逻辑误判。
  self.focusGuardUntil = [NSDate dateWithTimeIntervalSinceNow:1.5];
  AXUIElementRef axApp = AXUIElementCreateApplication(application.processIdentifier);
  if (axApp) {
    AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute, kCFBooleanTrue);
    CFTypeRef windows = NULL;
    if (AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute, &windows) == kAXErrorSuccess && windows) {
      CFArrayRef list = (CFArrayRef)windows;
      if (CFArrayGetCount(list) > 0) {
        AXUIElementRef window = (AXUIElementRef)CFArrayGetValueAtIndex(list, 0);
        AXUIElementSetAttributeValue(window, kAXMainAttribute, kCFBooleanTrue);
        AXUIElementPerformAction(window, kAXRaiseAction);
      }
      CFRelease(windows);
    }
    CFRelease(axApp);
  }
  [application activateWithOptions:NSApplicationActivateIgnoringOtherApps];
  usleep((useconds_t)(RandomBetween(200, 320) * 1000));
  WriteDiag(@"focus target pid=%d windowPid=%d force=%d frontmost=%d",
            (int)application.processIdentifier, (int)self.windowPid, force ? 1 : 0,
            self.isTargetFrontmost ? 1 : 0);
  // 兜底：AX/activate 被系统忽略时，点一下标题栏是唯一稳定的激活方式（窗口服务器保证生效）。
  if (!self.isTargetFrontmost && [self targetHasTitleBar]) {
    CGPoint bar = CGPointMake(CGRectGetMidX(self.contentRect),
                              CGRectGetMinY(self.windowBounds) + 12.0);
    [self postPlainClickAtPoint:bar holdMs:80 approachDistance:0.0];
    usleep((useconds_t)(RandomBetween(220, 320) * 1000));
    WriteDiag(@"focus titlebar click point=%.0f,%.0f frontmost=%d",
              bar.x, bar.y, self.isTargetFrontmost ? 1 : 0);
  }
}

- (BOOL)targetHasTitleBar {
  if (CGRectIsEmpty(self.contentRect) || CGRectIsEmpty(self.windowBounds)) return NO;
  return self.windowBounds.size.height - self.contentRect.size.height > 24.0 &&
         self.contentRect.origin.y > self.windowBounds.origin.y;
}

- (BOOL)applicationIsTarget:(nullable NSRunningApplication *)application {
  if (!application) return NO;
  // 有窗口 pid 就只认 pid。此前把 self.processName 混进候选，任何前台 app 都会被判成 WoW，
  // 导致 frontmost 恒为真、置前台可能推到别的 app 上。
  if (self.windowPid > 0) return application.processIdentifier == self.windowPid;
  NSString *name = (application.localizedName ?: @"").lowercaseString;
  NSString *bundle = (application.bundleIdentifier ?: @"").lowercaseString;
  return [name containsString:@"world of warcraft"] ||
         [name containsString:@"魔兽世界"] ||
         [bundle containsString:@"worldofwarcraft"] ||
         [name isEqualToString:@"wow"];
}

- (void)handleApplicationActivation:(NSNotification *)notification {
  if (!self.isRunning) return;
  NSRunningApplication *application = notification.userInfo[NSWorkspaceApplicationKey];
  // macOS 自带的游戏浮层会抢走游戏的焦点，导致游戏不再接管鼠标（系统箭头、点击/按键无效）。
  // 实测 kill 之后 launchd 的 job 直接 exited，不会立刻自启。
  if ([application.bundleIdentifier isEqualToString:@"com.apple.GameOverlayUI"]) {
    [self killGameOverlay:application];
    return;
  }
  // 自己置前台会连带产生一串激活通知，这段窗口期内一律忽略。
  if (self.focusGuardUntil && self.focusGuardUntil.timeIntervalSinceNow > 0) return;
  if ([self applicationIsTarget:application]) {
    self.focusAcquired = YES;
    self.focusLostAt = nil;
    self.focusLostApp = nil;
    return;
  }
  if ([self isOwnApplication:application]) return;
  if (!self.stopWhenFocusLeaves) return;
  if (self.focusAcquired || self.focusGraceUntil.timeIntervalSinceNow <= 0) {
    // 不立刻停：先记下来，tick 里尝试把焦点抢回游戏，抢不回才停。
    self.focusLostAt = [NSDate date];
    self.focusLostApp = application.localizedName ?: application.bundleIdentifier ?: @"未知应用";
    WriteDiag(@"focus lost to %@", self.focusLostApp);
  }
}

- (BOOL)isOwnApplication:(nullable NSRunningApplication *)application {
  if (!application) return NO;
  if (application.processIdentifier == getpid()) return YES;
  return [application.bundleIdentifier isEqualToString:NSBundle.mainBundle.bundleIdentifier];
}

- (void)killGameOverlay:(nullable NSRunningApplication *)overlay {
  if (!overlay) return;
  if (self.overlayKills >= 20) {
    WriteDiag(@"overlay kill limit reached");
    return;
  }
  self.overlayKills++;
  WriteDiag(@"kill overlay pid=%d count=%ld", (int)overlay.processIdentifier, (long)self.overlayKills);
  [overlay forceTerminate];
  usleep((useconds_t)(RandomBetween(220, 320) * 1000));
  self.focusLostAt = nil;
  self.focusLostApp = nil;
  [self ensureTargetFrontmostForce:YES];
  [self emitStatus:@"系统游戏浮层抢焦点 → 已结束它并收回焦点"];
}

- (BOOL)isOwnAppFrontmost {
  return [self isOwnApplication:NSWorkspace.sharedWorkspace.frontmostApplication];
}

- (void)postKeyCode:(CGKeyCode)keyCode {
  WriteDiag(@"key %u mods=0x%llx", keyCode,
            (unsigned long long)CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState));
  CGEventRef down = CGEventCreateKeyboardEvent(NULL, keyCode, true);
  CGEventRef up = CGEventCreateKeyboardEvent(NULL, keyCode, false);
  CGEventSetFlags(down, 0);
  CGEventSetFlags(up, 0);
  CGEventPost(kCGHIDEventTap, down);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
}

- (void)postKeyCode:(CGKeyCode)keyCode holdMs:(NSInteger)holdMs {
  CGEventRef down = CGEventCreateKeyboardEvent(NULL, keyCode, true);
  CGEventSetFlags(down, 0);
  CGEventPost(kCGHIDEventTap, down);
  if (holdMs > 0) usleep((useconds_t)holdMs * 1000);
  CGEventRef up = CGEventCreateKeyboardEvent(NULL, keyCode, false);
  CGEventSetFlags(up, 0);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
}

// 不带扫入的“素点击”：用来复刻 computer use 那种一次就生效的点击，作为对照手法。
- (void)postPlainClickAtPoint:(CGPoint)point holdMs:(NSInteger)holdMs approachDistance:(double)approachDistance {
  if (approachDistance > 0.0) {
    [self moveMouseTo:RandomPointNear(point, approachDistance) delayLow:12 delayHigh:22];
    usleep((useconds_t)(RandomBetween(100, 180) * 1000));
  }
  [self moveMouseTo:point delayLow:10 delayHigh:20];
  usleep((useconds_t)(RandomBetween(140, 240) * 1000));
  CGEventRef down = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, point, kCGMouseButtonLeft);
  CGEventSetIntegerValueField(down, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, down);
  usleep((useconds_t)holdMs * 1000);
  CGEventRef up = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, point, kCGMouseButtonLeft);
  CGEventSetIntegerValueField(up, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
}

- (void)postKeyCode:(CGKeyCode)keyCode toPid:(pid_t)pid {
  CGEventRef down = CGEventCreateKeyboardEvent(NULL, keyCode, true);
  CGEventRef up = CGEventCreateKeyboardEvent(NULL, keyCode, false);
  if (pid > 0) {
    CGEventPostToPid(pid, down);
    CGEventPostToPid(pid, up);
  } else {
    CGEventPost(kCGHIDEventTap, down);
    CGEventPost(kCGHIDEventTap, up);
  }
  CFRelease(down);
  CFRelease(up);
}

- (void)postUnicodeKeyCode:(CGKeyCode)keyCode character:(unichar)character toPid:(pid_t)pid {
  UniChar buffer[1] = {character};
  CGEventRef down = CGEventCreateKeyboardEvent(NULL, keyCode, true);
  CGEventKeyboardSetUnicodeString(down, 1, buffer);
  CGEventRef up = CGEventCreateKeyboardEvent(NULL, keyCode, false);
  CGEventKeyboardSetUnicodeString(up, 1, buffer);
  if (pid > 0) {
    CGEventPostToPid(pid, down);
    CGEventPostToPid(pid, up);
  } else {
    CGEventPost(kCGHIDEventTap, down);
    CGEventPost(kCGHIDEventTap, up);
  }
  CFRelease(down);
  CFRelease(up);
}

- (CGPoint)mouseLocation {
  CGEventRef event = CGEventCreate(NULL);
  if (!event) return CGPointZero;
  CGPoint location = CGEventGetLocation(event);
  CFRelease(event);
  return location;
}

- (void)moveMouseTo:(CGPoint)target delayLow:(double)low delayHigh:(double)high {
  CGPoint start = [self mouseLocation];
  double dx = target.x - start.x;
  double dy = target.y - start.y;
  double length = sqrt(dx * dx + dy * dy);
  if (length < 0.5) return;
  double bow = RandomBetween(3.0, 14.0) * (arc4random_uniform(2) ? 1.0 : -1.0);
  double nx = -dy / length;
  double ny = dx / length;
  int steps = (int)RandomBetween(7, 13);
  CGPoint previous = start;
  for (int i = 1; i <= steps; i++) {
    double t = (double)i / steps;
    double eased = t * t * (3.0 - 2.0 * t);
    double offset = sin(M_PI * t) * bow;
    CGPoint step = CGPointMake(start.x + dx * eased + nx * offset,
                               start.y + dy * eased + ny * offset);
    CGEventRef move = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, step, kCGMouseButtonLeft);
    // 补上每步真实位移量：游戏按 delta 判断“指针真的动了”，缺省的 0 会被当成静止。
    CGEventSetIntegerValueField(move, kCGMouseEventDeltaX, (int64_t)lround(step.x - previous.x));
    CGEventSetIntegerValueField(move, kCGMouseEventDeltaY, (int64_t)lround(step.y - previous.y));
    CGEventPost(kCGHIDEventTap, move);
    CFRelease(move);
    previous = step;
    usleep((useconds_t)(RandomBetween(low, high) * 1000));
  }
}

- (void)postMouseAtPoint:(CGPoint)point jitter:(double)jitter {
  usleep((useconds_t)(RandomBetween(120, 380) * 1000));
  BOOL humanize = jitter > 3.0;
  if (humanize && arc4random_uniform(100) < 20) {
    CGPoint glance = RandomPointNear([self mouseLocation], RandomBetween(40, 90));
    [self moveMouseTo:glance delayLow:12 delayHigh:26];
    usleep((useconds_t)(RandomBetween(90, 240) * 1000));
  }
  CGPoint target = RandomPointNear(point, jitter);
  if (humanize && arc4random_uniform(100) < 25) {
    CGPoint overshoot = RandomPointNear(target, 16.0);
    [self moveMouseTo:overshoot delayLow:9 delayHigh:20];
    usleep((useconds_t)(RandomBetween(50, 140) * 1000));
  }
  [self moveMouseTo:target delayLow:9 delayHigh:22];
  usleep((useconds_t)(RandomBetween(60, 150) * 1000));
  CGEventRef down = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, target, kCGMouseButtonLeft);
  CGEventSetIntegerValueField(down, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, down);
  // 同样按住 120ms：游戏对过短的合成点击会漏掉。
  usleep(kClickHoldMicros);
  CGEventRef up = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, target, kCGMouseButtonLeft);
  CGEventSetIntegerValueField(up, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, up);
  CFRelease(down);
  CFRelease(up);
  if (humanize && arc4random_uniform(100) < 30) {
    [self moveMouseTo:RandomPointNear(target, 3.0) delayLow:14 delayHigh:30];
  }
}

- (void)emitFlow {
  if (!self.onFlowUpdate) return;
  self.onFlowUpdate(FlowScreenName(self.lastScreen), self.cycleCount, self.failureCount, self.actionCount);
}

- (void)emitStatus:(NSString *)status {
  if (self.onStateChange) self.onStateChange(self.isRunning, status);
}

// 输入源 API 只能在主线程调用，这里在输入队列上跑一次只读调用做自检：
// 旧代码在这一步会撞上 HIToolbox 的 dispatch_assert_queue 直接闪退。
- (void)runInputSourceSelfTest {
  dispatch_async(self.inputQueue, ^{
    WriteDiag(@"tis selftest bg current=%@", CopyCurrentInputSourceID() ?: @"(null)");
  });
}

- (NSSize)targetWindowSize {
  NSString *alias = self.processName.length > 0 ? self.processName : @"World of Warcraft";
  CGRect bounds = [self.capture windowBoundsForTargetAlias:alias];
  if (CGRectIsEmpty(bounds)) return NSZeroSize;
  return NSMakeSize(bounds.size.width, bounds.size.height);
}

@end
