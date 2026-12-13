# EdgeCOS iOS 客户端 — 接力说明（给云端 AI）

> 本文件是「交接单」，用于把本项目移交给另一台机器 / 另一个 AI 继续开发。
> 密钥、测试账号等敏感信息**不在本文件里**，见 `HANDOFF_SECRETS.md`（已被 .gitignore 排除，不会进公开仓库）。

---

## 0. 一句话背景

把现有 Android 端 EdgeCOS 云盘（Kotlin + Compose，多模块）移植成一个 iOS App，复用同一套 KMP 数据层与 Compose Multiplatform UI 代码；
不是从零写原生 SwiftUI App，也不是把 Android 工程整体改造成 KMP。

---

## 1. 仓库与推送策略（重要）

| 用途 | 仓库 | remote 名 | 说明 |
|---|---|---|---|
| 主仓库（完整历史） | `https://github.com/libiao2333/edgecos_for_ios.git` | `github` | 私有。所有正常提交都推这里 |
| CI 仓库（脱敏快照） | `https://github.com/libiao2333/edgecos_for_ios_pub.git` | `public` | 公开。**只放孤儿提交快照**，靠它跑 GitHub Actions |
| 原 Android 仓库 | `https://cnb.cool/EdgeCOS/AndroidApp.git` | `origin` | 不要往这里推 iOS 相关改动 |

为什么要两个仓库：Actions 有免费额度，主仓库私有会烧分钟；公开仓库只保留「最新一份快照」，历史里不含任何测试账号 / 密码。

**同步到公开仓库的标准流程**（每轮改完都要做，否则 CI 跑的是旧代码）：

```bash
git checkout --orphan pub-syncN          # N 递增
git add -A
git rm -r --cached <需要排除的目录>       # 若有（如报告目录）
git commit -m "同步：<本次改动摘要>"
git push public pub-syncN:main --force
git checkout main
git branch -D pub-syncN
```

注意：
- 用**孤儿分支 + force push**，不要 merge 真实历史（否则历史里的敏感信息会被推上去）。
- 推前自检：`git grep -n -E "abc12345|github_pat_"`，必须无命中（文档里的示例 shareId 不算）。
- 本机（Windows）连 `github.com:443` 不稳定，失败时加 `-c http.proxy=http://127.0.0.1:35701`；云端 IDE 一般不需要代理。

---

## 2. 技术架构

- Kotlin `2.2.10` / AGP `9.1` / Gradle `9.3.1` / Compose Multiplatform `1.8.2`，JDK 21 构建。
- `gradle.properties` 里的 `org.gradle.java.home` 指向 Windows 本机 JBR，**CI 里必须先 `sed -i '' -e '/^org\.gradle\.java\.home=/d' gradle.properties` 删掉**，否则构建直接失败。
- 模块：

| 模块 | 角色 | iOS 相关 |
|---|---|---|
| `:composeApp` | 全部 UI + 业务状态（`AppStore`）+ `iosMain` 平台实现 | 目标：`jvm("desktop")`、`iosArm64`、`iosSimulatorArm64`；framework 名 `ComposeApp`，`isStatic = true` |
| `:shared` | Ktor 网络层（`KtorEdgeApi`）+ DTO + 错误模型 | 已加 `iosArm64/iosSimulatorArm64` + jvm |
| `:domain` | 领域模型 | 已加 jvm |
| `app` / `media` / `upload` / `design` | Android 原生模块 | **不要给它们加 iOS 目标**，CI 用 `--configure-on-demand` 绕开配置 |

- iOS 壳：`iosApp/`，用 **XcodeGen**（`iosApp/project.yml`）生成工程，不是手写的 `.xcodeproj`（工程目录在 .gitignore 里）。
  - `EdgeCOSApp.swift`（`@main` + `WindowGroup`）→ `ContentView.swift`（`UIViewControllerRepresentable`）→ `MainViewControllerKt.MainViewController()`。
  - bundle id `com.edgecos.mobileapp`，scheme `EdgeCOS`，deployment target iOS 16.0，仅竖屏。
  - framework 搜索路径按 SDK 分：模拟器走 `iosSimulatorArm64/debugFramework`，真机 Debug 走 `iosArm64/debugFramework`，Release 走 `releaseFramework`；`OTHER_LDFLAGS` 加 `-framework ComposeApp`。
- 后端地址固定在 `KtorEdgeApi`：`https://user.edgecos.com/api/`（未登录也能打开首页，只是空态）。

---

## 3. 硬性要求（用户反复强调，必须遵守）

