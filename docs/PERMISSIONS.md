# 权限说明（macOS 27.3）

## 1. 为什么需要权限

应用要向 DaVinci Resolve 发送合成的 Option + 滚轮事件，这属于“控制其他 App”的行为。macOS 要求用户明确授权。

## 2. macOS 27.3 的权限拆分

从 macOS 27.3 beta 2 起，Apple 把原来的“设备控制与数据访问”拆分为：

1. **辅助功能 / Accessibility**
   - 用于辅助技术读取/控制界面
   - 本应用用它来读取达芬奇页面标签（可选）
2. **系统与 App 保护覆盖 / System & App Protection Override**
   - 用于控制其他 App
   - 本应用用它来发送缩放事件（必需）

来源：

- Apple Developer News: <https://developer.apple.com/news/?id=oqng0zjk>
- Apple 支持: <https://support.apple.com/zh-cn/149699>

## 3. 正确授权步骤

1. 打开 **系统设置 → 隐私与安全性 → 系统与 App 保护覆盖**
2. 如果列表里已有旧版 Resolve Touch，先用 **“−”** 删除
3. 点 **“+”**，选择 `/Applications/Resolve Touch.app`
   （或把 App 从 Finder 拖入列表）
4. 选择 **“绕过系统保护” / Override System Protections**
5. 逐项确认，最后点 **“允许系统与 App 保护覆盖”**
6. 按提示输入登录密码
7. 完全退出并重新打开 Resolve Touch

成功后，在手势测试页面应看到：

```
注入权限：已授权
```

应用内部对应 `CGPreflightPostEventAccess() == true`。

## 4. 辅助功能（可选）

如果需要更严格的页面保护：

1. 打开 **系统设置 → 隐私与安全性 → 辅助功能**
2. 添加并勾选 `/Applications/Resolve Touch.app`

作用：

- 应用尝试读取达芬奇页面标签（剪辑/快编/调色/Fusion/Fairlight/交付）
- 识别成功后，只在启用页面生效

本机达芬奇未通过 AX 暴露页面标签，因此该权限在本机不会让页面识别变成“已识别”；区域保护仍然有效。

## 5. 不需要的权限

- **输入监控**：不需要（MultitouchSupport 直接读取触点）
- **屏幕录制**：不需要
- **完全磁盘访问**：不需要
- **自动化 / Apple Events**：不需要

## 6. 重新编译后权限失效

应用使用 ad-hoc 签名。macOS 会把不同哈希的二进制视为不同应用，因此：

- 重新 `./build.sh`
- 或替换 `/Applications/Resolve Touch.app`

之后需要：

1. 在“系统与 App 保护覆盖”中删除旧条目
2. 重新添加新 App
3. 重新完成“绕过系统保护”确认

这是 macOS 的机制，不是应用可以绕过的。

## 7. 如何检查权限

- 应用内：菜单栏 → 手势测试页面 → “权限与技术方案”
- 命令行（仅对本应用有效）：

```bash
codesign -dv "/Applications/Resolve Touch.app"
```

应用日志：

```bash
grep "app launched" "$HOME/Library/Application Support/ResolveTouch/diagnostics.log" | tail -1
```

应看到：

```
ax=true post=true
```

## 8. 撤销权限

- 系统设置 → 隐私与安全性 → 系统与 App 保护覆盖 → 移除 Resolve Touch
- 系统设置 → 隐私与安全性 → 辅助功能 → 移除 Resolve Touch（如果添加过）
- 退出应用并删除 `/Applications/Resolve Touch.app`

撤销后不会影响达芬奇本身，也不会留下后台进程。
