# 分类回归夹具

把以下 13 张 1660×1094 的游戏窗口截图放到本目录（不要提交，已 gitignore）：

| 文件名 | 画面 |
| --- | --- |
| `login.png` | 登录界面（重新连接/退出） |
| `character-list.png` | 普通服务器角色列表（顶部有“规则集”） |
| `character-list-menu.png` | 角色列表但打开了选项菜单（应识别为“未识别界面”，不应误点） |
| `rule-set.png` | 规则集选择（PvP 卡片 + 取消/选择） |
| `rule-set-unselected.png` | 规则集选择但 PvP 未选中（“选择”是禁用灰） |
| `creation.png` | 角色创建（联盟/部落/职业） |
| `creation-red-robe.png` | 角色创建（角色穿红袍，`LoginBtn` 区红色占比 0.51，易误判成登录界面） |
| `naming.png` | 命名界面（主名/副名 + 完成） |
| `naming-empty.png` | 命名界面（两个输入框都是空的） |
| `failure-dialog.png` | 阵营不平衡弹窗（确定） |
| `back-creation.png` | 弹窗关闭后第一次后退（角色创建） |
| `back-list.png` | 第二次后退（PvP 角色列表） |
| `back-login.png` | 第三次后退（回到登录界面） |

运行：

```bash
./Scripts/test-classify.sh /path/to/fixtures
```

缺图会显示 `SKIP`，不会记为通过。
