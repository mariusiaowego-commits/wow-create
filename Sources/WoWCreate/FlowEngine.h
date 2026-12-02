#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// 建号失败后的两种应对策略：
// 方案1 回退重连 —— 退回到登录界面重新连接，整条流程重走一遍；
// 方案2 原地重提 —— 留在命名界面直接再提交一次，不重连（省掉约 60 秒）。
typedef NS_ENUM(NSInteger, FlowStrategy) {
  FlowStrategyBackout = 0,
  FlowStrategyResubmit = 1,
};

@interface FlowEngine : NSObject
@property (nonatomic, copy, nullable) void (^onStateChange)(BOOL running, NSString *status);
@property (nonatomic, copy, nullable) void (^onFlowUpdate)(NSString *screenName, NSInteger cycle, NSInteger failures, NSInteger actions);
@property (nonatomic, assign) BOOL stopWhenFocusLeaves;
@property (nonatomic, assign) BOOL panelOpen;
@property (nonatomic, assign) BOOL dryRun;
@property (nonatomic, assign) BOOL singleStep;
@property (nonatomic, assign) FlowStrategy strategy;
@property (nonatomic, copy) NSString *mainName;
@property (nonatomic, copy) NSString *secondaryName;

- (void)startWithProcessName:(NSString *)processName;
- (void)stop;
- (void)stepOnce;
- (void)runInputSourceSelfTest;
// 查询当前目标窗口尺寸（pt，来自 kCGWindowBounds，不截图）；未找到返回 NSZeroSize。
- (NSSize)targetWindowSize;

@property (atomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) NSInteger cycleCount;
@property (nonatomic, readonly) NSInteger failureCount;
@property (nonatomic, readonly) NSInteger actionCount;
@end

NS_ASSUME_NONNULL_END
