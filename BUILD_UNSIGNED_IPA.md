# 用 GitHub Actions 出未签名 IPA（无需电脑、无需证书）

## 一次性准备

1. 手机上打开 [github.com/new](https://github.com/new)，建一个 **Private** 仓库，名字随意
2. 无需配置任何 Secrets —— workflow 已关闭代码签名

## 推代码

把本工程整个目录推上去（`.github/workflows/build.yml` 必须在仓库根目录）。

我也可以直接帮你推，需要你给一个 GitHub token（勾 `repo` 权限）。

## 构建

仓库 → **Actions** → 左侧 **Build IPA** → **Run workflow** → Run

约 5–10 分钟，完成后：

- 进入这次运行 → 页面底部 **Artifacts**
- 下载 `GarminHealth-unsigned-<N>` → 解压得到 `GarminHealth-unsigned.ipa`

构建失败的话，下载 `build-log-<N>` 看 `error:` 行。

## 安装（需要自签）

未签名 IPA 不能直接装，二选一：

### SideStore（推荐，全程在手机上）
1. App Store 装 **SideStore**
2. 用 Apple ID 登录（免费账号即可）
3. 导入 IPA → 安装
4. 免费账号 7 天过期，SideStore 会通过设备端 VPN 自动续签

### AltStore
同样流程；但首次配对需要一次电脑（AltServer）。

### Sideloadly（需电脑）
拖入 IPA → 输入 Apple ID → Start。

## 安装后需要信任

设置 → 通用 → **VPN与设备管理** → 开发者 App → 信任

## 关于 HealthKit

未签名包用个人 Apple ID 重签**仍然能用 HealthKit**，但需要注意：

- 免费账号签名会在 7 天后失效，失效期间健康数据不再写入
- 重签后**授权会失效**，需要重新在「健康」App 里允许
- 写入的数据不会因为签名过期而丢失

## 常见编译错误

| 报错 | 原因 |
|---|---|
| `No such module 'WidgetKit'` | 未链接 SDK；确认 `-sdk iphoneos` 且 Xcode 版本 ≥ 15 |
| `Signing for "GarminHealth" requires a development team` | 说明 `CODE_SIGNING_ALLOWED=NO` 没生效，检查工作流是否被改动 |
| `error: Unable to find a destination` | scheme 名与 target 不一致，确认 scheme 是 `GarminHealth` |
| `Command PhaseScriptExecution failed` | 通常是 Assets 编译失败，看日志里 `actool` 那一段 |

## 备注

- 未签名 IPA 删掉了 `_CodeSignature`，部分 iOS 版本要求重签后才能安装，这是正常的
- 产物保留 30 天，过期后重新 Run 一次即可
