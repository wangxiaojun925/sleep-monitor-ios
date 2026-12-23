# 睡眠监测（iOS）

一款 iOS 睡眠监测应用（SwiftUI）。手机放在枕边即可采集加速度计与麦克风数据，实现：

- **睡眠时长与质量评分**（0~100 综合分 + 各维度子分）
- **睡眠分期**（清醒 / 浅睡 / 深睡 / REM）与**连续睡眠曲线**（按阶段着色）
- **鼾声 / 梦话自动录音**（基于频谱特征区分）+ **呼吸暂停筛查**（疑似暂停段同样录音）
- **声音圆点开关**：点「鼾声 / 梦话 / 呼吸暂停」标签显示或隐藏对应圆点
- **音纹回放**：波形 + 进度 + 拖动定位（列表中播放按钮常显，点一下直接播）
- **音频中断自动恢复**：来电 / 闹钟 / Siri 等打断后自动继续录音
- **监测草稿自动保存**：每 30 秒写盘，App 被系统终止后可恢复或生成报告
- **录音 7 天循环自动删除**
- **睡眠报告**：睡眠效率、夜间觉醒、阶段占比、声音事件列表

> ⚠️ **免责声明**：本应用为消费级睡眠辅助工具，**不用于任何医疗诊断**。睡眠分期仅基于手机运动传感器估算；REM 为近似值；呼吸暂停提示只是筛查式提醒，**不能替代医院多导睡眠图（PSG）**。如有睡眠健康疑虑，请咨询专业医生。

---

## 一、重要前提

1. **本机编译需要 macOS + Xcode**（Xcode 15+）。没有 Mac 可走云端构建（Codemagic），见第六节。
2. 需要 **iPhone（iOS 16 及以上）** 和 Apple ID（免费账号即可，签名 7 天后过期需重签）。
3. 手机需**放在枕边并保持充电**（屏幕可关闭，应用依赖后台音频模式持续工作）；建议关闭「低电量模式」。

## 二、项目结构

```
sleep-monitor-ios/
├── project.yml                      # XcodeGen 工程描述
├── codemagic.yaml                   # Codemagic 云端构建配置（当前使用）
├── .github/workflows/build-ipa.yml  # GitHub Actions 备用构建
├── tools/generate_icon.py           # 重新生成 App 图标（Python + Pillow）
├── README.md
└── SleepMonitor/
    ├── Info.plist                   # 权限与后台音频声明
    ├── Assets.xcassets/             # App 图标
    ├── SleepMonitorApp.swift        # App 入口
    ├── Models/
    │   ├── SleepStage.swift
    │   ├── SleepEpoch.swift
    │   ├── AudioEvent.swift
    │   └── SleepSession.swift
    ├── Services/
    │   ├── MotionCollector.swift        # 加速度计采集
    │   ├── AudioMonitor.swift           # 麦克风 + 鼾声/梦话/呼吸暂停检测 + 录音
    │   ├── SleepStageClassifier.swift   # 睡眠分期
    │   ├── QualityScorer.swift          # 质量评分
    │   ├── RecordingManager.swift       # 7 天循环删除
    │   ├── SleepSessionStore.swift      # 会话持久化
    │   └── MonitoringDraftStore.swift   # 监测草稿（防丢数据）
    ├── ViewModels/
    │   └── MonitoringViewModel.swift
    ├── Views/
    │   ├── RootView.swift
    │   ├── HomeView.swift
    │   ├── MonitoringView.swift
    │   ├── SessionDetailView.swift
    │   ├── HistoryView.swift
    │   ├── SettingsView.swift
    │   └── Components/
    │       ├── HypnogramChart.swift     # 连续睡眠曲线 + 声音圆点开关
    │       ├── AudioEventsSection.swift # 声音事件列表
    │       └── WaveformPlayerView.swift # 音纹波形播放器
    └── Support/
        ├── Extensions.swift
        ├── StoragePaths.swift
        └── AudioPlaybackController.swift
```

App 图标已内置（`SleepMonitor/Assets.xcassets/AppIcon.appiconset`），主题为深蓝夜空 + 金月 + 朱红「眠」印章 + 金色祥云纹。想更换设计，编辑 `tools/generate_icon.py` 后运行 `python tools/generate_icon.py` 即可重新生成全部尺寸。

## 三、算法说明

### 1. 睡眠分期（`SleepStageClassifier.swift`）

- 加速度计 50Hz 采样 → 每 **30 秒一个 epoch**，取该 epoch 的平均体动
  - `activity = |√(x²+y²+z²) − 1.0|`（去掉 1g 重力），归一化 `min(activity / 1.5, 1.0)`
- 平滑：对每个 epoch 取前后各 4 个 epoch（约 ±2 分钟）滑动平均，减少抖动
- **按活动量从低到高排名分配阶段**（固定占比，保证四阶段都有）：

