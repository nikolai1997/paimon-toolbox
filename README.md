<p align="center">
  <img src="docs/assets/app-icon.png" alt="派蒙工具箱图标" width="128">
</p>

# 派蒙工具箱

派蒙工具箱是一个 macOS 原神工具应用。可以查看角色与武器资料、整理祈愿记录、规划单项或批量养成，也可以查看实时便签、打开官方大地图和云·原神。

本项目是非官方工具，和 HoYoverse / 米哈游没有从属关系。

![派蒙工具箱总览](docs/assets/app-overview.png)

## 功能一览

### 批量养成

把多个角色、武器放进同一个批次，分别设置等级、突破和天赋目标。记录共享库存后，可以查看每个目标的进度、整批材料缺口，以及今天可刷的来源和预计树脂消耗。也可以标记优先目标，把它缺的材料排在前面。

![批量养成的刷取安排与材料缺口](docs/assets/app-batch-planner.png)

### 云·原神

在工具箱里打开云·原神官方网页，切换栏目时可以保留游戏页面。支持独立浮窗、置顶、macOS 全屏，也可以返回主窗口。登录、排队与游玩仍由云·原神官方服务提供；内置页面无法使用时，可在浏览器中打开。

![派蒙工具箱中的云·原神入口](docs/assets/app-cloud-game.png)

### 祈愿记录与大地图

支持导入和导出 UIGF，按 UID 隔离祈愿记录；活动池和常驻池的垫数分开展示。

![祈愿记录统计](docs/assets/app-gacha.png)

官方大地图支持独立置顶浮窗。

![官方大地图](docs/assets/app-map.png)

### 其他功能

- 角色、武器、材料资料库
- 单项养成计划、当前卡池与复刻间隔
- 米游社扫码登录与每日签到
- 实时便签：原粹树脂、每日委托和探索派遣状态
- 官方公告正文阅读
- 可自定义侧栏显示栏目
- 局域网桌面 ESP 摆件发现、配对与状态同步
- macOS 桌面小组件：按尺寸选择签到、祈愿或今日养成，支持保存方案和隐藏 UID
- GitHub Pages 在线数据更新
- 离线 `data-pack-YYYY.MM.DD.zip` 导入兜底
- 软件自动更新与签名校验，GitHub 连接失败时可前往夸克手动下载

## 数据来源

App 默认从公开数据仓库读取生成后的 JSON：

```txt
https://nikolai1997.github.io/paimon-toolbox-data/metadata.json
```

当前数据生成链路见 [docs/data-source-configuration.md](docs/data-source-configuration.md)。

基础资料主要来自公开项目 `theBowja/genshin-db`，卡池信息来自 `SnapHutaoRemasteringProject/Snap.Metadata`，公告来自米哈游官方公告接口。生成后的数据由独立数据仓库发布，App 不直接依赖上游项目运行。

## 安装

当前发布包没有使用 Developer ID 签名，也未经过 Apple 公证。首次打开时，macOS 会提示无法验证开发者，这是未公证 App 的系统行为。

1. 打开 DMG，把“派蒙工具箱”拖入“应用程序”。
2. 在 Finder 的“应用程序”中右键“派蒙工具箱”，选择“打开”。
3. 在再次出现的提示中选择“打开”。
4. 如果仍被阻止，进入“系统设置” > “隐私与安全性”，在安全性提示旁选择“仍要打开”。

安装包可从 [GitHub Releases](https://github.com/nikolai1997/paimon-toolbox/releases/latest) 或[夸克网盘](https://pan.quark.cn/s/2c714884bcfa)获取。每次更新后，macOS 可能会再次要求确认。

## 许可证

代码以 MIT License 开源。第三方项目的版权与许可声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。游戏素材、名称、图标和公告的权利归其各自权利方所有。

## Star 趋势

[![Star History Chart](https://api.star-history.com/svg?repos=nikolai1997/paimon-toolbox&type=Date)](https://www.star-history.com/#nikolai1997/paimon-toolbox&Date)

## 支持开发者

如果派蒙工具箱对你有帮助，欢迎请开发者喝杯咖啡。你的支持，是我持续维护和改进的动力。

| 微信 | 支付宝 |
| :---: | :---: |
| <img src="assets/donations/wechat.png" alt="微信赞赏码" width="260"> | <img src="assets/donations/alipay.png" alt="支付宝赞赏码" width="260"> |

感谢打赏，祝老板银行卡余额比我的感谢词还长

自愿赞赏，不影响任何功能的使用。
