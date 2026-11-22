# 快乐马

[English](README.en.md)

快乐马是一款面向日常办公和文件处理的 macOS 菜单栏工具，提供离线 PDF 转换和防止休眠。

## 安装与使用

适用于运行 macOS 15 或更新版本的 Apple 芯片 Mac。从 [GitHub Releases](https://github.com/leoyaobo-bot/NiuMa/releases) 下载 DMG，将「快乐马」拖到「应用程序」后启动。点击菜单栏里的快乐马图标打开工具面板。

菜单提供「PDF转换工具」「防止休眠」和「退出」。这两项工具均无需辅助功能授权。界面支持简体中文和英文，并跟随系统的浅色或深色外观。

### PDF转换工具

- 支持 PDF、DOC、DOCX、PPT、PPTX、TXT、PNG、JPG 和 JPEG。一次导入一份文件，可点击选择或拖入。
- 在预览中选择页面，按原文档顺序导出为一份普通 PDF 或扫描型 PDF。文字水印和时间戳可实时预览。
- 转换组件随 App 提供，首次也可离线转换，无需另装 Office。

### 防止休眠

开启后防止 Mac 因空闲进入休眠或熄屏。关闭开关或退出快乐马后，恢复系统原有行为。

## 插件开发

插件平台处于设计阶段。想为快乐马制作工具的作者，可以从[插件开发指南与字数统计示例](docs/plugins/README.md)了解拟定的接入、分享和上架流程。

## 本地构建

需要 Apple Command Line Tools，以及单独提供的两个离线组件，请放在 `Resources/OfflineOffice.dmg` 和 `Resources/LegacyOffice.dmg`。源码仓库不包含组件二进制。

```bash
./scripts/build.sh
./scripts/test-pdf.sh
./scripts/package-dmg.sh
```

构建产物位于 `build/`。默认使用临时签名，可通过 `NIUMA_SIGN_IDENTITY` 指定签名身份。对外正式分发前，请核对 Developer ID 签名和 Apple 公证。
