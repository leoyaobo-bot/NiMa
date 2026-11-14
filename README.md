# 牛马助手

[English](README.en.md)

牛马助手是一个面向日常办公和文件处理的 macOS 菜单栏工具助手。目前主要提供离线 PDF 转换，支持选页导出和文字水印。

## 安装与使用

适用于运行 macOS 15 或更新版本的 Apple 芯片 Mac。

打开 DMG，把「牛马助手」拖到「应用程序」，然后手动启动。点击菜单栏的马头图标，选择「PDF 工具」。

- 支持 PDF、DOC、DOCX、PPT、PPTX、TXT、PNG、JPG 和 JPEG。一次导入一份文件，可点击选择或拖入。
- 可以在预览中选页，并按原文档顺序导出为一份 PDF。支持普通 PDF、扫描型 PDF 和实时预览文字水印。
- 转换组件随 App 提供，首次也可离线转换，无需另装 Office。界面跟随系统语言和浅色／深色外观，支持简体中文和英文。

## 本地构建

需要 Apple Command Line Tools，以及单独提供的两个离线组件，请放在 `Resources/OfflineOffice.dmg` 和 `Resources/LegacyOffice.dmg`。源码仓库不包含组件二进制。

```bash
./scripts/build.sh
./scripts/test-pdf.sh
./scripts/package-dmg.sh
```

构建目录为 `build/`。打包脚本生成供本机验证的 DMG。面向客户分发前需要完成 Developer ID 签名和 Apple 公证。
