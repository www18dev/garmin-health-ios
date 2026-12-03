# HealthBridge（iOS 原生 App）

把 **Garmin 中国大陆区** 的设备数据补齐写进 Apple「健康」App —— 重点解决 **Garmin Connect 官方不写的数据**（HRV、心率明细、VO₂max、睡眠分期等）。

## 快速开始

1. 双击 `HealthBridge.xcodeproj` 用 Xcode 打开（需 Xcode 15+，iOS 17+）
2. 选中项目 → **Signing & Capabilities** → 选择你的 Team
3. 把 `PRODUCT_BUNDLE_IDENTIFIER` 改成你自己的（如 `com.xxx.garminhealth`），否则签名冲突
4. 添加能力：**+ Capability → HealthKit**、**+ Capability → Background Modes → Background fetch / Background processing**
5. 连接 iPhone 运行

首次运行时：
- 输入 Garmin 中国区账号（邮箱或手机号）
- 系统会弹出「健康」授权，选择要写入的项目
- 首页下拉刷新即开始同步

## 写入范围（每项可单独开关）

| 指标 | Garmin Connect 是否已写 | 默认 |
|---|---|---|
| **HRV (SDNN)** | ❌ 完全不写 | ✅ 开 |
| **心率明细** | ❌ | ✅ 开 |
| **VO₂max** | ❌ | ✅ 开 |
| **睡眠分期**（深/浅/REM/清醒） | ❌ | ✅ 开 |
| **步数 / 活动能量 / 静息能量 / 距离 / 爬楼** | ❌ | ✅ 开 |
| 静息心率 | ⚠️ 仅零星 | ✅ 开 |
| 呼吸率 / 血氧 | ✅ 已写 | ⬜ 关（可选覆盖） |

设置页里可以随时调整，Garmin 已经写入的默认关闭，避免健康 App 里出现重复数据。

## 技术要点

**认证链路（已实测通过）**

```
POST sso.garmin.cn/mobile/api/login
     ?clientId=GCM_IOS_DARK&service=https://mobile.integration.garmin.cn/gcm/ios
     body {username, password, rememberMe}
  → serviceTicketId

POST diauth.garmin.cn/di-oauth2-service/oauth/token
     Authorization: Basic base64("GARMIN_CONNECT_MOBILE_ANDROID_DI:")
     client_id=GARMIN_CONNECT_MOBILE_ANDROID_DI
     service_ticket=<ticket>
     grant_type=https://connectapi.garmin.com/di-oauth2-service/oauth/grant/service_ticket
     service_url=https://mobile.integration.garmin.cn/gcm/ios
  → access_token (JWT) + refresh_token
```

两个容易踩的坑：

1. **`grant_type` 必须写 `.com` 域名**。写成 `connectapi.garmin.cn/...` 会返回 `unsupported_grant_type`。
2. **`client_id` 只有 `GARMIN_CONNECT_MOBILE_ANDROID_DI` 在中国区有效**。`..._2025Q2`、`..._2024Q4` 都是 401。

调用 API 时必须带上：

```
Authorization: Bearer <access_token>
DI-Backend: connectapi.garmin.cn
```

旧方案 **OAuth1 已全面失效**（`oauth-service/oauth/exchange/user/2.0`、`preauthorized?ticket=` 均 401），不要再用。

**数据接口**

| 用途 | 路径 |
|---|---|
| 每日汇总（步数/心率/身体电量） | `/usersummary-service/usersummary/daily?calendarDate=` |
| 心率明细（2 分钟粒度） | `/wellness-service/wellness/dailyHeartRate?date=` |
| HRV（夜间逐 5 分钟 + 均值） | `/hrv-service/hrv/` |
| 睡眠（含 `sleepLevels` 分期） | `/wellness-service/wellness/dailySleepData?date=&nonSleepBufferMinutes=60` |
| 呼吸率 | `/wellness-service/wellness/daily/respiration/` |
| 血氧 | `/wellness-service/wellness/daily/spo2/` |
| VO₂max | `/metrics-service/metrics/maxmet/daily/{start}/{end}` |
| 活动列表 | `/activitylist-service/activities/search/activities?limit=&start=` |
| 设备 | `/device-service/deviceregistration/devices` |

**HealthKit 写入**

- 全部走 `HKQuantitySample` / `HKCategorySample`，写入前按「同类型 + 时间窗口 ±30s + 同值」查重
- 睡眠用 `HKCategoryValueSleepAnalysis`（iOS 16+ 三分期：`asleepCore / asleepDeep / asleepREM / awake`）
- 令牌存 Keychain（`kSecAttrAccessibleAfterFirstUnlock`），过期自动用 refresh_token 续期
- 后台用 `BGAppRefreshTask`，每天在你设定的时间唤醒

## 目录结构

```
HealthBridge/
├── HealthBridgeApp.swift          入口 + TabView
├── Info.plist                     HealthKit / 后台权限
├── Models/
│   ├── Models.swift               API 模型 + 每日聚合结构
│   └── AppStore.swift             状态、令牌、后台任务、偏好
├── Services/
│   ├── GarminClient.swift         DI 认证 + API 请求
│   ├── HealthKitService.swift     指标枚举、授权、写入与查重
│   └── SyncEngine.swift           拉取 → 整形 → 转 HealthKit 样本
└── Views/
    ├── Theme.swift                深色主题与通用组件
    ├── HealthView.swift           健康首页（卡片网格）
    ├── WorkoutView.swift          活动列表
    ├── DeviceView.swift           设备 + 写入开关
    └── MeView.swift               设置 + 登录
```

## 已知限制

- Garmin 若开启了两步验证（MFA），当前登录流程会失败，需先在官网关闭
- iOS 后台唤醒时间由系统调度，不保证准点；App 前台打开时一定会同步
- 心率明细写入量大（每天约 700 条），首次同步 30 天可能耗时 1–2 分钟，请耐心等待

## 免责声明

仅用于导出你自己的 Garmin 数据到 Apple 健康。接口为 Garmin App 内部使用，Garmin 随时可能调整，变更后需同步更新 `GarminClient.swift`。
