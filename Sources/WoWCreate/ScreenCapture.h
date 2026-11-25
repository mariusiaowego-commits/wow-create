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
- (BOOL)isRect:(CGRect)rect redDominantInImage:(CGImageRef)image;
- (BOOL)isRect:(CGRect)rect grayDominantInImage:(CGImageRef)image;
- (double)redRatioInRect:(CGRect)rect image:(CGImageRef)image;
- (double)brightnessInRect:(CGRect)rect image:(CGImageRef)image;
// 在给定区域内找出暗色矩形块（输入框），返回窗口归一化坐标下的 CGRect 列表，按宽度降序。
- (NSArray<NSValue *> *)darkBoxesInRect:(CGRect)rect
                               minWidth:(double)minWidth
                               maxWidth:(double)maxWidth
                                  image:(CGImageRef)image;
@end

NS_ASSUME_NONNULL_END
