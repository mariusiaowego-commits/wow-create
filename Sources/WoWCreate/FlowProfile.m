#import "FlowProfile.h"

static const CGRect kRegions[FlowRegionCount] = {
  // Coordinates are normalized against the WoW window image (title bar included).
  [FlowRegionLoginButton] = {{0.425, 0.503}, {0.148, 0.040}},
  [FlowRegionListEnter] = {{0.425, 0.894}, {0.148, 0.036}},
  // 这两个是“按钮带”而不是按钮本身：游戏 UI 会随内部分辨率/缩放整体漂移几像素，
  // 贴死的小矩形会掉出按钮（实测“创建角色”红色占比从 0.72 掉到 0.49，判成未识别界面）。
  [FlowRegionListBack] = {{0.005, 0.925}, {0.150, 0.060}},
  [FlowRegionListCreate] = {{0.715, 0.835}, {0.185, 0.055}},
  [FlowRegionRuleCancel] = {{0.014, 0.934}, {0.150, 0.037}},
  [FlowRegionRuleSelect] = {{0.831, 0.934}, {0.150, 0.037}},
  [FlowRegionHordeBanner] = {{0.145, 0.200}, {0.090, 0.600}},
  [FlowRegionDialogOk] = {{0.430, 0.546}, {0.135, 0.020}},
  [FlowRegionNameField] = {{0.290, 0.096}, {0.140, 0.022}},
  [FlowRegionBottomRight] = {{0.805, 0.912}, {0.150, 0.039}},
  [FlowRegionBottomLeft] = {{0.041, 0.912}, {0.150, 0.039}},
  [FlowRegionBottomRightSearch] = {{0.700, 0.880}, {0.300, 0.110}},
  [FlowRegionBottomLeftSearch] = {{0.020, 0.880}, {0.250, 0.110}},
  [FlowRegionDialogOkSearch] = {{0.380, 0.510}, {0.240, 0.100}},
};

static const CGPoint kPoints[FlowPointCount] = {
  [FlowPointReconnect] = {0.4988, 0.5229},
  [FlowPointRuleSetTab] = {0.5940, 0.0841},
  [FlowPointPvPCard] = {0.4060, 0.5484},
  [FlowPointRuleSelect] = {0.9072, 0.9543},
  [FlowPointRuleCancel] = {0.0904, 0.9543},
  [FlowPointMale] = {0.4740, 0.0950},
  [FlowPointUndead] = {0.1867, 0.3108},
  [FlowPointPriest] = {0.6180, 0.7850},
  [FlowPointCustomAppearance] = {0.8807, 0.9324},
  [FlowPointNameMain] = {0.3720, 0.1060},
  [FlowPointNameSecondary] = {0.6120, 0.1060},
  [FlowPointSubmit] = {0.8807, 0.9324},
  [FlowPointBackBottom] = {0.1169, 0.9324},
  [FlowPointBackList] = {0.0735, 0.9653},
  [FlowPointDialogOk] = {0.4988, 0.5576},
};

CGRect FlowRegionRect(FlowRegion region) {
  if (region < 0 || region >= FlowRegionCount) return CGRectZero;
  return kRegions[region];
}

CGPoint FlowPointValue(FlowPoint point) {
  if (point < 0 || point >= FlowPointCount) return CGPointZero;
  return kPoints[point];
}

FlowScreen FlowClassifyScreen(FlowRatioBlock redRatio, FlowRatioBlock brightness) {
  // Order matters: modal, then screens that share red accents, then icon-only screens.
  // 角色创建界面里角色模型穿红衣，会让“弹窗按钮”区域变红；左侧部落旗帜是深红大色块，
  // 用它排除创建界面，避免把红衣当成弹窗按钮而误按 Enter 跳过职业选择。
  if (redRatio(FlowRegionRect(FlowRegionDialogOk)) > 0.30 &&
      brightness(FlowRegionRect(FlowRegionNameField)) < 45.0 &&
      redRatio(FlowRegionRect(FlowRegionHordeBanner)) < 0.20) {
    return FlowScreenFailureDialog;
  }
  // 角色模型的红袍/红衣会落进“重新连接”探测区（实测红袍时该区红色占比 0.51），
  // 用左侧部落旗帜排除创建界面——创建界面有深红大色块，登录界面没有。
  if (redRatio(FlowRegionRect(FlowRegionLoginButton)) > 0.40 &&
      redRatio(FlowRegionRect(FlowRegionHordeBanner)) < 0.20) {
    return FlowScreenLogin;
  }
  // 未选中 PvP 时“选择”按钮是灰色禁用态，只能靠“取消”红 + 顶部没有姓名条来判定。
  if (redRatio(FlowRegionRect(FlowRegionRuleCancel)) > 0.35 &&
      brightness(FlowRegionRect(FlowRegionNameField)) < 10.0 &&
      redRatio(FlowRegionRect(FlowRegionHordeBanner)) < 0.20) {
    return FlowScreenRuleSet;
  }
  // 创建界面右下角有红色“自定义外观”按钮，普通服务器角色列表页没有（底部只有深色面板）。
  // 只看左侧深红区域会误判：角色列表页的“系统公告”面板同样是深红（实测红占比 0.26），
  // 误判成创建界面后去点“男性”，落点会打到顶部的“选项菜单”标签上。
  if (redRatio(FlowRegionRect(FlowRegionHordeBanner)) > 0.20 &&
      redRatio(FlowRegionRect(FlowRegionBottomRight)) > 0.40) {
    return FlowScreenCreation;
  }
  if (redRatio(FlowRegionRect(FlowRegionListEnter)) > 0.45) return FlowScreenCharacterList;
  // PvP 角色列表：右下“创建角色”与左下“后退”两块红按钮同时在（用带宽容 UI 漂移）。
  if (redRatio(FlowRegionRect(FlowRegionListBack)) > 0.28 &&
      redRatio(FlowRegionRect(FlowRegionListCreate)) > 0.20 &&
      // 命名界面的“完成”也在右下（0.805,0.912）。加上这条，命名界面不会被抢判成
      // PvP 列表——那会让成功判定误停（FlowEngine 里“疑似成功”分支）。
      redRatio(FlowRegionRect(FlowRegionBottomRight)) < 0.30) {
    return FlowScreenPvPList;
  }
  // 名字未输入时“完成”按钮是灰色禁用态，靠底部“后退”红 + 顶部姓名条深色来判定。
  if (redRatio(FlowRegionRect(FlowRegionBottomLeft)) > 0.40 &&
      brightness(FlowRegionRect(FlowRegionNameField)) > 10.0 &&
      brightness(FlowRegionRect(FlowRegionNameField)) < 60.0 &&
      redRatio(FlowRegionRect(FlowRegionDialogOk)) < 0.30) {
    return FlowScreenNaming;
  }
  return FlowScreenUnknown;
}

NSString *FlowScreenName(FlowScreen screen) {
  switch (screen) {
    case FlowScreenLogin: return @"登录界面";
    case FlowScreenCharacterList: return @"普通服务器角色列表";
    case FlowScreenRuleSet: return @"规则集选择";
    case FlowScreenCreation: return @"角色创建";
    case FlowScreenNaming: return @"命名界面";
    case FlowScreenFailureDialog: return @"阵营不平衡弹窗";
    case FlowScreenPvPList: return @"PvP 角色列表";
    case FlowScreenUnknown: return @"未识别界面";
  }
  return @"未知";
}