1. **启动即首页**，不是登录页。未登录时首页是空态；点「文件 / 传输 / 我的」弹登录引导。登录是独立页面，可返回。
2. **页面数量与功能对齐 Android 端**，UI 体系也对齐 Android，不要自创 iOS 风格页面。
3. **禁止任何多余的脚注 / 说明小字 / 版本号 / 服务地址**。用户原话：「我三番五次强调铲除掉这些恶心的小字」。Android 端没有的说明文案一律不要。
4. 底部 TabBar **必须浮动**（overlay 在内容之上，不占布局高度），内容区自己 padding 让位。
5. 文件图标用 **Apple SF Symbols**（`UIImage.systemImageNamed` → PNG → Skia → Compose ImageBitmap），不要用 Material 图标当主图标（找不到对应时才是回退方案）。
6. **不许把测试账号 / 密码写进代码**（曾经写过 `libiao/abc12345` 被批评）。也不许保留任何「开发者测试模式」「解锁密码」逻辑，已整体删除过，不许加回来。
7. 深色模式按 iOS 系统色：背景 `#000000`、卡片 `#1C1C1E`、次级面 `#2C2C2E`、描边 `#48484A/#38383A`、次级文字用 secondaryLabel。
8. 液态玻璃（Liquid Glass）与原生化悬浮 TabBar：**用户明确说「先不管」**，等真机跑通再说，不要擅自开工。
9. 桌面窗口（`jvm("desktop")`）只是开发期预览，**不能当像素级验收手段**（Windows 高 DPI 下 Compose 密度与 AWT 窗口缩放不同步，TabBar 会被画到窗口外）。

---

## 4. 当前进度

### 已完成
- `composeApp` 全部页面从 Android 端对齐移植（Compose Multiplatform 共享一套代码）。
- 页面清单（`Screens.kt`）：`MainScreen`（4 个 Tab：文件 / 传输 / 我的 / ？按 Android 实现）、`LoginScreen`、`RegisterScreen`、`PlanScreen`（套餐）、`WalletScreen`（钱包）、`OrdersScreen`（订单）、`AnnouncementsScreen`（公告）、`WorkOrderScreen`（工单，含提交弹窗）、`ShareManagementScreen`（分享管理）、`SettingsScreen`、`AboutScreen`、`OpenSourceScreen`、`LegalScreen`（隐私/条款）、`PreviewScreen`（文件预览），另有文件详情弹窗（分享 / 直链 / 下载 / 删除）。
- 登录态、``ApiHolder``、`AppStore`（含 `transferTasks` / `TransferDirection` / `TransferStatus` / `describeError` / `randomRequestId`）。
- 上传全链路：iOS 用 `UIDocumentPickerViewController` 选文件（`Platform.ios.kt`），SHA-256 为纯 Kotlin 实现（已用空串 / `abc` / 1000 字节对照验证）。
- 下载全链路：`KtorEdgeApi.downloadTo()` 流式读取（64KB 分块）→ `DownloadSink`（iOS 用 **POSIX `fopen/fwrite/fclose`** 写 Documents，桌面写 `~/Downloads`）→ 完成后 `shareLocalFile()` 弹 `UIActivityViewController`。
  - 注意：`NSFileHandle.fileHandleForWritingAtPath` / `NSData.create(bytes:length:)` 在 Kotlin/Native 侧**映射不到**（会报 Unresolved reference），已改 POSIX，别再改回去。
- `Info.plist` 关键键：`CADisableMinimumFrameDurationOnPhone=true`（**不加会启动闪退**）、`ITSAppUsesNonExemptEncryption=false`、`CFBundleShortVersionString=$(MARKETING_VERSION)`、`CFBundleVersion=$(CURRENT_PROJECT_VERSION)`、`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`（下载文件可在「文件」App 看到）。
- CI（`.github/workflows/build.yml`）两个 job，均 `macos-latest`：
  1. `iOS Simulator Build`：链接 `iosSimulatorArm64` → xcodegen → `xcodebuild -sdk iphonesimulator` → 打包 `.app` → 启动模拟器截图 → 上传 artifact `EdgeCOS-screenshot` / `EdgeCOS-simulator`。
  2. `iOS Device Unsigned IPA`：链接 `iosArm64` → xcodegen → `xcodebuild -sdk iphoneos -destination 'generic/platform=iOS'`，带 `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM=""` → 打包 `Payload/EdgeCOS.app` → zip 改名 `EdgeCOS-unsigned.ipa` → artifact `EdgeCOS-ipa`。

### 最近一次 CI 状态（截至交接时）
- 快照提交 `b75df68`，run id `49052585922`。
- 上一次 `df51cad` 是**编译失败**，报错全在 `DownloadSink.ios.kt`（NSFileHandle / NSData 未解析），已改成 POSIX 修复。
- `b75df68` 这轮：两个 job 的 **Link ComposeApp framework 均已通过**（说明编译问题已解决），模拟器 job 进入截图步骤、IPA job 进入真机 build 步骤，**最终结论需接班者自行确认**。

---

## 5. 验证手段（务必按成本排序）

