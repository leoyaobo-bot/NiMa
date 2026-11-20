# 快乐马

[English](README.en.md)

快乐马是一款面向日常办公和文件处理的 macOS 菜单栏工具，提供离线 PDF 转换、防止休眠和状态栏图标管理。

## 安装与使用

适用于运行 macOS 15 或更新版本的 Apple 芯片 Mac。从 [GitHub Releases](https://github.com/leoyaobo-bot/NiuMa/releases) 下载 DMG，将「快乐马」拖到「应用程序」后启动。点击菜单栏里的快乐马图标打开工具面板。

界面跟随系统语言和浅色、深色外观，支持简体中文和英文。

### PDF转换工具

- 支持 PDF、DOC、DOCX、PPT、PPTX、TXT、PNG、JPG 和 JPEG。一次导入一份文件，可点击选择或拖入。
- 在预览中选择页面，按原文档顺序导出为一份普通 PDF 或扫描型 PDF。文字水印和时间戳可实时预览。
- 转换组件随 App 提供，首次也可离线转换，无需另装 Office。

### 防止休眠

开启后防止 Mac 因空闲进入休眠或熄屏。关闭开关或退出快乐马后，恢复系统原有行为。

### 状态栏管理

- 首次点击「启用辅助功能」，在系统设置中授权。快乐马会自动复检并加载图标列表。
- 点击图标收起或恢复。在线应用显示原色图标，离线项置灰，红色标记表示已收起。
- 快乐马记住已收起的项目，退出时尝试恢复系统菜单栏，再次启动时按已保存的配置收起。
- 支持范围取决于 macOS 和应用提供的菜单栏开关。当前测试中，Codex 主图标和搜狗自己的图标未能可靠收起。

## 本地构建

需要 Apple Command Line Tools，以及单独提供的两个离线组件，请放在 `Resources/OfflineOffice.dmg` 和 `Resources/LegacyOffice.dmg`。源码仓库不包含组件二进制。

```bash
./scripts/build.sh
./scripts/test-pdf.sh
./scripts/package-dmg.sh
```

构建产物位于 `build/`。默认使用临时签名，可通过 `NIUMA_SIGN_IDENTITY` 指定签名身份。对外正式分发前，请核对 Developer ID 签名和 Apple 公证。
