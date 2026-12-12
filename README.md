# 睡眠监测（iOS）

一款 iOS 睡眠监测应用（SwiftUI）。手机放在枕边即可采集加速度计与麦克风数据，实现：

- **睡眠时长与质量评分**（0~100 综合分 + 各维度子分）
- **睡眠分期**（清醒 / 浅睡 / 深睡 / REM），并绘制整晚分期图（hypnogram）
- **报告与图表可视化**（历史趋势、阶段占比、睡眠效率、夜间觉醒）
- **鼾声 / 梦话自动录音**（检测到事件时录制片段）
- **呼吸暂停筛查提醒**（基于鼾声/呼吸声中断，仅筛查式，非诊断）
- **录音 7 天循环自动删除**（超过 7 天的录音片段自动清理）

> ⚠️ **免责声明**：本应用为消费级睡眠辅助工具，**不用于任何医疗诊断**。睡眠分期仅基于手机运动传感器估算；REM 为近似值；呼吸暂停提示只是筛查式提醒，**不能替代医院多导睡眠图（PSG）**。如有睡眠健康疑虑，请咨询专业医生。

---

## 一、重要前提

1. **本机编译需要 macOS**。iOS 应用需要 Xcode（macOS 独占），本仓库只提供完整源码，Windows 无法本机编译。**没有 Mac 也没关系**：本仓库已配好「GitHub Actions 云端构建 + AltStore 免费安装」路线，全程只需 Windows 电脑 + iPhone，见第八节。
2. 需要一台 **iPhone（iOS 16 及以上）**，以及一个 Apple ID（免费账号即可，但 7 天需自动续签，见第八节）。
3. 手机需**放在枕边并保持充电**（屏幕可关闭，应用依赖后台音频模式持续工作）。

## 二、项目结构

```
sleep-monitor-ios/
├── project.yml                      # XcodeGen 工程描述（可选，推荐）
├── README.md
├── tools/
│   └── generate_icon.py             # 重新生成 App 图标（Python + Pillow）
└── SleepMonitor/
    ├── Info.plist                   # 权限与后台音频声明
    ├── Assets.xcassets/             # App 图标（深蓝夜空 + 金月 + 朱红「眠」印章）
    ├── SleepMonitorApp.swift        # App 入口
    ├── Models/                      # 数据模型
    │   ├── SleepStage.swift
    │   ├── SleepEpoch.swift
    │   ├── AudioEvent.swift
    │   └── SleepSession.swift
    ├── Services/                    # 核心服务
    │   ├── MotionCollector.swift    # 加速度计采集
    │   ├── AudioMonitor.swift       # 麦克风 + 鼾声/梦话/呼吸暂停检测 + 录音
    │   ├── SleepStageClassifier.swift
    │   ├── QualityScorer.swift
    │   ├── RecordingManager.swift   # 7 天循环删除
    │   └── SleepSessionStore.swift  # 本地持久化
    ├── ViewModels/
    │   └── MonitoringViewModel.swift
    ├── Views/                       # SwiftUI 界面
    │   ├── RootView.swift
    │   ├── HomeView.swift
    │   ├── MonitoringView.swift
    │   ├── SessionDetailView.swift
    │   ├── HistoryView.swift
    │   ├── SettingsView.swift
    │   └── Components/
    │       ├── HypnogramChart.swift
    │       └── AudioEventsSection.swift
    └── Support/                     # 工具扩展
        ├── Extensions.swift
        ├── StoragePaths.swift
        └── AudioPlaybackController.swift
```

App 图标已内置（`SleepMonitor/Assets.xcassets/AppIcon.appiconset`），主题为深蓝夜空 + 金月 + 朱红「眠」印章 + 金色祥云纹。想更换设计，编辑 `tools/generate_icon.py` 后运行 `python tools/generate_icon.py` 即可重新生成全部尺寸。

## 三、搭建与运行（有 Mac 时）

### 方式 A：XcodeGen（推荐，可复现）

1. 安装 XcodeGen：`brew install xcodegen`
2. 在 `sleep-monitor-ios/` 目录执行：

   ```bash
   xcodegen generate
   ```

3. 打开生成的 `SleepMonitor.xcodeproj`。
4. 在 Xcode 中选中项目 → Signing & Capabilities → 选择你的 Team。
5. 选择你的 iPhone 为运行目标，点击 Run。

### 方式 B：手动创建

