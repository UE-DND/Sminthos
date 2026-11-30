<div align="center">

<img src=".github/assets/sminthos-icon.svg" width="108" />

# Sminthos

在 macOS 上直接配置 Asus 鼠标

![mockup](.github/assets/mockup.png)

</div>

> [!NOTE]
> 1. Sminthos 仅面向 Apple Silicon（`arm64`）架构的 Mac，最低系统要求为 **macOS 15**。
> 2. Sminthos 的大部分核心功能基于 [G-Helper](https://github.com/seerge/g-helper) 的逆向实现。

## 日常使用

- 首次安装时打开 DMG，将 Sminthos 拖到「应用程序」文件夹后启动。[下载最新版本](https://github.com/UE-DND/Sminthos/releases/latest)
- 通过 USB 线或 2.4 GHz 接收器连接鼠标。唤醒鼠标后，在「设备」菜单选择「扫描设备」（⇧⌘R）。选中鼠标后，可以用「读取鼠标设置」（⌘R）重新读取当前板载配置。
- 在「按键」页点击示意图标注可定位到对应的映射。使用组合键前，请在 Sminthos 的「设置 → 组合键」中授权发送按键。设置组合键后，关闭窗口时 Sminthos 会在菜单栏继续运行。退出应用后，组合键停止工作。
- 如果设备读取失败，可选择「重试读取」或「帮助 → 复制诊断信息」。需要反馈问题时，打开「帮助 → 反馈问题」。
- 在「设置 → 关于」检查更新。应用默认在启动时和运行时每天检查一次，发现新版后会在这里提示。点击「下载并安装」后，应用会验证更新、安装并重启。已有用户需手动安装一次首个支持应用内更新的版本。如果升级后组合键或设备访问权限失效，请在 macOS 系统设置中重新授权。

## 从源码构建

- 搭载 Apple Silicon 的 Mac，系统版本为 macOS 15 或更高
- Xcode（支持 Swift 6）

使用 `xcodebuild` 构建 `Sminthos` 应用：

```bash
xcodebuild -project Sminthos.xcodeproj -scheme Sminthos -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/xcode build
```

在仓库根目录运行 `swift test` 验证鼠标协议和 HID 模块。要运行应用测试，将上方命令末尾的 `build` 换成 `test`。

## 发版

在 `master` 上准备版本号后发布对应的 `vX.Y.Z` tag。发版工作流使用 `SPARKLE_ED25519_PRIVATE_KEY` Actions Secret 签名并验证 `Sminthos-X.Y.Z-arm64.dmg` 和 `appcast.xml`，将两者与 `SHA256SUMS.txt` 一起发布。首次安装与应用内更新使用同一个 DMG。维护者应使用 Sparkle 的 `generate_keys --account org.ghelpermouselab.app -x <文件路径>` 将私钥导出到受保护的位置并离线备份。丢失该密钥后，现有安装需要手动更新才能信任新的密钥。

## 隐私政策

检查或下载更新时，应用会向 GitHub 请求发布信息或更新包。应用不会发送系统资料、鼠标设置或使用数据。可在「设置 → 关于」关闭自动检查。

## 免责声明

“Asus”、“ROG”、“TUF”及“Armoury Crate”均为华硕电脑股份有限公司（AsusTek Computer, Inc.）的商标，归其所有。本人对上述商标或华硕电脑股份有限公司旗下的任何资产均不主张任何权利；在此使用仅出于提供信息的目的。

本软件按“原样”提供，不附带任何明示或暗示的保证，包括但不限于适销性、特定用途的适用性以及不侵权的保证。若不当使用本软件，可能会导致系统不稳定或发生故障。
