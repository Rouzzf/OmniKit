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

**OmniKit v2.0.0** 将 **57 项原生 macOS 高频能力**融合成一套彼此打通的生产力套件：以纯原生低耗 Swift 单二进制为底座，提供 **ToolHandoffBus 跨工具工作流总线**、**6 种主流语言实时热切换（简中 / 繁中 / 英语 / 日语 / 韩语 / 西班牙语）** 与 **全局统一 AI 智能引擎（Ollama 本地零密钥 / BYOK 云端密钥）**——一旦配好 AI，即可自动激活截图识图、批量重命名、系统排障、日历备会、便签提炼与开发工具全域智能联动。支持 **4 大场景角色预设**，无需重启即可生效。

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
      <b>流式区域录屏转 MP4 / GIF（<code>⇧⌘G</code>）</b><br />
      支持 H.264 内录系统声音 + macOS 15+ 麦克风人声、3 秒倒计时与按键回显
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/ai-assistant-dark.png" alt="AI 智能工作台 2.0" /><br />
      <b>AI 智能工作台 2.0（<code>⇧⌘I</code> &amp; <code>⌥Space</code> 内联流式）</b><br />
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
| **日常精简** | 普通办公、学生、极轻低耗党 | 系统监控、截图 OCR、划词翻译、剪贴板历史、窗口分屏、防休眠、灵感便签、番茄专注、缓存清理、软件彻底卸载、PDF 工具、扫码快传、极简日历、磁盘透视 |
| **全栈开发** | 前后端、DevOps、测试工程师 | 简易抓包、API 调试器、端口进程管理、本地服务（Brew/Docker）、Hosts 切换、SSH 隧道/Cloudflare、代码片段、访达右键助手、应用更新、20 款开发微工具 |
| **设计视觉** | UI/UX 设计师、教程录制、运营 | 截图贴图标注、流式 MP4/GIF 录屏、按键回显 HUD、取色器 + WCAG 色阶、屏幕像素标尺、批量压图转格式、PDF 工具、批量重命名、文件中转站 |
| **全能旗舰** | 重度极客与多面手用户 | 全部 **34 项核心模块** + **20 款开发微工具** + 像素标尺 / 窗口切换器 / 快捷键速查（共 **57 项**） |

---

## 完整能力矩阵（57 项原生工具）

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

### 高效办公、AI 助手与日历议程
- **全局统一 AI 工作台与全域联动（`⇧⌘I`、「设置 → AI 服务」、面板 `ai `/`?`、OCR & 识图）**：原生零三方包 SSE 流式客户端（支持思考过程 `reasoning` 展示与 macOS Keychain 密钥加密），支持本地零费用 **Ollama** / **LM Studio** 与自备 **DeepSeek** / **OpenAI** / **OpenRouter** 端点；内置 30 秒引导配置向导、翻译器引擎一键联动及失败自动回退免费引擎；并在 **截图 OCR/识图、剪贴板异常排查、日历今日简报/备会、悬浮便签待办提取、批量重命名自然语言生成规则、PDF 摘要、磁盘/缓存/残留审计、系统体检、USB/流量/隧道/服务日志诊断、抓包/API 调试、进程透视及 DevTools（JSON 修复与结构解读 / JWT 审计 / SSL 证书诊断 / 正则 / Diff / Cron / SQL）** 中严格按 AI 就绪态激活上下文能力。
- **智能命令面板（`⌥Space`）**：Frecency 常用记忆加权、剪贴板意图自动识别（JSON/时间戳/`0x`/JWT/Cron/Base64/算式）并右侧实时高亮预览、支持应用启动、Spotlight 文件/路径搜索（`~/` 与 `f `）、`:3000` 查杀端口、`ai `/`?` 右侧直接流式作答（`⌘O` 可转完整窗口续聊）与交互式 `list` 扩展。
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

### 方式一：Homebrew Cask 或下载 DMG（零付费开发者账号 · macOS 14.0+）

可通过仓库 / Release 自带的 Cask 一键安装，或从 [GitHub Releases](https://github.com/Rouzzf/OmniKit/releases) 下载 `OmniKit-v*-universal.dmg`（同时支持 Apple Silicon 与 Intel 芯片）：

```bash
# 通过仓库内 Cask 安装（建议带上 --no-quarantine 跳过 Gatekeeper 隔离标记）
brew install --cask --no-quarantine ./Casks/omnikit.rb
```

或手动下载 DMG 安装：
1. 双击打开 `OmniKit-v*-universal.dmg`，将 **OmniKit.app** 拖入 **Applications（应用程序）** 文件夹。
2. **首次打开重要提示（$0 开源签名说明）**：因为本项目开源构建未强制依赖每年 \$99 美元的付费 Apple Developer 证书，Release 包默认使用免费 Ad-hoc 签名；首次打开若提示“无法验证开发者 / 已损坏”，只需执行一次清除隔离标记即可正常使用：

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

## 社区命令面板扩展（`omnikit-extension.json`）

无需重编 Xcode，即可使用 Shell / Python 脚本扩展 `⌥ Space` 命令面板（目录位于 `~/Library/Application Support/OmniKit/Extensions/<id>/`）。支持在「**设置 → 模块开关 → 新建扩展模板…**」中一键创建模板并测试运行，仓库 [`examples/extensions/`](examples/extensions/) 已内置 4 个开箱示例：

- `dev-cheatsheet`（触发词 `cheat`）— 支持 `list` 交互式列表与实时过滤的 Git / Docker / lsof / Swift 速查扩展
- `git-repo-pulse`（触发词 `gpulse`）— 一键查看本地 Git 仓库分支、变更与最近提交
- `port-health-check`（触发词 `probe`）— 探测本机 TCP 端口与 `lsof` 占用进程
- `url-slugify`（触发词 `slug`）— 将任意文本转成小写短横线 URL Slug 并自动复制

完整清单规范与安全说明请参阅 [**docs/EXTENSIONS.md**](docs/EXTENSIONS.md)。

---

## 项目架构

```text
OmniKit/
├── Package.swift                 # 零第三方 SwiftPM 依赖
├── Casks/omnikit.rb              # Homebrew Cask 安装配方（Release CI 自动更新）
├── Sources/
│   ├── OmniKitCore/              # 纯无头核心引擎、解析器与模型（100% 可单元测试）
│   │   ├── Engines/              # 遥测、农历/日历、双语 L10n、扩展引擎、抓包、备份 v2…
│   │   └── Models/               # AppMetadata、ModuleID、RolePresets、配置结构
│   └── OmniKit/                  # macOS SwiftUI + AppKit 交互应用层
│       ├── App/                  # AppDelegate（单实例）、AppState（休眠管理）、快捷键、菜单栏
│       ├── Services/             # 流式录屏、会前提醒、剪贴板、抓包、隧道、隐私守卫…
│       └── UI/                   # 托盘弹窗、命令面板、引导向导、极简日历及 57 项工具视图
├── Tests/OmniKitTests/           # OmniKitCore 单元测试套件
├── examples/extensions/          # 社区 omnikit-extension.json 示例扩展
├── docs/EXTENSIONS.md            # 社区扩展开发与清单规范文档
└── scripts/                      # build_app.sh、build_dmg.sh、setup_local_codesign.sh、update_cask.sh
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

---

## 参与贡献与开源协议

欢迎提交 Issue、Feature Request 或 Pull Request！详情请参阅 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [SECURITY.md](SECURITY.md)。

本项目基于 [MIT License](LICENSE) 协议开源。