1. Xcode → File → New → Project → iOS → App。
2. 工程名 `SleepMonitor`，Interface 选 SwiftUI，Language 选 Swift。
3. 把 `SleepMonitor/` 下的 `Models`、`Services`、`ViewModels`、`Views`、`Support`、`Assets.xcassets` 文件夹拖入工程（勾选 Copy items if needed，target 勾选 SleepMonitor）。
4. 打开生成的 `Info.plist`，添加以下键（内容见仓库 `Info.plist`）：

   - `NSMicrophoneUsageDescription` —— 麦克风用途说明
   - `NSMotionUsageDescription` —— 运动传感器用途说明
   - `UIBackgroundModes` = `audio` —— 后台录音
   - `UILaunchScreen`（空字典）—— 避免被缩放

5. 签名并运行（同方式 A 第 4、5 步）。

## 四、权限说明

| 权限 | 用途 |
|------|------|
| 麦克风（NSMicrophoneUsageDescription） | 检测鼾声、梦话、呼吸声并录音 |
| 运动传感器（NSMotionUsageDescription） | 体动采集，用于睡眠分期 |
| 后台音频（UIBackgroundModes = audio） | 锁屏后持续监测 |

录音片段只保存在本机 `Documents/Recordings/`，超过 7 天自动删除。

## 五、算法与阈值调校

### 睡眠分期（`SleepStageClassifier.swift`）

夜间体动幅度整体很小且因手机而异，固定阈值容易把整晚都判成同一阶段（例如全是深睡）。因此改为**按当晚活动量排名**做相对划分，保证四种阶段都有合理占比：

| 阶段 | 占比 | 依据 |
|------|------|------|
| 清醒 | 约 8% | 活动量最高的一档（翻身、起身等） |
| REM | 约 18% | 次高的一档 |
| 浅睡 | 约 40% | 中间一档 |
| 深睡 | 约 34% | 活动量最低的一档 |

| 参数 | 默认值 | 含义 |
|------|--------|------|
| `smoothWindow` | 4 | 滑动平均窗口（个 epoch，每个 30 秒），减少抖动 |
| 分位点 | 0.92 / 0.74 / 0.34 | 清醒 / REM / 浅睡 的排名分界，可微调 |

> 排名分配保证曲线不会"整晚都是深睡"，但**绝对精度有限**（无心率/眼动信号，REM 为近似）。真机标定：可对照次日精神状态微调三个分位点。

### 鼾声 / 梦话 / 呼吸暂停（`AudioMonitor.swift`）

- **鼾声**：响度超阈值且零交叉率（ZCR）低（低频规律声）。
- **梦话**：响度超阈值且 ZCR 高（高频多变的说话声）。
- **呼吸暂停**：体动极小（可能入睡）时，声音中断超过约 10 秒触发筛查提醒。
- **录音分段规则**：第一次声音触发录音；最后一次声音后**再录 15 秒**才结束本段；单段最长 **3 分钟**，到点自动切段，若仍在响则立即续录下一段（循环）。
- **采样率**：优先请求 16kHz，录音体积约为 48kHz 的三分之一。
- **曲线展示**：鼾声（蓝虚线）与呼吸暂停（橙虚线）标记在睡眠曲线上，点击标记可看时长与时间。

| 参数 | 默认值 |
|------|--------|
| `loudThreshold`（动态） | 噪声底 × 4，限制在 0.008 ~ 0.06 |
| `silenceThreshold`（动态） | 噪声底 × 1.5，限制在 0.003 ~ 0.02 |
| `minEventDuration` | 1.0 秒 |
| `postRoll` | 15 秒（最后一次声音后的延长录制） |
| `maxSegmentDuration` | 180 秒（单段最长，自动切段） |
| `apneaGap` | 10.0 秒 |
| `apneaActivityMax` | 0.10 |
| `snoreZCRThreshold` | 0.02 |
| 噪声底校准 | 启动后前 3 秒采样中位数，之后空闲时缓慢自适应 |

## 六、已知限制

1. **REM 精度有限**：手机无心率/眼动信号，REM 仅为近似估计。
2. **呼吸暂停非诊断**：只能基于鼾声/呼吸声中断做筛查式提醒。
3. **后台限制**：iOS 对后台运行有约束，长时间监测建议保持充电并关闭低电量模式；系统可能随时中断后台任务，属平台限制。
4. **录音格式**：事件片段以 `.caf`（16kHz 线性 PCM）保存，单段最长 3 分钟；7 天循环删除会持续释放空间。

## 七、后续可扩展方向

