# Resolve Touch 1.0.0

macOS 菜单栏工具：用 MacBook 触控板或 Apple Magic Trackpad 双指捏合，连续缩放 DaVinci Resolve 时间线。

## 安装

1. 下载 `ResolveTouch-1.0.0.dmg`，打开后把 `Resolve Touch.app` 拖到“应用程序”。
2. 首次启动会提示授予权限。macOS 27.3 需要：
   - 系统设置 → 隐私与安全性 → **系统与 App 保护覆盖**
   - 添加 Resolve Touch，选择 **“绕过系统保护 / Override System Protections”**，逐项确认并允许
3. 打开达芬奇剪辑页面，菜单栏 Resolve Touch → **重新校准时间线区域**，框住时间线标尺与轨道，按 Return。
4. 鼠标放在时间线上，双指张开/捏合。

## 说明

- 默认缩放路径是“合成 Option + 行滚轮”，对应达芬奇官方手册第 853 页的 Option+滚轮时间线缩放。
- 不修改达芬奇的 Premiere Pro 键盘预设，不依赖键盘快捷键。
- 行滚轮是离散档位，建议从 **灵敏度 0.5×、基础增益 80px** 开始。
- 应用为 ad-hoc 签名，未公证；如被 Gatekeeper 拦截，可右键“打开”，或执行：

  ```bash
  xattr -dr com.apple.quarantine "/Applications/Resolve Touch.app"
  ```

## 校验

- 二进制 SHA-1：`a7d23821453df791f8094d4b4b6c022a632c4364`
- 详细测试与限制：[docs/TEST-REPORT.md](https://github.com/zacharyli001/resolve-touch/blob/main/docs/TEST-REPORT.md)
- 权限说明：[docs/PERMISSIONS.md](https://github.com/zacharyli001/resolve-touch/blob/main/docs/PERMISSIONS.md)
- 功能与键位评估：[docs/ROADMAP.md](https://github.com/zacharyli001/resolve-touch/blob/main/docs/ROADMAP.md)

## 已知限制

- 每次重新编译/替换 App 会改变签名，需要重新授权。
- 达芬奇 Qt 界面在本机未通过 AX 暴露页面标签，实际使用区域保护。
- 未在最终二进制上逐项复测监视器、第三方应用、快编/Fairlight、多显示器等场景。