| 阶段 | 占比 | 依据 |
|------|------|------|
| 清醒 | 约 8% | 活动量最高的一档 |
| REM | 约 18% | 次高的一档 |
| 浅睡 | 约 40% | 中间一档 |
| 深睡 | 约 34% | 活动量最低的一档 |

> 深睡 = 当晚体动最安静的约三分之一时段，是**相对排名**，不是医学级检测（没有脑电/心率）。REM 为近似值。

### 2. 鼾声 / 梦话区分（`AudioMonitor.swift`）

- 对每个音频缓冲做 **FFT**，计算 **500Hz 以下能量占比**
- 整段录音累计平均：**低频占比 ≥ 50% → 鼾声**，否则 → **梦话**
- 噪声底自动校准：启动后取若干缓冲的中位数作为噪声底，之后空闲时缓慢自适应
- 动态阈值：`loudThreshold = 噪声底 × 4`（限制 0.008 ~ 0.06）

### 3. 录音分段规则

- 检测到声音 → 开始录音（首帧写入）
- **最后一次声音后再静音 20 秒** → 本段结束
- **单段最长 5 分钟**，到点自动切段；若仍在响 → 立即开始新的一段（循环续录）
- 采样率优先 16kHz（约 48kHz 体积的 1/3），`.caf` 线性 PCM 保存
- 事件列表可展开音纹波形：显示播放进度（0.05 秒刷新）、可拖动定位

### 4. 呼吸暂停筛查（`AudioMonitor.swift`）

- 前一段鼾声/梦话录音结束后，**立即开始录「静音段」**（不间断）
- 判定：**静音 ≥ 10 秒 且 当前体动 < 0.10** → 记为疑似呼吸暂停
- 该静音段的录音作为事件录音（`recordingURL`），可在列表中播放/看音纹
- 结束条件：
  - 声音回来 → 结束静音段（≥10 秒才算），并立即开始新的鼾声/梦话录音
  - 体动明显（≥0.10）→ 放弃本段，不记事件
  - 静音录满 **60 秒** → 按 10 秒门槛判定后结束
- 事件时长 = 实际静音时长（10~60 秒），开始时间 = 静音开始时刻

> ⚠️ 只是"声音中断"的筛查式提醒，没有气流/血氧数据，不能作为诊断依据。

### 5. 质量评分（`QualityScorer.swift`）

```
总分 = round( 100 × ( 时长×30% + 效率×25% + 深睡×25% + 连续性×20% − 呼吸暂停扣分 ) )
```

| 维度 | 满分 | 规则 |
|------|------|------|
| 时长（总睡眠，不含清醒） | 7~9 小时 | 6~7 / 9~10h=0.8；5~6 / 10~11h=0.6；4~5h=0.4；>11h=0.3；<4h=0.2 |
| 效率（总睡眠÷卧床） | ≥85% | 否则 效率 ÷ 0.85 |
| 深睡（深睡÷总睡眠） | ≥15% | 否则 占比 ÷ 0.15 |
| 连续性（夜间觉醒次数） | 0~1 次 | 2=0.85；3=0.7；4=0.55；≥5=0.4 |

- **呼吸暂停扣分**：每个疑似事件 −3%，最多 −25%
- 分数颜色：≥80 绿 / 60~79 黄 / <60 红
- 注：因分期按固定占比排名分配，深睡占比通常≈34%，「深睡」子分基本恒为满分；真正影响分数的是时长、效率、觉醒次数、呼吸暂停

### 6. 音频中断自动恢复

- 监听 `AVAudioSession.interruptionNotification`（来电 / 闹钟 / Siri / 微信通话等）
- 中断开始：收尾当前片段；中断结束：重新激活会话 → 重启引擎 → 失败则重装 tap
- 每 60 秒健康检查 `engine.isRunning`，意外停止自动拉起
- 监测界面会显示橙色「音频被系统中断」提示条

### 7. 监测草稿（防数据丢失）

- 监测中**每 30 秒** + **进入后台时**把草稿写入 `Documents/monitoring_draft.json`
  （开始时间、已采集 epochs、已录事件）
- App 被系统终止后重新打开 → 首页提示「发现未结束的睡眠监测」：
  - **恢复并继续监测**：恢复已存数据、重启传感器、接着记录
  - **结束并生成报告**：用已保存数据生成报告
- 正常结束 → 清除草稿；有草稿时「开始监测」会提示先处理，防误删

### 8. 曲线与交互

- **连续曲线**：y = 0.7 × 活动量（按 90 分位归一化）+ 0.3 × 阶段；按阶段分色（深睡/浅睡/REM/清醒）
- **声音圆点**：图例下方三个开关按钮（鼾声 / 梦话 / 呼吸暂停），**默认隐藏**，点一下显示该类的点，再点隐藏
  - 颜色：鼾声 青 `#00B8D4` / 梦话 紫 `#8E24AA` / 呼吸暂停 红 `#E53935`
- **声音事件列表**：播放按钮常显，点一下直接播放；播放时自动展开该事件的音纹波形 + 进度条，可拖动跳转