| 手段 | 命令 | 适用 |
|---|---|---|
| 桌面编译 | `./gradlew :composeApp:compileKotlinDesktop` | 改 commonMain 代码后快速查错（最便宜） |
| Android 回归 | `./gradlew :app:assembleDebug --no-parallel` | 确认没破坏 Android 端 |
| iOS 编译/链接 | `./gradlew :composeApp:linkDebugFrameworkIosArm64 --configure-on-demand` | **只能在 macOS 跑**；Windows / Linux 无法编译 iOS 目标 |
| 完整 iOS 构建 | 走 CI（见第 1 节同步流程） | 唯一可靠验收路径 |

也就是说：云端 Linux IDE 能改代码、能跑 Android/桌面编译，但**iOS 构建只能靠 macOS CI**。
查 CI 状态需要 token（见 `HANDOFF_SECRETS.md`），示例：

```bash
curl -s -H "Authorization: Bearer $GITHUB_TOKEN" \
  "https://api.github.com/repos/libiao2333/edgecos_for_ios_pub/actions/runs?per_page=1"
# 看某个 run 的 job / step：
curl -s -H "Authorization: Bearer $GITHUB_TOKEN" \
  "https://api.github.com/repos/libiao2333/edgecos_for_ios_pub/actions/runs/<RUN_ID>/jobs"
# 拉日志（无 token 会 403）：
curl -sL -H "Authorization: Bearer $GITHUB_TOKEN" -o job.log \
  "https://api.github.com/repos/libiao2333/edgecos_for_ios_pub/actions/jobs/<JOB_ID>/logs"
```

CI 权限注意：公开仓库的 Actions 设置必须是 "Allow all actions and reusable workflows"，否则第三方 action 会被拒绝。

---

## 6. 待办（按优先级）

1. **拿到 IPA 并真机装上**：CI artifact `EdgeCOS-ipa` → 本地 **Sideloadly** + 免费 Apple ID 重签 → 装 iPhone（7 天有效，最多 3 个自签 App，到期重签）。
   - 免费账号**不可能**在 CI 内签名：需要交互式登录 + 两步验证、设备 UDID 注册、证书 7 天过期、无 App Store Connect API Key。
2. 真机跑通后逐页对照 Android 端做视觉/交互差修补。
3. 液态玻璃 / iOS 26+ 原生悬浮 TabBar（**用户已明确暂缓**，需重新确认再动）。
4. 已知缺陷（未修）：
   - iPad 上 `UIActivityViewController` 缺 popover 锚点会崩（iPhone 无影响）。
   - 同名文件下载会覆盖（未做去重）。
   - 无后台下载（App 切后台会中断）。
   - 分享访问页 `share_access/{shareId}` 依赖 Universal Links，尚未实现。
   - 缺：OAuth / Passkey 登录、文件搜索 / 排序 / 多选 / 回收站、离线缓存、崩溃兜底、自动更新。
5. 完成度参考：核心可用约 80%，相对 Android 端的完整度约 65%。

---

## 7. 关键文件索引

| 路径 | 说明 |
|---|---|
| `.github/workflows/build.yml` | CI：模拟器构建 + 未签名 IPA |
| `iosApp/project.yml` | XcodeGen 工程定义（framework 路径、签名、版本号变量） |
| `iosApp/Sources/Info.plist` | 权限 / 启动崩溃关键键 / 文件共享 |
| `iosApp/Sources/EdgeCOSApp.swift`、`ContentView.swift` | SwiftUI 壳 |
| `composeApp/build.gradle.kts` | KMP 目标（desktop / iosArm64 / iosSimulatorArm64）与 framework 配置 |
| `composeApp/src/commonMain/.../App.kt` | `AppStore` 全部业务状态、登录、上传、下载 |
| `composeApp/src/commonMain/.../Screens.kt` | 所有页面与文件详情弹窗 |
| `composeApp/src/commonMain/.../Ui.kt` | 主题（含深色）、`GlassTabBar`、`FileBadge`、`formatApiTime`、SF Symbols 加载声明 |
| `composeApp/src/commonMain/.../DownloadSink.kt` | 下载落盘 `expect` 声明 |
| `composeApp/src/iosMain/.../DownloadSink.ios.kt` | iOS 落盘（POSIX）+ 系统分享 |
| `composeApp/src/iosMain/.../Platform.ios.kt` | 文件选择器、打开外部链接、SF Symbols 渲染 |
| `composeApp/src/desktopMain/.../DownloadSink.desktop.kt` | 桌面落盘 |
| `shared/src/commonMain/.../KtorEdgeApi.kt` | 网络层，含 `downloadTo()` 流式下载 |
| `API_REFERENCE.md` | 后端接口参考 |

---

## 8. 交接检查清单

- [ ] `git checkout main`，确认工作区干净、HEAD 是最后一条提交
- [ ] 从 `HANDOFF_SECRETS.md` 取 GitHub token（并确认其在 Actions 上有 Read 权限）
- [ ] `./gradlew :composeApp:compileKotlinDesktop` 通过
- [ ] 改完代码后按第 1 节流程同步到 `public` 仓库，等 CI 绿
- [ ] 确认 artifact `EdgeCOS-ipa` 可下载，再交给人去 Sideloadly 签名
