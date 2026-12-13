# Resolve Touch 1.0.1

手感优化版：默认从“行滚轮档位”切换为更细的“像素滚轮 + 合成 Option”，并修复多显示器窗口选择。

## 主要变化

- **更顺滑**：默认 `pixelOptionKey`，像素级滚轮，90Hz 上限，比行滚轮每格跳动细得多
- 默认参数：灵敏度 0.6×、基础增益 120px、平滑度 50%、启动阈值 1.2%
- **多显示器修复**：优先使用鼠标所在的达芬奇窗口；第二显示器无标题窗口也能正确识别
- 设置窗口在切回达芬奇时自动隐藏，不再挡住时间线
- 键盘回退默认对齐 Premiere 的 `=` / `-`；主路径仍是 Option+滚轮，不依赖键盘预设

## 安装 / 升级

1. 下载 `ResolveTouch-1.0.1.dmg`，把 `Resolve Touch.app` 拖到“应用程序”
2. macOS 27.3 需要：系统设置 → 隐私与安全性 → **系统与 App 保护覆盖** → 添加 App → **绕过系统保护**
3. 达芬奇剪辑页 → 菜单栏 Resolve Touch → 重新校准时间线区域
4. 鼠标放在时间线上，双指张开/捏合

> 升级会替换二进制，macOS 会要求重新授权一次。

## 已知限制

- 达芬奇内部缩放仍是离散的；像素模式已明显更细，但达不到原生触控板完全无级
- 如果仍觉得生硬：降低灵敏度/基础增益，或提高平滑度；也可在设置里切回行滚轮对比
- 未公证，Gatekeeper 拦截时可右键“打开”或 `xattr -dr com.apple.quarantine`

## 校验

- 二进制 SHA-1：`a093d1ab0ebdba2edeaed304c709391712ec7299`
- 测试报告：https://github.com/zacharyli001/resolve-touch/blob/main/docs/TEST-REPORT.md
- 权限说明：https://github.com/zacharyli001/resolve-touch/blob/main/docs/PERMISSIONS.md