- 接入 HealthKit 或 Apple Watch 心率/血氧，显著提升 REM 与呼吸暂停精度。
- 加入 FFT 频谱分析，更准确区分鼾声频率带与梦话。
- 将 `.caf` 转码为 `.m4a`（AAC）以减小体积。
- 增加周报/月报趋势统计。

## 八、无 Mac 安装路线（云端构建 + AltStore，免费）

适合：只有 Windows 电脑 + iPhone，不想买 Mac、不想买开发者账号。

总流程：代码传到 GitHub → GitHub Actions 云端自动编译出 IPA → 手机通过 AltStore 安装（用你的免费 Apple ID 签名）→ 7 天自动续签。

### 第 1 步：把代码传到 GitHub（一次性，约 15 分钟）

**方式一：GitHub Desktop（推荐新手，图形界面，全程点鼠标）**

1. 注册 [GitHub](https://github.com) 账号：Sign up → 填邮箱/密码/用户名 → 收邮件验证码激活。
2. 安装 [GitHub Desktop](https://desktop.github.com)，打开后登录你的 GitHub 账号（File → Options → Accounts → Sign in）。
3. 菜单 **File → Add local repository** → 选择项目文件夹 `sleep-monitor-ios`（默认在 `C:\Users\15392\Documents\deepseek-harness\default-workspace\sleep-monitor-ios`）→ 弹窗提示时点 **create a repository**。
4. 左下角 Summary 填"初版" → 点 **Commit to main**（若按钮写的是 master 也一样）。
5. 点 **Publish repository** → 名字填 `sleep-monitor`（保持 Private）→ 点 **Publish**。
6. 浏览器打开 `https://github.com/你的用户名/sleep-monitor` → **Actions** 页 → 等构建转绿 ✓（约 10 分钟）。
7. 进入这次构建，底部 Artifacts 下载 **SleepMonitor-unsigned-ipa**，解压得到 `SleepMonitor.ipa`。

**方式二：Git 命令行（熟悉终端的话）**

```bash
cd sleep-monitor-ios
git init
git add .
git commit -m "睡眠监测 App 初版"
git branch -M main
git remote add origin https://github.com/你的用户名/sleep-monitor.git
git push -u origin main
```

**方式三：网页直接上传（不想装任何软件）**

仓库页面点 **uploading an existing file**，把整个 `sleep-monitor-ios` 文件夹拖进上传区提交即可（构建工作流会自动定位项目目录）。

> 建议把 Bundle ID 改成你自己的（避免与他人撞名）：改 `project.yml` 里的 `PRODUCT_BUNDLE_IDENTIFIER`（如 `com.你的名字.sleepmonitor`）后再推送。

### 第 2 步：电脑上装 AltServer（一次性）

1. 从 <https://altstore.io> 下载 **AltServer for Windows** 并安装。
2. 从 **apple.com**（不要用微软商店版）下载安装 **iTunes** 和 **iCloud**，登录你的 Apple ID——AltServer 依赖它们的驱动。
3. iPhone 数据线连电脑，解锁并点"信任此电脑"。
4. 电脑任务栏 AltServer 图标（菱形）→ **Install AltStore** → 选你的 iPhone → 输入 Apple ID 密码。
5. iPhone：设置 → 通用 → VPN 与设备管理 → 信任你的开发者证书。桌面出现 AltStore 图标即成功。

### 第 3 步：把 App 装进手机

1. 把 `SleepMonitor.ipa` 传到手机，任选其一：
   - iCloud Drive（网页版 icloud.com 上传，手机"文件"App 里能看到）；
   - 微信/QQ 发给"文件传输助手"，手机上点开选"用其他应用打开"。
2. 用 **AltStore** 打开该 IPA（"用其他应用打开"里选 AltStore），或在 AltStore → My Apps → 右上角 **+** → 选择此 IPA。
3. 签名安装完成，桌面出现"睡眠监测"图标。首次打开允许"麦克风"和"运动与健身"权限即可使用。

### 日常使用与续签

- 免费 Apple ID 的签名 **7 天过期**。电脑 AltServer 保持后台运行、手机与电脑连同一 WiFi 时，AltStore 会**自动续签**，无需重新操作。
- 若 App 打不开：确认 AltServer 运行中且同 WiFi，打开 AltStore 点 Refresh All；或重新插数据线让 AltServer 刷新。
- 免费账号最多同时 3 个 App（AltStore 本身占 1 个）。

### 以后代码更新了怎么办

代码推送 GitHub → Actions 自动重新打包 → 下载新 IPA 用 AltStore 覆盖安装即可（数据保留）。
