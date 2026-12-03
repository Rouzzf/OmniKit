<div align="center">

<img src="docs/images/onboarding-dark.png" width="660" alt="OmniKit 欢迎向导与角色预设" />

# OmniKit

**纯原生 SwiftUI + AppKit 打造的 macOS 全能效率工具箱 · 零第三方依赖**

[![CI](https://github.com/Rouzzf/OmniKit/actions/workflows/ci.yml/badge.svg)](https://github.com/Rouzzf/OmniKit/actions/workflows/ci.yml)
![macOS](https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon%20%26%20Intel)-blue)
![Swift](https://img.shields.io/badge/Swift-5.10-orange)
![Dependencies](https://img.shields.io/badge/Dependencies-0%20外部依赖-brightgreen)
![License](https://img.shields.io/badge/License-MIT-green)

[English](README.md) | **简体中文**

</div>

---

**OmniKit** 将 **56 项原生 macOS 高频能力**融为一体：融合了硬件状态栏遥测、智能命令面板、截图标注贴图 OCR、流式 MP4/GIF 录屏、极简农历/会议日历、HTTP 抓包调试、SSH 内网穿透、PDF/图片/批量改名与 20 款开发微工具。支持 **4 大场景角色预设**与 **中/英实时双语切换**，无论是普通日常办公、全栈研发、UI 设计还是运维测试，都能即装即用、常驻省电。

## 实机预览

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/palette-dark.png" alt="智能命令面板" /><br />
      <b>智能命令面板（<code>⌥Space</code>）</b><br />
      常用记忆排序（Frecency）、剪贴板意图识别与右侧实时高亮预览
    </td>
    <td align="center" width="50%">
      <img src="docs/images/popover-dark.png" alt="菜单栏快览托盘" /><br />
      <b>菜单栏高密度快览弹窗</b><br />
      双行遥测、内外网双 IP、自定义 8 宫格快捷入口与 Top 进程排查
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/hub-dark.png" alt="全部 56 项工具中心" /><br />
      <b>全部工具中心（56 项原生能力）</b><br />
      支持中文全拼/首字母拼音筛选、常用置顶与「仅已启用」降噪视图
    </td>
    <td align="center" width="50%">
      <img src="docs/images/monitor-dark.png" alt="系统全维监控" /><br />
      <b>系统监控 & 进程全维洞察</b><br />
      CPU、Apple Silicon GPU、内存分段、磁盘 I/O 与电池健康功耗监控
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/calendar-dark.png" alt="极简农历与会议提醒" /><br />
      <b>极简日历 & 一键入会（<code>⌥⌘C</code>）</b><br />
      6×7 周数月历、农历传统节日、EventKit 同步与腾讯/飞书/Zoom/Meet 直连
    </td>
    <td align="center" width="50%">
      <img src="docs/images/recorder-dark.png" alt="流式屏幕录制" /><br />
      <b>流式区域录屏转 MP4 / GIF（<code>⇧⌘G</code>）</b><br />
      支持 H.264 内录系统声音 + macOS 15+ 麦克风人声、3 秒倒计时与按键回显
    </td>
  </tr>
</table>

<details>
<summary>查看亮色模式设置页与角色预设截图</summary>
<br />
<p align="center">
  <img src="docs/images/settings-light.png" width="760" alt="OmniKit 设置与场景角色预设" />
</p>
</details>

---

## 千人千面：4 大场景角色预设

首次启动引导（或随时在「**设置 → 模块开关**」）中一键切换最适合你的模式，停用的模块将自动释放后台采样并从右键菜单降噪隐藏：

| 预设模式 | 适用人群 | 默认开启核心能力 |
| :--- | :--- | :--- |
| **日常精简** | 普通办公、学生、极轻低耗党 | 系统监控、截图 OCR、划词翻译、剪贴板历史、窗口分屏、防休眠、灵感便签、番茄专注、缓存清理、软件彻底卸载、PDF 工具、扫码快传、极简日历、磁盘透视 |
| **全栈开发** | 前后端、DevOps、测试工程师 | 简易抓包、API 调试器、端口进程管理、本地服务（Brew/Docker）、Hosts 切换、SSH 隧道/Cloudflare、代码片段、访达右键助手、应用更新、20 款开发微工具 |
| **设计视觉** | UI/UX 设计师、教程录制、运营 | 截图贴图标注、流式 MP4/GIF 录屏、按键回显 HUD、取色器 + WCAG 色阶、屏幕像素标尺、批量压图转格式、PDF 工具、批量重命名、文件中转站 |
| **全能旗舰** | 重度极客与多面手用户 | 全部 **33 项核心模块** + **20 款开发微工具** + 像素标尺 / 窗口切换器 / 快捷键速查（共 **56 项**） |

---

## 完整能力矩阵（56 项原生工具）

<details open>
<summary><b>展开查看全部模块说明</b></summary>

### 系统监控、网络与维护
- **系统全维监控**：机型/芯片/P-E 核心数、CPU 负载、平滑 Apple Silicon GPU 利用率、内存组成、磁盘 I/O MB/s 与 IOPS 曲线、电池健康/循环/功率及可排序进程详情穿透。
- **流量监控 & 网络诊断（`⇧⌘N`）**：出口/直连双 IP 归属地与延迟、网卡实时上下行趋势、进程带宽排行、TCP 活动连接（含代理/TUN 路由标识）、TCP Ping 与 DNS 解析。
- **菜单栏图标折叠收纳（Ice / Hidden Bar 风格）**：可持久化的 `< |` 分隔折叠收纳与定时自动重新隐藏。
- **系统缓存清理 & 软件彻底卸载**：扫描并安全移至废纸篓的 Xcode/Homebrew/npm/SwiftPM 缓存与 `~/Library` 残留容器/孤儿文件清理。
- **应用与 Brew 更新 / USB-C 线缆功率检测 / 隐私卫士 / 防休眠咖啡**：Homebrew & Sparkle 更新检查、USB/雷电协商速率（480M/5G/10G/40G）与 PD 功率检测、麦克风/摄像头调用监控与防休眠倒计时。

### 视觉截图与录屏
- **截图贴图标注 & OCR（`⇧⌘A` / `⇧⌘O`）**：自动窗口高亮识别、像素放大镜（按 `C` 直接取色）、8 种矢量与像素马赛克标注、滚轮缩放桌面置顶贴图、Apple Vision 离线中英文 OCR。
- **流式屏幕录制（`⇧⌘G`）**：支持 3-2-1 倒计时、边录边写磁盘的 H.264 MP4（内录系统声 + macOS 15+ 麦克风人声）、有界内存 GIF 动图、KeyCastr 按键回显、顶部悬浮停止条与右下角缩略图导出卡片。
- **屏幕取色器（`⇧⌘P`） & 像素标尺（`⌥L`）**：HEX/RGB/HSL/SwiftUI 复制、WCAG 对比度检测与全屏十字标尺测量。

### 高效办公与日历议程
- **智能命令面板（`⌥Space`）**：Frecency 常用记忆加权、剪贴板意图自动识别（JSON/时间戳/`0x`/JWT/Cron/Base64/算式）并右侧实时高亮预览、支持应用启动、Spotlight 文件/路径搜索（`~/` 与 `f `）、`:3000` 查杀端口与自定义 Shell/Python 脚本触发。
- **极简日历 & 一键入会（`⌥⌘C`）**：带周数与 **原生中国农历/传统节日** 的 6×7 月视图，同步 `EventKit` 日程并在会前 3 分钟弹出桌面入会卡片（支持 Zoom / Google Meet / Teams / 腾讯会议 / 飞书会议 / 钉钉 / Webex），可选状态栏会议倒计时胶囊。
- **划词/悬停翻译（`⌥D` / `⌥S`）**：划词气泡、Option 悬停取词、系统词典离线释义与截图一步直译。
- **剪贴板历史（`⇧⌘V`）、窗口管理（`⌃⌥方向键` / AltTab 切换器 `⌥W` / 当前 App 快捷键速查 `⌥/`）**：隐私应用黑名单过滤、图片缩略图、桌面工作区恢复与全局单条快捷键禁用保护。
- **番茄专注（`⌥F`）、悬浮便签（`⌥N`）与输入外设增强**：按 App 自动切输入法、外接鼠标独立滚轮方向与带中文输入法边界保护的全局缩写文本扩展。

### 研发调试与文件工作流
- **简易抓包（`⇧⌘X`） & API 请求调试器**：本地 `127.0.0.1:8888` 代理（异常强退后下次启动自动恢复并清理残留系统代理防断网）、JSON 美化、请求重放与 cURL 导入导出。
- **端口进程、Hosts 分组切换、本地服务管理（Brew/Docker）、内网穿透 SSH/Cloudflare（`⇧⌘T`）**。
- **20 款独立开发微工具**：JSON 格式化、JSONPath、JSON↔YAML↔Properties 互转、JWT 解码、Hash/文件校验、UUID/NanoID/强密码、Unix 权限、时间戳、Cron 解析、进制转换、CIDR 子网计算、SQL 格式化、正则测试、文本 Diff、编码转换、二维码生成与离线解码、Tailwind 色阶实验室、测试假数据、SSL/PEM 证书检查、文本命名风格统计。
- **文件百宝箱**：拖拽中转站（`⇧⌘D` 晃动呼出）、批量图片压缩转换、原生 PDF 合并拆分互转、正反防冲突批量重命名、访达右键超级菜单（`⌥R`）、局域网扫码快传与磁盘空间透视（Disk Lens）。

</details>

---

## 隐私、权限与 7×24 低功耗设计

- **100% 本地优先・零埋点**：无账号登录、无第三方统计或遥测上报；密码管理器等敏感应用默认列入剪贴板隐私过滤黑名单。
- **按需授权原则**：仅在你使用截图录屏（屏幕录制）、窗口分屏与缩写展开（辅助功能）、极简日历（系统日历）或麦克风解说（麦克风）时按需申请对应权限，可在「设置 → 系统权限」随时体检。
- **熄屏休眠零打扰 + 单实例防护**：显示器休眠或合盖时自动暂停硬件采样、流量、剪贴板、隐私守卫及日历轮询，唤醒即刻恢复；防止重复打开产生双状态栏图标。
- **Schema v2 完整备份与目录同步**：支持导出包含快捷键（含单条禁用开关）、文本缩写规则、Hosts、代码片段、便签与访达右键配置的 JSON 备份，并支持一键同步至 iCloud Drive 或本地任意文件夹实现多台 Mac 同步。

---

## 安装指南

### 方式一：直接下载 DMG 安装（推荐，macOS 14.0+）

1. 前往 [GitHub Releases](https://github.com/Rouzzf/OmniKit/releases) 下载最新 `OmniKit-v*-universal.dmg`（同时支持 Apple Silicon 与 Intel 芯片）。
2. 双击打开 DMG，将 **OmniKit.app** 拖入 **Applications（应用程序）** 文件夹。
3. **首次打开重要提示（Gatekeeper）**：开源构建当前采用本地 Ad-hoc 签名（暂未购买付费 Apple Developer 公证证书），首次打开如提示“无法验证开发者 / 已损坏”，请将应用拖入「应用程序」后在终端执行一次：

```bash
xattr -cr /Applications/OmniKit.app
open /Applications/OmniKit.app
```

> **提示**：由于开源本地编译为临时签名，更新重装后若系统提示重新授予屏幕录制或辅助功能权限属于 macOS 正常安全机制。

### 方式二：源码本地编译

环境要求：**macOS 14.0+** 与 **Xcode / Swift 5.10+ Command Line Tools**：

```bash
git clone https://github.com/Rouzzf/OmniKit.git
cd OmniKit

# 运行全量单元测试
swift test

# 编译 Release 版本 .app（如需兼容 Intel+ARM 可追加 --universal）
bash scripts/build_app.sh

# 可选：在 build/ 下生成可分发 .dmg 安装包与 SHA-256 校验码
bash scripts/build_dmg.sh --skip-build

# 启动应用
open build/OmniKit.app
```

---

## 项目架构

```text
OmniKit/
├── Package.swift                 # 零第三方 SwiftPM 依赖
├── Sources/
│   ├── OmniKitCore/              # 纯无头核心引擎、解析器与模型（100% 可单元测试）
│   │   ├── Engines/              # 遥测、农历/日历、双语 L10n、Frecency、抓包、备份 v2、更新检查…
│   │   └── Models/               # AppMetadata、ModuleID、RolePresets、配置结构
│   └── OmniKit/                  # macOS SwiftUI + AppKit 交互应用层
│       ├── App/                  # AppDelegate（单实例）、AppState（休眠管理）、快捷键、菜单栏
│       ├── Services/             # 流式录屏、会前提醒、剪贴板、抓包、隧道、隐私守卫…
│       └── UI/                   # 托盘弹窗、命令面板、引导向导、极简日历及 56 项工具视图
├── Tests/OmniKitTests/           # OmniKitCore 单元测试套件
└── scripts/                      # build_app.sh (--universal)、build_dmg.sh、图标生成脚本
```

---

## Roadmap

- [x] **v1.0.0**：56 项纯原生能力、4 套角色预设、实时中英双语切换、Frecency 命令记忆、流式内录 MP4/GIF 录屏、农历与一键入会日历、休眠低功耗防护、Schema v2 备份与 iCloud 目录同步、GitHub CI 与 Universal `.dmg` 自动发版。
- [ ] **v1.1.0**：
  - [ ] Homebrew Cask 一键安装（`brew install --cask omnikit`）
  - [ ] 引入签名证书与 Apple 公证流程（版本升级免重授系统权限）
  - [ ] 开发者子工具内部文案全量英文精细化覆盖
  - [ ] 命令面板自定义扩展插件清单规范

---

## 参与贡献与开源协议

欢迎提交 Issue、Feature Request 或 Pull Request！详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [SECURITY.md](SECURITY.md)。

本项目基于 [MIT License](LICENSE) 协议开源。