### 9. 数据存储

- `Documents/sleep_sessions.json` —— 历史会话
- `Documents/Recordings/*.caf` —— 录音片段
- `Documents/monitoring_draft.json` —— 监测草稿
- **7 天循环删除**：启动/结束监测时清理超过 7 天的录音

## 四、权限说明

| 权限 | 用途 |
|------|------|
| 麦克风（NSMicrophoneUsageDescription） | 检测鼾声、梦话、呼吸声并录音 |
| 运动传感器（NSMotionUsageDescription） | 体动采集，用于睡眠分期 |
| 后台音频（UIBackgroundModes = audio） | 锁屏后持续监测 |

## 五、本地搭建（有 Mac 时）

### 方式 A：XcodeGen（推荐）

1. `brew install xcodegen`
2. 在 `sleep-monitor-ios/` 执行 `xcodegen generate`
3. 打开 `SleepMonitor.xcodeproj` → Signing & Capabilities 选 Team → 选 iPhone → Run

### 方式 B：手动创建

1. Xcode → New → Project → iOS → App（名称 `SleepMonitor`，SwiftUI）
2. 把 `SleepMonitor/` 下各文件夹拖入工程（含 Assets.xcassets）
3. 按仓库 `Info.plist` 添加：`NSMicrophoneUsageDescription`、`NSMotionUsageDescription`、`UIBackgroundModes = audio`、`UILaunchScreen`
4. 签名运行

## 六、云端构建 + 安装（当前路线：Codemagic + Sideloadly）

1. **代码在 GitHub** 的 `main` 分支（`wangxiaojun925/sleep-monitor-ios`，已设为 Public）
2. **Codemagic**：<https://codemagic.io>，用 GitHub 登录 → 应用 `sleep-monitor-ios`
   - **Start new build** → Workflow 选 `build-unsigned-ipa` → 分支 `main`
   - 配置在 `codemagic.yaml`：`brew install xcodegen` → `xcodegen generate` → `xcodebuild archive`（不签名）
   - 校验 `SleepMonitor.app` 存在 → `Payload/` 打包 → `zip` 成 `SleepMonitor.ipa` → **校验 IPA 大小**（<200KB 直接失败）
   - 约 10~15 分钟后在 **Artifacts** 下载 `SleepMonitor.ipa`（正常应为 500KB 以上）
3. **Sideloadly** 安装（Windows）：
   - 电脑装 Sideloadly + 苹果官方 iTunes/iCloud 驱动
   - iPhone 连电脑 → 把 IPA 拖入 Sideloadly → 输入 Apple ID → Start
   - 首次：手机 设置 → 通用 → VPN 与设备管理 → 信任开发者证书
4. **免费 Apple ID**：签名 **7 天过期**，过期后重新用 Sideloadly 签一次即可（数据保留）；最多同时 3 个 App

> 备用：`.github/workflows/build-ipa.yml`（GitHub Actions，macos-13）。新账号的 macOS runner 可能排队或受限，以 Codemagic 为准。

## 七、已知限制

1. **分期为相对排名**：无心率/眼动信号，REM 为近似估计；深睡占比固定约 34%。
2. **呼吸暂停非诊断**：仅基于声音中断筛查，无气流/血氧/胸腹运动数据，可能误判或漏判。
3. **评分是经验公式**：权重与阈值未经临床验证；「深睡」子分基本恒满分。
4. **后台限制**：iOS 可能因内存压力终止后台 App；已用草稿机制兜底（最多丢 30 秒），建议保持充电、关闭低电量模式。
5. **录音格式**：`.caf` 16kHz 线性 PCM，单段最长 5 分钟；7 天循环删除。
6. **签名 7 天**：免费 Apple ID 需定期重签。

## 八、后续可扩展方向

- 接入 HealthKit / Apple Watch 心率、血氧、呼吸频率，提升 REM 与呼吸暂停精度
- 用真实信号（HRV、呼吸规律）替代纯体动的相对分期
- `.caf` 转码 `.m4a` 以减小体积
- 周报/月报趋势统计

## 九、更新记录（近期）

- 睡眠分期改为按活动量排名分配（修复"整晚都是深睡"）
- 鼾声/梦话改用 FFT 低频能量占比判别（修复大部分鼾声被判梦话）
- 录音规则：最后一次声音后静音 20 秒结束、单段最长 5 分钟自动切段
- 呼吸暂停改为录「静音段」并带录音（≥10 秒阈值，最长 60 秒）
- 睡眠曲线改为连续曲线 + 分阶段着色，声音圆点可分类开关
- 音纹波形 + 进度条 + 拖动定位；播放按钮常显、点一下直接播
- 音频中断（来电/闹钟等）自动恢复 + 每 60 秒引擎健康检查
- 监测草稿每 30 秒落盘，App 被杀后可恢复继续或生成报告
- 修复 `Info.plist` 缺 `CFBundleExecutable` 导致安装失败；加固构建脚本（`set -e` + 大小校验）
