# 本机额度面板（macOS 原生桌面小组件）

一个纯原生 **SwiftUI + WidgetKit** 构建的 macOS 桌面小组件与菜单栏工具，采用类似系统电池小组件的同心双环仪表盘设计，实时查看多家 AI 订阅限额、各周期重置时间及 API 剩余余额。

## 支持监控的服务

### 1. 订阅限额（同心双环仪表盘）
- **Antigravity**：Gemini 编程额度（5 小时 + 每周）与 Claude/GPT 编程额度（通过本机已签名的官方 `agy` CLI 读取）
- **Codex**：ChatGPT / Codex 客户端限额（通过本机已签名的官方 `codex app-server` 读取）
- **Gemini 网页版**：`gemini.google.com/usage` 的 5 小时与每周对话限额（通过配套 Chrome 扩展读取）
- **MiniMax**：`platform.minimax.cn/console/usage` 订阅配额（`5h 限额`、`周限额/无限制`、本机时间重置换算）与 **积分余额**（通过配套 Chrome 扩展读取）

### 2. API 剩余余额（底部紧凑余额栏）
- **DeepSeek API**：调用官方 `GET https://api.deepseek.com/user/balance`（不消耗 token，API Key 仅保存在本机 macOS 钥匙串）
- **OpenAI API**：通过配套 Chrome 扩展读取官方 `platform.openai.com/settings/organization/billing/overview` 的 `API credit balance`

### 小组件形态
- **AI 额度仪表盘（小 / 中 / 大）**：
  - **中号（推荐）**：4 个同心双环横排（分别标注 5h 与周限额重置时间）+ 底部 DeepSeek / OpenAI API 余额栏
  - **大号**：顶部 Antigravity 双环 Hero 卡（Gemini + Claude/GPT）+ 下方服务卡片网格 + 底部 API 余额栏
  - **小号**：2×2 四环紧凑总览
- **Gemini 双额度（小号）**：并排对比 Antigravity 编程额度与 Gemini 网页版对话额度

### 3. 菜单栏实时监控、提醒与 7 天趋势
- **菜单栏实时角标**：可选在菜单栏图标旁显示所有启用服务中的**最低剩余百分比**与绿/黄/红预警色点，悬停 Tooltip 查看全部概要
- **低额度 & 限额重置通知**：剩余额度低于自定义阈值（10%～25%）、API 余额偏低，或限额重置恢复满额时发送 macOS 系统通知（按周期去重，不刷屏）
- **数据源开关与 CLI 防打扰**：设置页支持单独开关显示的服务（桌面小组件同步生效）；本地 CLI 未登录或授权超时时自动暂停后台轮询，避免反复弹出登录框
- **7 天消耗趋势小折线**：自动按节流策略在本地记录近 7 天额度采样（`history.jsonl`，权限 `0600`），点击菜单栏面板顶部折线图标即可查看趋势曲线

---

## 架构与隐私说明

```
┌──────────────────────────────┐     ┌──────────────────────────────┐
│  本机官方 CLI / DeepSeek API  │     │     Chrome 扩展 (MV3)        │
│  agy · codex · /user/balance │     │  仅限 3 个官方用量/账单页面    │
└──────────────┬───────────────┘     └──────────────┬───────────────┘
               │ 每 5 分钟 / 唤醒刷新                 │ Native Messaging
               ▼                                    ▼
┌──────────────────────────────┐     ┌──────────────────────────────┐
│   菜单栏宿主 App（无沙盒）     │◄────│     LocalQuotaBridge         │
│   Keychain 存 DeepSeek Key   │ 通知 │   严格白名单校验后落盘 JSON    │
└──────────────┬───────────────┘     └──────────────────────────────┘
               │ 写入 ~/Library/Application Support/Local Quota Panel/Readings/
               │ 触发 WidgetCenter.shared.reloadAllTimelines()
               ▼
┌──────────────────────────────┐
│  LocalQuotaWidget.appex      │  (App Sandbox + 只读目录例外)
│  macOS 原生桌面小组件         │
└──────────────────────────────┘
```

- **零第三方服务器**：所有数据仅保存在你本机 `~/Library/Application Support/Local Quota Panel/Readings/`（目录权限 `0700`，文件权限 `0600`）。
- **凭据安全**：
  - DeepSeek API Key 使用 macOS `Security.framework` 写入系统钥匙串，**绝不落盘明文**；
  - Codex / Antigravity 直接通过 `codesign` 验签后的官方客户端读取，不读取浏览器 Cookie 数据库；
  - Chrome 扩展仅申请 `gemini.google.com/usage`、`platform.minimax.cn/console/usage` 和 `platform.openai.com/settings/organization/billing` 三个精确路径权限，Native Messaging 接收端仅接受合法数值与时间字段。
- **仓库卫生**：`交付/`、`*.p12`、`*.cer`、`xcuserdata/` 均已列入 `.gitignore`，源码中不包含任何个人证书、API Key 或账单快照。

---

## 新 Mac（如 Mac mini）部署指南

### 环境要求
- macOS 14.0（Sonoma）及以上（已验证 macOS 14 / 15 / 26 / 27，Apple Silicon 与 Intel 均适用）
- Xcode 或 Command Line Tools（已兼容仅安装 Command Line Tools 的 macOS 14–27+；**桌面小组件需要免费 Apple ID 生成一张本机 `Apple Development` 证书**）
- Python 3（macOS 自带 `/usr/bin/python3`）
- Google Chrome（用于 Gemini 网页版、MiniMax 与 OpenAI Billing 同步）

