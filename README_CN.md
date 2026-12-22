<div align="center">

<img src="docs/images/onboarding-dark.png" width="660" alt="OmniKit 欢迎向导与角色预设" />

# OmniKit

**纯原生 SwiftUI + AppKit 打造的 macOS 全能效率工具箱 · 零第三方依赖**

[![Version](https://img.shields.io/github/v/release/Rouzzf/OmniKit?label=Version&color=purple)](https://github.com/Rouzzf/OmniKit/releases/latest)
[![Release](https://github.com/Rouzzf/OmniKit/actions/workflows/release.yml/badge.svg)](https://github.com/Rouzzf/OmniKit/actions/workflows/release.yml)
![macOS](https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon%20%26%20Intel)-blue)
![Swift](https://img.shields.io/badge/Swift-5.10-orange)
![i18n](https://img.shields.io/badge/i18n-6%20Languages-teal)
![Dependencies](https://img.shields.io/badge/Dependencies-0%20外部依赖-brightgreen)
![License](https://img.shields.io/badge/License-MIT-green)

[English](README.md) | **简体中文**

</div>

---

**OmniKit v3.0.0** 将 **57 项+ 原生 macOS 高频能力**融合成一套对标苹果生态质感的生产力套件：以纯原生低耗 Swift 单二进制为底座，提供 **OmniNotch 灵动岛中枢**、**App 内就地增强**、**ToolHandoffBus 跨工具总线**、**6 种主流语言实时热切换（简中 / 繁中 / 英语 / 日语 / 韩语 / 西班牙语）** 与 **全局统一 AI 智能引擎（Ollama 本地零密钥 / BYOK 云端密钥）**。支持 **4 大场景角色预设**，无需重启即可生效。

## v3.0.0 核心升级亮点

- **工作场景、事件自动化、全局文本展开与 `omnikit://` 快捷指令**：新增多事件自动化规则（显示器/电源/低电量/挂载磁盘/应用激活/定时）与休眠恢复防护、统一全局文本片段展开（支持 `{{date}}`/`{{time}}`/`{{uuid}}`/`{{clipboard}}`/`{{cursor}}`）、`omnikit://` URL Scheme 联动快捷指令、菜单栏分隔符样式与右键场景菜单，以及 `AppState` 模块化拆分。
- **运镜美化录屏、无损截图历史、幽灵穿透贴图与 AI 内联 Diff**：支持点击自动缩放与渐变背景 MP4 导出、最多 20 张无损 PNG 异步缩略图历史、带恢复浮条与水平翻转的鼠标穿透贴图，以及 `AIQuickHUD` 红绿行内 Diff 对比与一键替换原文。
- **生态治理与全面安全/交互审查加固**：新增零子进程 Git 活跃度与僵尸项目清理（兼容 worktree/submodule/monorepo）、内置可审查社区扩展目录、纯文件系统项目命令发现（`proj:`），完成全面 P0/P1 安全、并发、生命周期与 Apple HIG 审查修复，通过 **3,482** 条 6 语种严格校验与 **215** 项单元测试。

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
      <img src="docs/images/hub-dark.png" alt="全部 57 项工具中心" /><br />
      <b>全部工具中心（57 项原生能力）</b><br />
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
      <b>流式区域录屏转 MP4 / GIF（<code>⌃⇧R</code>）</b><br />
      最高 60fps H.264 内录系统声 + macOS 15+ 麦克风、可视进度条裁剪与 VFR GIF
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/ai-assistant-dark.png" alt="AI 智能工作台 2.0" /><br />
      <b>AI 智能工作台 2.0（<code>⌃⇧I</code> &amp; <code>⌥Space</code> 内联流式）</b><br />
      多轮追问、Markdown 代码块一键复制、截图 OCR / 识图、Keychain 密钥保护与 Ollama 本地推理
    </td>
    <td align="center" width="50%">
      <img src="docs/images/multilang-ja-dark.png" alt="6 种主流语言实时热切换" /><br />
      <b>6 大主流语言免重启热切换（简 / 繁 / 英 / 日 / 韩 / 西）</b><br />
      原生 `.lproj` 资源包全覆盖 57 项工具界面，支持实时无感切换语种
    </td>
  </tr>
</table>

<details>
<summary>展开查看 30 秒 AI 引导配置、AI 服务设置与亮色模式截图</summary>
<br />
<p align="center">
  <img src="docs/images/ai-setup-dark.png" width="760" alt="OmniKit 30 秒引导配置 AI 智能助手" /><br /><br />
  <img src="docs/images/settings-ai-dark.png" width="760" alt="OmniKit 全局统一 AI 服务配置中心" /><br /><br />
  <img src="docs/images/settings-light.png" width="760" alt="OmniKit 亮色设置与场景角色预设" />
</p>
</details>

---

## 千人千面：4 大场景角色预设

首次启动引导（或随时在「**设置 → 模块开关**」）中一键切换最适合你的模式，停用的模块将自动释放后台采样并从右键菜单降噪隐藏：

| 预设模式 | 适用人群 | 默认开启核心能力 |
| :--- | :--- | :--- |
| **日常精简（15 项模块）** | 普通办公、学生、极轻低耗党 | 系统监控、截图 OCR、划词翻译、剪贴板历史、窗口分屏、防休眠、灵感便签、番茄专注、缓存清理、软件彻底卸载、PDF 工具、扫码快传、极简日历、磁盘透视与 AI 智能助手 |
| **全栈开发（20 项模块）** | 前后端、DevOps、测试工程师 | 系统监控、流量监控、简易抓包、端口进程管理、Hosts 切换、20 款开发微工具、SSH 隧道/Cloudflare、API 调试器、本地服务（Brew/Docker）、截图、剪贴板、窗口管理、代码片段、访达右键助手、翻译、应用更新、输入外设、极简日历、USB/PD 检测与 AI 智能助手 |
| **设计视觉（16 项模块）** | UI/UX 设计师、教程录制、运营 | 系统监控、截图贴图标注、流式 MP4/GIF 录屏、取色器 + WCAG 色阶、批量压图转格式、PDF 工具、批量重命名、文件中转站、剪贴板、窗口分屏、便签、翻译、扫码快传、极简日历、磁盘透视与 AI 智能助手（+ 像素标尺） |
| **全能旗舰（34 项模块）** | 重度极客与多面手用户 | 全部 **34 项核心模块** + **20 款开发微工具** + 像素标尺 / 窗口切换器 / 快捷键速查（共 **57 项能力**） |

---

## 完整能力矩阵（57 项原生工具）

<details open>
<summary><b>展开查看全部模块说明</b></summary>

### 系统监控、网络与维护
- **系统全维监控**：机型/芯片/P-E 核心数、CPU 负载、平滑 Apple Silicon GPU 利用率、CPU/GPU 芯片温度（HID 传感）、内存组成、磁盘 I/O MB/s 与 IOPS 曲线、电池健康/循环/功率及可排序进程详情穿透。
- **流量监控 & 网络诊断（`⌃⇧N`）**：出口/直连双 IP 归属地与延迟、网卡实时上下行趋势、进程带宽排行、TCP 活动连接（含代理/TUN 路由标识）、TCP Ping 与 DNS 解析。
- **菜单栏图标折叠收纳（Ice / Hidden Bar 风格）**：可持久化的 `< |` 分隔折叠收纳与定时自动重新隐藏。
- **系统缓存清理 & 软件彻底卸载**：扫描并安全移至废纸篓的 Xcode/Homebrew/npm/SwiftPM 缓存与 `~/Library` 残留容器/孤儿文件清理。
- **应用与 Brew 更新 / USB-C 线缆功率检测 / 隐私卫士 / 防休眠咖啡**：Homebrew & Sparkle 更新检查、USB/雷电协商速率（480M/5G/10G/40G）与 PD 功率检测、麦克风/摄像头调用监控与防休眠倒计时（支持 `<20%` 低电量自动暂停保护）。

### 视觉截图与录屏
- **截图贴图标注、长截图 v2 & OCR（`⌃⇧A` / `⌃⇧O` / `⌃⌥L`）**：自动窗口高亮识别、像素放大镜（按 `C` 直接取色）、8 种矢量与像素马赛克标注、滚轮缩放桌面置顶贴图、**长截图 v2**（自动/手动滚动拼接 + 可缩放预览窗）、Apple Vision 离线中英文 OCR 及一键 AI 识图/总结（`A`）。
- **流式屏幕录制（`⌃⇧R`）**：支持 3-2-1 倒计时（`Esc` 取消）、边录边写磁盘的最高 60fps H.264 MP4（内录系统声 + macOS 15+ 麦克风人声）、暂停/放弃录屏、右键可调**摄像头画中画气泡**写入视频、**`AVKit` 可视滑块精确裁剪**、真 **VFR GIF** 动图、KeyCastr 按键回显（`⌃⌥K`）与右下角缩略图导出卡片。
- **屏幕取色器（`⌃⇧P`） & 像素标尺（`⌃⌥M`）**：HEX/RGB/HSL/SwiftUI 复制、WCAG 对比度检测与全屏十字标尺测量。

### 高效办公、AI 助手与日历议程
- **全局统一 AI 工作台与全域联动（`⌃⇧I`、「设置 → AI 服务」、面板 `ai `/`?`、OCR & 识图）**：原生零三方包 SSE 流式客户端（支持思考过程 `reasoning` 展示与 macOS Keychain 密钥加密），支持本地零费用 **Ollama** / **LM Studio** 与自备 **DeepSeek** / **OpenAI** / **OpenRouter** 端点；内置 30 秒引导配置向导、翻译器引擎一键联动及失败自动回退免费引擎；并在 **截图 OCR/识图、剪贴板异常排查、日历今日简报/备会、悬浮便签待办提取、批量重命名自然语言生成规则、PDF 摘要、磁盘/缓存/残留审计、系统体检、USB/流量/隧道/服务日志诊断、抓包/API 调试、进程透视及 DevTools（JSON 修复与结构解读 / JWT 审计 / SSL 证书诊断 / 正则 / Diff / Cron / SQL）** 中严格按 AI 就绪态激活上下文能力。
- **智能命令面板（`⌥Space`）**：缓存加速与 Frecency 常用记忆加权、单关键词精准匹配、剪贴板意图自动识别（JSON/时间戳/`0x`/JWT/Cron/Base64/算式）并右侧实时高亮预览、支持应用启动、Spotlight 文件/路径搜索（`~/` 与 `f `）、`:3000` 查杀端口、`ai `/`?` 右侧直接流式作答（`⌘O` 转完整窗口）与交互式 `list` 扩展。
- **极简日历 & 一键入会（`⌥⌘C`）**：带周数与 **原生中国农历/传统节日** 的 6×7 月视图，同步 `EventKit` 日程、状态栏 30 秒实时倒计时胶囊与会前 3 分钟桌面入会卡片（支持 Zoom / Google Meet / Teams / 腾讯会议 / 飞书会议 / 钉钉 / Webex），已配 AI 时一键生成今日简报与备会清单。
- **划词/悬停翻译（`⌃⌥D` / `⌃⌥S`）& 区域持续翻译（`⌃⌥T`）**：12 种语言、`AXTextMarker` 与 Vision 词级兜底的 `⌥` 悬停取词（`0.6s`）、系统词典离线释义、**合批截图原位对照翻译**、**区域持续翻译**字幕条，可选默认使用全局统一 AI 引擎并支持失败自动回退免费引擎。
- **剪贴板历史（`⌃⇧V`）、窗口管理（`⌃⌥方向键` / AltTab 切换器 `⌃⌥W` / 快捷键速查 `⌃⌥/`）**：支持文本、链接、颜色、图片、**文件引用**与 **RTF 富文本**（上限 `500` 条）、可编辑隐私黑名单、`⌘1~9` / 双击粘贴与 `⌥⌫` 删除、多屏**拖拽吸附分屏**与**撤销分屏**、按显示器恢复工作区与单条快捷键冲突检测/禁用。
- **番茄专注（`⌃⌥F`）、悬浮便签（`⌃⌥N`）与输入外设增强**：按 App 自动切输入法、外接鼠标独立滚轮方向与带中文输入法边界保护的全局缩写文本扩展；便签内置 `⌘E` 行内算式求值与交互式 Markdown `- [ ]` 待办勾选。

### 研发调试与文件工作流
- **简易抓包（`⌃⇧X`） & API 请求调试器**：本地 `127.0.0.1:8888` 代理（异常强退后下次启动自动恢复并清理残留系统代理防断网）、JSON 美化、请求重放与 cURL 导入导出。
- **端口进程、Hosts 分组切换、本地服务管理（Brew/Docker）、内网穿透 SSH/Cloudflare（`⌃⇧T`）**。
- **20 款独立开发微工具**：JSON 格式化、JSONPath、JSON↔YAML↔Properties 互转、JWT 解码、Hash/文件校验、UUID/NanoID/强密码、Unix 权限、时间戳、Cron 解析、进制转换、CIDR 子网计算、SQL 格式化、正则测试、文本 Diff、编码转换、二维码生成与离线解码、Tailwind 色阶实验室、测试假数据、SSL/PEM 证书检查、文本命名风格统计。
- **文件百宝箱**：拖拽中转站（`⌃⇧D` 晃动呼出）、批量图片压缩转换、原生 PDF 合并拆分互转、正反防冲突批量重命名、访达右键超级菜单（`⌃⌥R`）、6 语种局域网扫码快传（HTTP 一键复制兜底 + UUID 下载）与磁盘空间透视（Disk Lens）。

</details>

---

## 隐私、权限与 7×24 低功耗设计

- **100% 本地优先・零埋点**：无账号登录、无第三方统计或遥测上报；密码管理器等敏感应用默认列入剪贴板隐私过滤黑名单。
- **按需授权原则**：仅在你使用截图录屏（屏幕录制）、窗口分屏与缩写展开（辅助功能）、极简日历（系统日历）或麦克风解说（麦克风）时按需申请对应权限，可在「设置 → 系统权限」随时体检。
- **熄屏休眠零打扰 + 单实例防护**：显示器休眠或合盖时自动暂停硬件采样、流量、剪贴板、隐私守卫及日历轮询，唤醒即刻恢复；防止重复打开产生双状态栏图标。
- **Schema v2 完整备份与目录同步**：支持导出包含快捷键（含单条禁用开关）、文本缩写规则、Hosts、代码片段、便签与访达右键配置的 JSON 备份，并支持一键同步至 iCloud Drive 或本地任意文件夹实现多台 Mac 同步。

---

## 安装指南

### 方式一：下载 Universal DMG 或通过 Homebrew Tap 安装（零付费开发者账号 · macOS 14.0+）

从 [GitHub Releases](https://github.com/Rouzzf/OmniKit/releases) 下载 `OmniKit-v2.6.0-universal.dmg`（由 `macos-15` 构建，原生支持 Apple Silicon 与 Intel 双架构），双击打开并将 **OmniKit.app** 拖入 **Applications（应用程序）** 文件夹。

或直接添加本仓库作为 Homebrew Tap 安装：

```bash
brew tap rouzzf/omnikit https://github.com/Rouzzf/OmniKit
brew install --cask omnikit
```

**首次打开重要提示（$0 开源签名说明）**：因为本项目开源构建未强制依赖每年 \$99 美元的付费 Apple Developer 证书，Release 包默认使用免费 Ad-hoc 签名；首次打开若提示“无法验证开发者 / 已损坏”，只需执行一次清除隔离标记即可正常使用：

```bash
xattr -cr /Applications/OmniKit.app
open /Applications/OmniKit.app
```

> **源码重编免重授权限秘籍（$0 成本）**：在本地开发或源码重编前，只需运行一次 `bash scripts/setup_local_codesign.sh` 在登录钥匙串创建本地自签名代码签名证书（`"OmniKit Local Dev"`）；之后每次 `bash scripts/build_app.sh` 会自动复用该证书签名，覆盖安装也不会丢失“屏幕录制 / 辅助功能”系统授权。

### 方式二：源码本地编译

环境要求：**macOS 14.0+** 与 **Xcode / Swift 5.10+ Command Line Tools**：

```bash
git clone https://github.com/Rouzzf/OmniKit.git
cd OmniKit

# （可选，首次运行）创建免费本地代码签名证书，避免重编丢失权限
bash scripts/setup_local_codesign.sh

# 校验 6 语种词条完整性与 Homebrew Cask 语法
python3 scripts/check_i18n.py --strict
ruby -c Casks/omnikit.rb

# 运行全量单元测试（215 项）
swift test

# 编译 Release 版本 .app（追加 --universal 生成 Apple Silicon + Intel 通用二进制）
bash scripts/build_app.sh --universal

# 校验代码签名并运行冒烟测试
codesign --verify --deep --strict build/OmniKit.app
build/OmniKit.app/Contents/MacOS/OmniKit --smoke-test

# 可选：在 build/ 下生成可分发 .dmg 安装包与 SHA-256 校验码
bash scripts/build_dmg.sh --skip-build

# 启动应用
open build/OmniKit.app
```

---

## 社区命令面板扩展（`omnikit-extension.json`）

无需重编 Xcode，即可使用 Shell / Python 脚本扩展 `⌥ Space` 命令面板（目录位于 `~/Library/Application Support/OmniKit/Extensions/<id>/`）。支持在「**设置 → 通用与扩展 → 新建扩展模板…**」中一键创建模板并测试运行，仓库 [`examples/extensions/`](examples/extensions/) 已内置 4 个开箱示例：

- `dev-cheatsheet`（触发词 `cheat`）— 支持 `list` 交互式列表与实时过滤的 Git / Docker / lsof / Swift 速查扩展
- `git-repo-pulse`（触发词 `gpulse`）— 一键查看本地 Git 仓库分支、变更与最近提交
- `port-health-check`（触发词 `probe`）— 探测本机 TCP 端口与 `lsof` 占用进程
- `url-slugify`（触发词 `slug`）— 将任意文本转成小写短横线 URL Slug 并自动复制

完整清单规范与安全说明请参阅 [**docs/EXTENSIONS.md**](docs/EXTENSIONS.md)。

---

## 项目架构

```text
OmniKit/
├── .github/workflows/            # CI 与 Universal DMG 发版工作流（macos-15）
├── Package.swift                 # 零第三方 SwiftPM 依赖
├── Casks/omnikit.rb              # Homebrew Cask 安装配方（Release CI 自动更新）
├── Sources/
│   ├── OmniKitCore/              # 纯无头核心引擎、解析器与模型（100% 可单元测试）
│   │   ├── Engines/              # 遥测、AI、ToolHandoffBus、农历/日历、6 语种 L10n、扩展引擎、抓包、备份 v2…
│   │   └── Models/               # AppMetadata、ModuleID、RolePresets、配置结构
│   └── OmniKit/                  # macOS SwiftUI + AppKit 交互应用层
│       ├── App/                  # AppDelegate（单实例）、AppState（休眠管理）、快捷键、菜单栏
│       ├── Services/             # 统一 AI 服务、流式录屏、会前提醒、剪贴板、抓包、隧道、隐私守卫…
│       └── UI/                   # 托盘弹窗、命令面板、引导向导、设置（6 标签页）、极简日历及 57 项工具视图
├── Tests/OmniKitTests/           # 215 项 OmniKitCore 单元测试用例
├── examples/extensions/          # 社区 omnikit-extension.json 示例扩展
├── docs/EXTENSIONS.md            # 社区扩展开发与清单规范文档
└── scripts/                      # build_app.sh、build_dmg.sh、check_i18n.py、setup_local_codesign.sh、update_cask.sh
```

---

## Roadmap

- [x] **v1.0.0**：56 项纯原生能力、4 套角色预设、实时中英双语切换、Frecency 命令记忆、流式内录 MP4/GIF 录屏、农历与一键入会日历、休眠低功耗防护、Schema v2 备份与 iCloud 目录同步、GitHub CI 与 Universal `.dmg` 自动发版。
- [x] **v1.1.0**：
  - [x] Homebrew Cask 配方支持（`Casks/omnikit.rb` + Release 工作流自动写入 SHA-256）
  - [x] **零成本（$0）** 本地持久自签名助手（`scripts/setup_local_codesign.sh`），兼顾通过 `OMNIKIT_CODESIGN_IDENTITY` 接入可选 Developer ID
  - [x] 深度中英双语覆盖（Hub、托盘弹窗、设置页 5 大标签、日历倒计时、录屏、主要工具顶部栏）
  - [x] 社区命令面板扩展清单规范（`omnikit-extension.json` + 3 个可运行示例 + `trigger arg` 触发 + 悬浮预览卡片 + 源码查看器）
- [x] **v1.2.0**：
  - [x] 6 种主流语言完整本地化 + 跟随系统（简中 / 繁中 / 英语 / 日语 / 韩语 / 西班牙语），原生 `.lproj` 与 `InfoPlist.strings` 权限提示，搭配 `scripts/check_i18n.py --strict` CI 门禁
  - [x] 原生 AI 助手（`⇧⌘I`、`⌥Space` `ai ` / `?`、截图 OCR 直送 AI），支持本地 Ollama / LM Studio 与 BYOK OpenAI 兼容 SSE 流式响应
  - [x] 社区扩展 2.0：`outputMode: "list"` 面板内实时过滤交互列表、设置页向导新建扩展模板与一键试跑，以及内置第 4 个示例 `dev-cheatsheet`
- [x] **v1.3.0**：
  - [x] **AI 工作台 2.0**：macOS Keychain 密钥加密存储、多轮对话上下文、原生 Markdown 渲染与代码块复制、多模态 Vision 截图识图、自定义 Prompt 模板与连通性测速
  - [x] **AI 上下文总线全域联动**：`⌥Space` 面板内联流式回答，打通 OCR 弹窗、剪贴板、翻译浮窗、抓包 / API 调试器、进程透视与开发微工具（Regex / Diff / Cron / SQL）
  - [x] **多语言布局精雕与扩展 2.5**：适配西语/日语紧凑托盘底栏与按钮自适应、独立窗标题与命令面板缓存语言热更新、Bash `list` 模板与设置页带参测试运行器
- [x] **v2.0.0**：
  - [x] **全局统一 AI 配置中心与 30 秒极速引导**：新增「设置 → AI 服务」一级配置标签与真实可用性探测（`isAIReady`），内置 Ollama/LM Studio 自动发现及翻译器 AI 引擎联动与回退开关
  - [x] **跨工具协作总线（`ToolHandoffBus`）**：全面打通磁盘透视/清理/卸载/中转站/PDF/批量重命名/快传、日历/通知/便签、`PPID` 进程链穿透、流量/隧道/服务/端口管理、API/抓包与 DevTools 互通流转
  - [x] **可靠性、安全确认与视觉多轮审计**：后台异步化重命名与 PDF 操作、高危清理/卸载防误删确认及自保护、`⌘E` 与 Markdown 交互待办清单、WCAG 明暗对比度统一、`sparkles` AI 专属语义、`macos-15` CI 构建环境及 2,701 条 6 语种词条全量校验
- [x] **v2.1.0**：
  - [x] **长截图、合批原位翻译 & 区域持续翻译**：自动滚动拼接长截图、翻译增至 12 语种、合批原位对照浮窗 + 对照侧栏、仅框选 `sourceRect` 区域翻译字幕条（支持全局 `Esc` 停止）
  - [x] **录屏裁剪、摄像头画中画、芯片温度 & 富文本剪贴板**：MP4 重编码精确裁剪、可拖动摄像头画中画写入视频、默认关闭的拖拽吸附分屏、CPU/GPU 芯片温度与 `.file`/`.richText` 剪贴板扩展（`500` 条）
  - [x] **安全加固与工程完备度**：局域网快传 `POST /auth` + `303` 会话 Cookie 消除链接明文 PIN 与 8 次锁定、扩展清单 `permissions` 披露、命令面板命中字符高亮、**2,753** 条 6 语种词条与 **147** 项单元测试全绿
- [x] **v2.2.0**：
  - [x] **悬停取词 v2、长截图 v2 & 无冲突默认快捷键**：`AXEnhancedUserInterface` + `AXTextMarker` 光标解析、Vision 词级兜底、两阶段 SAD/MAD 长截图（自动/手动滚动 + 缩放预览窗）、编辑器优先智能 `Esc` 与 `⌃⇧`/`⌃⌥` 无冲突默认键位
  - [x] **可视录屏裁剪、多屏吸附 & 剪贴板增强**：`AVKit` 可视滑块裁剪、最高 60fps MP4 & 真 VFR GIF、画中画右键菜单、「撤销分屏」与跨屏工作区 `displayID` 恢复、PNG+TIFF 写盘与可编辑剪贴板隐私名单
  - [x] **后台遥测、命令面板加速与门禁完备度**：主线程零阻塞采样、台式 Mac 芯片温度、`⌥Space` 缓存排序与退出恢复前窗焦点、6 语种快传网页 + HTTP 复制兜底 + UUID 下载、扩展安装前置源码权限弹窗、**2,852** 条 6 语种词条与 **164** 项单元测试全绿
- [x] **v2.3.0**：
  - [x] **截图美化工作室 & 智能自动打码**：7 款预设渐变、边距/圆角/阴影/比例调控、浅深色窗口壳、全分辨率复制/保存/贴图，搭配 Vision 一键敏感信息脱敏（`M`，API Key/JWT/邮箱/手机/IPv4/银行卡号）与单次 `⌘Z` 整批撤销
  - [x] **剪贴板 3.0 图片 OCR & 翻译生词本 3.0**：剪贴板后台 Vision OCR 索引与「复制图中文字」、命令面板 `cb `/`sn ` 快速筛选、星标生词本 + CSV 导出、图片拖入翻译工作区 OCR 翻译及番茄钟专注防打扰
  - [x] **AI 多配置档热切换、SHA-256 校验更新器与架构模块化**：Keychain AI 多配置档切换与 `aiprofile:` 命令、内置 GitHub Release SHA-256 校验更新器、`AppState` 扩展拆解、**2,914** 条 6 语种词条与 **172** 项单元测试全绿
- [x] **v2.4.0**：
  - [x] **苹果质感重塑、OmniNotch 灵动岛 & 截图悬浮快传卡**：`matchedGeometryEffect` 滑动胶囊、`.ultraThinMaterial` 高光材质与触控板震动、悬停 `<` 自动展开收纳栏、自适应 **OmniNotch** 与文件拖入中转站及右下角截图快传悬浮卡
  - [x] **App 内就地翻译、划词动作条 & 个人术语库**：输入框内 `⌃⌥E` 一键翻译替换、带终端防误触名单的划词多动作浮条与持久化 `TranslationGlossaryStore`
  - [x] **功耗遥测、Brew/Docker 完整管理 & 自启项体检**：整机/适配器/SoC 功耗与 80% 充电提醒、Brew 完整管理（`leaves`/Cask/Pin/Doctor/Cleanup/`Brewfile`）、Docker 镜像卷清理与 Shell 直连、Xcode DeviceSupport 与 LaunchAgents 幽灵自启项体检、**3,008** 条 6 语种词条与 **179** 项单元测试全绿
- [x] **v2.5.0**：
  - [x] **开发环境管理中心 & 动作串联流水线**：`nvm`/`pyenv`/`rbenv`/`rustup` 一键切默认版本、`JAVA_HOME` 复制、`PATH` 体检、`GitIdentityStore` 多身份切换与 SSH 别名直连；自定义多步动作流水线并通过 `⌥Space`（`wf:`）一键运行
  - [x] **智能命令面板、文件直达动作 & 专注模式**：中英自然语言意图匹配、场景智能置顶推荐、`⌘R`/`⌘Y`/`⌘D` 文件快操，以及自动还原桌面图标/菜单栏的 **专注模式**
  - [x] **压缩包速览、`.omnikitext` 扩展分享、文档翻译 & 诊断导出**：免解压分栏预览与单文件提取、防 Zip-Slip/符号链接/Zip 炸弹的扩展分享与登录 Shell 环境体检、保留 CommonMark 代码块与个人术语库的 `.pdf`/`.md`/`.txt` 双语翻译、可审查脱敏诊断报告导出、**3,213** 条 6 语种词条与 **185** 项单元测试全绿
- [x] **v2.5.1**：
  - [x] **苹果流体交互、玻璃材质与系统无障碍适配**：新增 `FluidPhysicsEngine`（摄像头气泡 1:1 拖拽、边缘橡皮筋回弹与动量四角吸附）、`OmniMotion` 临界阻尼弹簧、`OmniFont` 光学字距、`matchedGeometryEffect` 滑动胶囊、对称悬浮窗动效，全面适配减弱动态/降低透明度/增强对比度，**189** 项单元测试全绿
- [x] **v2.6.0**：
  - [x] **统一截图与手动长截图、全局 AI 浮窗、Apple 交互重塑与安全加固**：统一截图选区舞台、选区穿透手动滑屏长截图、统一快速访问浮卡、全局 `AIQuickHUDController` 与 8 分组设置结构、`SafeProcessRunner` 与局域网分块流式传输、MP4 暂停恢复音画同步、作用域 `Esc`/输入法/破坏性确认弹窗、**3,328** 条 6 语种词条与 **201** 项单元测试全绿
- [x] **v3.0.0**：
  - [x] **工作场景、运镜录屏、生态治理与安全/HIG 全面加固**：事件自动化与统一全局文本展开、`omnikit://` 快捷指令、点击缩放背景美化 MP4 导出、20 张无损截图历史、幽灵穿透贴图与 AI 内联 Diff、Git 僵尸项目清理、内置可审查社区扩展目录、`proj:` 项目快捷命令、P0/P1 安全并发与 Apple HIG 全面审查修复、**3,482** 条 6 语种词条与 **215** 项单元测试全绿

---

## 参与贡献与开源协议

欢迎提交 Issue、Feature Request 或 Pull Request！详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [SECURITY.md](SECURITY.md)。

本项目基于 [MIT License](LICENSE) 协议开源。
