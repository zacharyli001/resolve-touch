# Resolve Touch

用 MacBook 触控板或 Apple Magic Trackpad，在 **DaVinci Resolve** 时间线上实现类似 Premiere Pro 的双指连续缩放。

[下载最新 Release](https://github.com/zacharyli001/resolve-touch/releases/latest) · [功能与键位评估](docs/ROADMAP.md) · [测试报告](docs/TEST-REPORT.md)

> English: A macOS menu bar app for trackpad pinch-to-zoom on the DaVinci Resolve timeline. Swift/AppKit, local-only, no network.

- 菜单栏常驻，不在 Dock 显示
- 完全本地运行，无联网、无账号、无订阅
- 不修改达芬奇程序、工程或素材
- 不需要按住 Option / Command / Control / Shift

> **本机验收状态（2026-12-13）**
> macOS 27.3 · Apple Silicon arm64 · DaVinci Resolve Studio 21.2.1
> 已完成：编译、真实双指手势识别、合成事件发送、达芬奇时间线实际缩放。
> 最终用户验收：**双指张开/捏合可以缩放时间线，方向正确。**

---

## 1. 交付物

| 内容 | 位置 |
|---|---|
| 安装包（DMG / ZIP） | [GitHub Releases](https://github.com/zacharyli001/resolve-touch/releases/latest) |
| 完整 Swift 源码 | `Sources/ResolveTouchCore`、`Sources/ResolveTouchApp` |
| 一键构建 | `./build.sh` |
| 单元测试 | `scripts/test.sh`（22 个测试） |
| 测试报告 | `docs/TEST-REPORT.md` |
| 权限说明 | `docs/PERMISSIONS.md` |
| 功能与键位评估、路线图 | `docs/ROADMAP.md` |
| MIT 许可证 | `LICENSE` |

本仓库只提交源码、资源与文档；`.app`、DMG、ZIP 等构建产物放在 GitHub Releases，不进入 git 历史。

最终二进制 SHA-1（`Contents/MacOS/ResolveTouch`）：

```
a093d1ab0ebdba2edeaed304c709391712ec7299
```

---

## 2. 系统要求

- macOS 14 或更高；本机为 **macOS 27.3**
- Apple Silicon（arm64）；Intel 未测试
- DaVinci Resolve 21.x（本机 21.2.1）
- 内置触控板或 Apple Magic Trackpad
- 需要“系统与 App 保护覆盖”权限（macOS 27.3 新权限模型，见下）

---

## 3. 首次使用（三步）

### 3.1 授予权限

macOS 27.3 把原来的“设备控制与数据访问”拆成了两项：

- **辅助功能**（Accessibility）
- **系统与 App 保护覆盖**（System & App Protection Override）

向达芬奇发送模拟滚轮事件需要后者。

1. 打开：**系统设置 → 隐私与安全性 → 系统与 App 保护覆盖**
2. 点列表左下角 **“+”**，选择 `/Applications/Resolve Touch.app`
   （也可以直接把 Finder 中的 App 拖进列表）
3. 选择 **“绕过系统保护” / Override System Protections**
4. 逐项确认，最后点 **“允许系统与 App 保护覆盖”**
5. 关闭并重新打开 Resolve Touch

> 如果列表里已有旧条目，请先用 **“−”** 删除，再重新添加当前 App。
> 每次重新编译/替换 App 后，macOS 会把新二进制视为新应用，需要重新授权一次。

“辅助功能”权限是**可选**的：授予后应用可以读取达芬奇页面标签（剪辑/快编/Fairlight），用于更严格的页面保护；不授予时会退回“仅区域保护”。

### 3.2 校准时间线区域

1. 打开达芬奇，进入 **剪辑页面**，打开一个项目
2. 点菜单栏 **Resolve Touch 图标**
3. 选择 **重新校准时间线区域…**
4. 在达芬奇窗口上拖动，框住 **时间线标尺 + 轨道区域**（避开监视器、素材池、检查器）
5. 按 **Return** 确认，按 **Esc** 取消

区域按“相对于达芬奇主窗口的比例”保存，窗口移动、缩放、全屏、多显示器、Retina 都能跟随。

### 3.3 开始使用

把鼠标放在时间线区域，双指张开 = 放大，捏合 = 缩小。不需要按任何键盘按键。

- 双指左右/上下滑动：保持系统原生的滚动/平移
- 在监视器、素材池、检查器等区域捏合：不触发时间线缩放
- 只有达芬奇在前台时才工作

---

## 4. 菜单栏功能

点击菜单栏图标：

- **启用 / 暂停**
- **达芬奇运行状态 / 手势状态 / 区域状态 / 页面识别状态**
- **缩放灵敏度**（0.2×–3.0×，滑杆）
- **缩放平滑度**（0–95%，滑杆）
- **反转缩放方向**
- **缩放实现方式**
  - Option + 滚轮（推荐，默认）
  - 动态快捷键（实验）
  - 仅诊断
- **页面与区域**
  - 页面保护开关
  - 严格页面校验
  - 剪辑 / 快编 / Fairlight 分别启用与校准
- **重新校准时间线区域…**
- **手势测试页面…**（实时诊断）
- **设置…**（完整设置窗口）
- **权限检查…**
- **开机自动启动**
- **恢复默认设置…**
- **退出**

### 手势测试页面

实时显示：

- 双指是否被识别、当前方向、增量、速度
- 前台应用、鼠标位置、区域判定、页面
- 已发送事件数、像素数、注入权限
- 原始触控帧数、触点步长
- 手势速度曲线
- 测试输出、重新校准、导出 AX 树

---

## 4.5 键位与 Premiere Pro 兼容性

**默认缩放路径完全不依赖键盘快捷键。**

应用发送的是“合成 Option + 滚轮”，对应达芬奇自身的鼠标/触控板映射（官方手册第 853 页）。因此：

- 不读取、不修改、不覆盖 Resolve 的 Premiere Pro 键盘预设
- 不需要用户按任何键
- 不会出现按键积压、快捷键冲突、文本输入框误输入
- 无论使用 DaVinci 预设、Premiere 预设还是自定义预设，主路径都能工作

只有设置窗口里的“方案 B：动态快捷键（实验）”才使用键位：

| 预设 | 放大 | 缩小 |
|---|---|---|
| Resolve 默认 | ⌘= | ⌘- |
| Premiere 默认 | = | - |
| 自定义 | 录制 | 录制 |

建议：

- 优先使用默认的 Option + 滚轮，完全绕开键位问题
- 如确实要用键盘方案，选择“Premiere 默认 = / -”，或点键位框录制你实际使用的组合
- 键盘方案可能作用于“当前焦点面板”，若焦点在监视器，可能缩放画面而不是时间线；这是 Resolve 的焦点机制，不是本工具能可靠改变的

更完整的键位分析、冲突提示和后续功能建议见 [`docs/ROADMAP.md`](docs/ROADMAP.md)。

---

## 5. 技术实现

### 5.1 输入：MultitouchSupport 原始触点

- `dlopen` 私有 `MultitouchSupport.framework`，注册 `MTRegisterContactFrameCallback`
- 使用 macOS 26/27 实测的 **96 字节 `MTTouch`** 结构：
  - `+20` contact state（`4` = Touching）
  - `+32/+36` normalized x/y（0…1，左下角原点）
  - `+24` fingerID
- 只读取，不注入、不拦截系统手势；不需要 Input Monitoring / Accessibility 权限
- 只处理恰好 2 个活动触点；3 指及以上立即结束
- 同时注册内置与外接触控板；对极短时间内相同触点的重复帧做去重

风险：MultitouchSupport 是私有框架，未来 macOS 可能更改结构或移除符号。应用会显示“触控板未连接/不可用”，不会崩溃。

### 5.2 手势算法

纯 Swift、可单元测试：

- **启动阈值**：双指距离相对变化 ≥ 1.8% 才进入缩放
- **平移抑制**：距离变化 < 质心位移 × 0.30 时视为双指平移，不输出
- **抖动过滤**：单帧 log 增量 < 0.0006 忽略
- **限幅**：单帧最大 log 增量 0.08
- **平滑**：时间常数 `4ms + smoothing × 75ms`，与帧率无关
- **立即停止**：手指静止帧直接清零速率并丢弃待发送余量
- **方向反转**：同一次手势中增量符号自然改变
- **超时清理**：静止 180ms 或触点帧停止 180ms 后结束
- **切换应用/睡眠**：立即取消并释放合成修饰键

### 5.3 输出：合成 Option + 像素滚轮（1.0.1 默认）

达芬奇官方手册第 853 页确认：**Option + 滚轮 = 缩放时间线**。

实现要点：

- **默认 `pixelOptionKey`**：合成 Option，发送像素滚轮（`units: .pixel`，90Hz 上限，每次最多 10px），比“行滚轮一格”细得多
- **兼容回退 `lineOptionKey`**：行滚轮 ±1 格；达芬奇每格步进大，手感更硬
- 合成 `flagsChanged` Option down；手势结束/取消/看门狗超时后立即释放，避免修饰键卡住
- 发送前等待 Option 状态生效
- 事件发送到当前光标位置；配合达芬奇 **View → Zoom Around Mouse Pointer** 以光标为中心
- 1.0.1 默认：灵敏度 0.6×、基础增益 120px、平滑度 50%、启动阈值 1.2%

已实际测试的变体：

| 变体 | 结果 |
|---|---|
| 像素滚轮 + 合成 Option | **有效，1.0.1 默认；用户确认更顺滑** |
| 行滚轮 + 合成 Option | 有效，兼容回退；每格步进大，手感更硬 |
| 行滚轮 · Session / PID / 硬件源 | 未能在达芬奇中生效 |
| 动态快捷键 = / - | 有效，但作用于当前焦点面板，可能缩放到监视器 |

> 达芬奇内部缩放仍然是离散的，像素模式能做到“细小、连续地跟随”，但无法达到触控板原生双指缩放那样完全无级。

### 5.4 区域与页面保护

- 通过 `CGWindowListCopyWindowInfo` 找到达芬奇主窗口（最大 layer 0 窗口）
- 只允许：达芬奇在前台 + 主窗口可见 + 鼠标在主窗口内 + 鼠标在已校准的时间线矩形内
- 排除系统窗口层（Dock layer 20、菜单栏 24、状态栏 25），避免 macOS 27 全屏 Dock 窗口把时间线误判为“被遮挡”
- 弹窗、菜单、浮动面板仍会遮挡并阻止触发
- 页面识别：尝试扫描达芬奇 Accessibility 树，查找页面按钮（剪辑/快编/调色/Fusion/Fairlight/交付）
  - 识别成功：只允许已启用页面
  - 识别失败：退回“仅剪辑区域”保护；可在设置中开启“严格页面校验”禁止缩放
  - 本机日志显示 AX 未暴露页面标签，因此实际使用“仅区域保护”

窗口外、监视器、素材池、检查器、文本输入框都不会被合成事件影响；这些区域保留系统原生捏合。

---

## 6. 实测结果

详细证据见 `docs/TEST-REPORT.md`。

### 阶段 1：后台捕获连续双指捏合

**通过。** 真实触控板日志：

```
gesture started; fingers=2 distance=0.219 page=unknown region=edit
delta=+0.00895 distance=0.244
delta=+0.01338 distance=0.289
...
delta=-0.01377 distance=0.285
gesture ended; cumulative=-0.0040 events=32
```

- 2 指识别、连续增量、方向反转、结束清理均正常
- 低层探针记录到 392 帧 `active=2`，硬件上报正常

### 阶段 2：模拟缩放事件真正改变时间线

**通过。** 权限生效后：

```
option hold check alt=true flags=537395200
option release check alt=false
```

自动探针让时间线标尺/片段发生明显缩放；键盘变体也能改变焦点面板。

### 阶段 3：输入输出连接

**通过（用户实机确认）。**

用户最终验收回答：**“时间线缩放了，方向正确。”**

### 阶段 4：区域识别

**通过（逻辑 + 单元测试）。**

- 区域归一化、窗口移动/缩放、多显示器坐标转换有单元测试
- 系统窗口层过滤修复后，真实手势不再被 Dock 误拦截
- 页面 AX 识别在本机不可用，已按设计退回区域保护

### 阶段 5：菜单栏、设置、权限、性能

**通过（界面截图 + 运行验证）。**

- 菜单栏中文界面、深色/浅色自适应
- 设置窗口、诊断窗口、校准遮罩
- 设置保存到 `~/Library/Application Support/ResolveTouch/settings.json`
- 待机/唤醒、切换应用会取消手势并释放 Option

### 未完全物理复测的项目（如实说明）

- 监视器上捏合时“原生画面缩放 + 时间线不缩放”的最终版人工复测
- Finder/Safari/Chrome/Premiere/Photoshop 等第三方应用下的干扰测试
- 快编 / Fairlight 时间线的真实捏合
- 开机自动启动（SMAppService）在最终安装位置的行为
- 睡眠/唤醒后的长时间稳定性

这些路径在代码中都有门控或清理逻辑，但未在最终二进制上逐项人工验收。

---

## 7. 已知限制

1. **权限模型**：macOS 27.3 必须授予“系统与 App 保护覆盖（绕过系统保护）”。只选“1 个 App”不足以发送全局合成事件。
2. **重新编译会重置授权**：ad-hoc 签名按二进制哈希识别；替换 App 后需重新移除/添加权限条目。
3. **缩放步进**：1.0.1 默认像素模式已比行滚轮细腻，但达芬奇内部缩放仍是离散的，无法达到原生触控板那样完全无级。若仍觉得生硬，可降低灵敏度/基础增益、提高平滑度。
4. **页面识别**：达芬奇 Qt 界面在本机未通过 AX 暴露页面标签，实际使用区域保护；严格模式会因“无法识别页面”而完全不缩放。
5. **合成 Option**：正常手势结束、取消、超时都会释放；若进程被 `kill -9`，理论上可能残留 Option 按下状态，重新打开应用或按一次 Option 可恢复。
6. **私有框架**：MultitouchSupport 未来版本可能变化。
7. **未公证**：ad-hoc 签名，下载后如被 Gatekeeper 拦截，可右键“打开”，或执行 `xattr -dr com.apple.quarantine`。
8. **开机启动**：SMAppService 在 ad-hoc / 非标准路径下可能需要在“系统设置 → 通用 → 登录项”手动批准。

---

## 8. 故障排查

按顺序检查（菜单栏 → 手势测试页面）：

1. **达芬奇是否在前台，主窗口是否可见？**
   最小化/移出屏幕时工具会正确拒绝工作。菜单栏状态会显示“后台”或“未找到主窗口”。
2. **区域判定是否“有效”？**
   显示“光标不在剪辑时间线区域”时，重新校准；确认鼠标在时间线片段/标尺上。
3. **注入权限是否“已授权”？**
   `注入权限 未授权` 说明“系统与 App 保护覆盖”没生效。重新移除/添加最终 App，选“绕过系统保护”。
4. **活动触点是否为 2？**
   1 指不会触发；确认使用双指张开/捏合，不是单指拖拽。
5. **已发送事件是否增长？**
   增长但达芬奇不动：检查达芬奇是否接受 Option+滚轮（手动按住 Option 双指滚动应能缩放）；或切换“缩放实现方式”。
6. **灵敏度是否过低/过高？**
   菜单栏滑杆或设置窗口调整；1.0.1 默认 0.6× / 120px / 平滑 50%。
7. **诊断日志**
   `~/Library/Application Support/ResolveTouch/diagnostics.log`
   只记录时间、触点数、距离、增量、门控原因，不记录文本或原始坐标。

---

## 9. 构建

```bash
cd resolve-touch
./build.sh
```

产物：

```
dist/Resolve Touch.app
dist/ResolveTouch-1.0.1.zip
```

运行测试：

```bash
scripts/test.sh
```

> 构建会重新生成 ad-hoc 签名，macOS 会把新 App 视为新二进制，需要重新授权。
> 本机最终版本已安装并授权，**不要再次构建后直接替换**，否则需要重新走权限流程。

构建环境：Xcode 27.3 / Swift 6.4.4 / macOS 27.3 SDK。`build.sh` 使用 `--disable-sandbox`，因为当前环境禁止 SwiftPM 自身的 sandbox；普通机器可去掉该参数。

---

## 10. 卸载

1. 菜单栏 → **退出 Resolve Touch**
2. 删除应用：

```bash
rm -rf "/Applications/Resolve Touch.app"
```

3. 删除设置与日志：

```bash
rm -rf "$HOME/Library/Application Support/ResolveTouch"
```

4. 系统设置 → 通用 → 登录项：移除 Resolve Touch（如果启用过）
5. 系统设置 → 隐私与安全性 → 系统与 App 保护覆盖：移除 Resolve Touch
6. 如授予过辅助功能，也在“辅助功能”列表中移除

卸载后不会留下后台进程、登录项或系统级修改。

---

## 11. 隐私与安全

- 无网络代码、无账号、无遥测
- 不读取、不记录键盘输入或文本
- 诊断日志只包含手势数值、窗口/区域状态、权限状态
- 不修改达芬奇程序、工程、素材、快捷键预设
- 不修改系统触控板设置，不关闭 SIP，不绕过 TCC
- 只申请实际需要的权限：
  - 系统与 App 保护覆盖（发送缩放事件）
  - 辅助功能（可选，读取页面标签）
  - 不需要输入监控、屏幕录制

---

## 12. 目录结构

```
resolve-touch/
├── Package.swift
├── build.sh
├── scripts/
│   ├── test.sh
│   ├── make_icon.py
│   └── ...
├── Sources/
│   ├── ResolveTouchCore/       # 纯逻辑，可单测
│   │   ├── PinchProcessor.swift
│   │   ├── OutputPlanner.swift
│   │   ├── RegionMath.swift
│   │   └── Settings.swift
│   └── ResolveTouchApp/        # AppKit + SwiftUI
│       ├── AppDelegate.swift
│       ├── GestureController.swift
│       ├── MultitouchSource.swift
│       ├── OutputEngine.swift
│       ├── ResolveTracker.swift
│       ├── ResolvePageDetector.swift
│       ├── CalibrationController.swift
│       ├── DiagnosticsWindowController.swift
│       ├── SettingsWindowController.swift
│       ├── StatusMenuController.swift
│       ├── Permissions.swift
│       └── ...
├── Tests/ResolveTouchCoreTests/
├── Resources/
├── docs/
└── dist/
```

---

## 13. 许可证

MIT License，见 [`LICENSE`](LICENSE)。

---

## 14. 版本

**1.0.1**（2026-12-13）

- 1.0.1：默认改为像素滚轮 + 合成 Option，手感明显更顺滑；修复多显示器窗口选择；键盘回退默认对齐 Premiere 的 `=` / `-`
- 1.0.0：首个可运行版本：连续双指捏合 → 达芬奇时间线缩放
- 菜单栏、校准、诊断、设置、权限引导
- 修复：macOS 27 Dock 全屏窗口导致所有手势被误门控
- 修复：达芬奇最小化/移出屏幕时无提示
- 已验证：真实触控板、最终用户实机缩放