### 第 1 步：克隆仓库
```bash
git clone https://github.com/Hxitech/mac-ai-quota-widget.git
cd mac-ai-quota-widget
```

### 第 2 步：准备免费 Apple Development 签名证书（仅需一次）
现代 macOS 的 `chronod` 守护进程通常会过滤掉纯临时签名（`-`）的第三方桌面小组件。使用**免费 Apple ID（Personal Team）**生成一张本机开发证书即可正常在「编辑小组件」中显示（无需 \$99 付费开发者账号）：

1. 打开 **Xcode** → 顶部菜单 **Xcode → Settings → Accounts**；
2. 点击左下角 **`+`** 登录你的 Apple ID，选中右侧 **Personal Team**；
3. 点击 **`Manage Certificates...`** → 左下角 **`+`** → 选择 **`Apple Development`** → 点 **`Done`**。

> **若遇到提示 `You already have a current Development certificate`（例如从另一台 Mac 同步部署到 Mac mini）：**
> 免费 Personal Team 同时只允许存在 1 张在线开发证书。二选一：
> - **方式 A（推荐，多台 Mac 共用同一张证书）**：在已有证书的那台 Mac 上，在 `Manage Certificates...` 里右键证书选择 **Export Certificate** 导出 `.p12`（设密码），拷贝到 Mac mini 双击导入登录钥匙串即可（导入后删掉 `.p12` 文件）；
> - **方式 B**：如果只需要在当前 Mac mini 使用，在 Xcode 吊销旧证书后重新创建即可。

> **如果 `security find-identity -v -p codesigning` 仍显示 `0 valid identities`（缺少 Apple WWDR G3 中间证书）：**
> 运行下方命令导入 Xcode 自带的官方 WWDR G3 中间证书即可立即生效：
> ```bash
> security add-certificates -k ~/Library/Keychains/login.keychain-db \
>   /Applications/Xcode.app/Contents/SharedFrameworks/DVTFoundation.framework/Versions/A/Resources/AppleWWDRCA-2030.cer
> ```

### 第 3 步：一键编译、签名并安装到 `/Applications`
```bash
/bin/bash Scripts/build.sh --install
open "/Applications/本机额度面板.app"
```

脚本会自动完成：
1. 编译主应用 `LocalQuotaPanel`、Chrome 桥接程序 `LocalQuotaBridge` 及 WidgetKit 扩展 `LocalQuotaWidget.appex`；
2. 生成应用图标、动态写入当前系统 SDK 版本；
3. 自动检测本机 `Apple Development` 证书签名（也可手动指定 `SIGN_IDENTITY="Apple Development: ..." /bin/bash Scripts/build.sh --install`）；
4. 复制安装到 `/Applications/本机额度面板.app`，向 LaunchServices 与 `pluginkit` 注册小组件，并自动注册 Chrome Native Messaging 桥接。

### 第 4 步：添加桌面小组件与开启自启
1. 在 macOS 桌面空白处 **右键 → 编辑小组件** → 搜索 **「本机额度面板」**（或 **「AI 额度」**）拖到桌面；
2. 点击屏幕顶部菜单栏里的仪表盘图标 → 右上角 **设置按钮**：
   - 打开 **「开机自动在菜单栏运行」**，确保重启 Mac 后桌面小组件持续自动更新；
   - 粘贴 **DeepSeek API Key** 点 **「保存」**，即可立即显示 DeepSeek 余额。

### 第 5 步：加载 Chrome 扩展（Gemini 网页版 / MiniMax / OpenAI Billing）
1. 在 Chrome 地址栏打开 `chrome://extensions`，打开右上角 **「开发者模式」**；
2. 点击 **「加载已解压的扩展程序」**，选择项目里的 `交付/浏览器扩展` 目录；
3. 依次打开你已登录的官方页面即可自动同步，也可点击 Chrome 工具栏里的「本机额度面板」扩展图标手动点击 **「立即同步」** 或勾选 **每 5 分钟后台自动同步**：
   - [Gemini 官方用量页](https://gemini.google.com/usage)
   - [MiniMax 用量页](https://platform.minimax.cn/console/usage)
   - [OpenAI Billing 概览页](https://platform.openai.com/settings/organization/billing/overview)

> 以后每次拉取最新代码并重跑 `/bin/bash Scripts/build.sh --install` 后，只需在 Chrome 的 `chrome://extensions` 里点一下本扩展卡片的 **刷新图标（↻）** 即可更新扩展。

---

## 本地测试

```bash
# 运行 Chrome 扩展解析器与后台同步器单元测试
node --test Extension/reader.test.js Extension/tracker.test.js

# 运行 Native Messaging 桥接安全与格式测试
arch=$(uname -m)
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -swift-version 5 -target "${arch}-apple-macosx14.0" -sdk "$sdk" -DPANEL_TESTS -parse-as-library \
  Sources/QuotaReading.swift Sources/Bridge.swift Scripts/CheckBridge.swift -o .build/check-bridge
.build/check-bridge
```

## 卸载移除
1. 点击菜单栏仪表盘图标 → 右上角电源按钮退出应用；
2. 在 Chrome `chrome://extensions` 中移除「本机额度面板」扩展；
3. 删除 `/Applications/本机额度面板.app`，按需清理：
   - `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.localquotapanel.bridge.json`
   - `~/Library/Application Support/Local Quota Panel/`
   - 钥匙串访问中 service 为 `local.quota.panel.apikeys` 的条目（如曾保存 DeepSeek API Key）。
