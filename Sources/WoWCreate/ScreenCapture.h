#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface WindowSnapshot : NSObject
@property (nonatomic, readonly) pid_t pid;
@property (nonatomic, readonly) CGRect bounds;
@property (nonatomic, readonly, nullable) CGImageRef image;
@end

@interface ScreenCapture : NSObject
- (nullable WindowSnapshot *)snapshotForProcessName:(NSString *)processName;
- (nullable WindowSnapshot *)snapshotForTargetAlias:(NSString *)targetAlias;
// 只读窗口几何（不截图），找不到返回 CGRectZero。
- (CGRect)windowBoundsForTargetAlias:(NSString *)alias;
- (BOOL)isRect:(CGRect)rect redDominantInImage:(CGImageRef)image;
- (BOOL)isRect:(CGRect)rect grayDominantInImage:(CGImageRef)image;
- (double)redRatioInRect:(CGRect)rect image:(CGImageRef)image;
- (double)brightnessInRect:(CGRect)rect image:(CGImageRef)image;
// 在给定区域内找出暗色矩形块（输入框），返回窗口归一化坐标下的 CGRect 列表，按宽度降序。
- (NSArray<NSValue *> *)darkBoxesInRect:(CGRect)rect
                               minWidth:(double)minWidth
                               maxWidth:(double)maxWidth
                                  image:(CGImageRef)image;
// 两张图在给定区域内的差异比例（亮度差 > 30 记为变化），用于判断“输入是否真的进去了”。
- (double)changeRatioInRect:(CGRect)rect from:(CGImageRef)before to:(CGImageRef)after;
// 在给定区域内找最大的红色连通块，返回其在整图归一化坐标下的中心点；找不到返回 CGPointZero。
- (CGPoint)largestRedBlobCenterInRect:(CGRect)rect image:(CGImageRef)image;
// 窗口“内容区”在屏幕上的矩形：kCGWindowBounds 可能含窗口阴影，用截图像素尺寸反推后抵消。
- (CGRect)contentRectForSnapshot:(WindowSnapshot *)snapshot;
@end

NS_ASSUME_NONNULL_END
