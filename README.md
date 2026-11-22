# 快乐马

[English](README.en.md)

快乐马是一个 macOS 菜单栏工具平台，面向日常办公和文件处理。点击菜单栏图标即可使用已启用的工具。当前提供 PDF转换工具和防止休眠，支持简体中文、英文及系统浅色和深色外观。

## 选择版本

| 版本 | 如何使用 |
| --- | --- |
| [v0.1.3 安装包](https://github.com/leoyaobo-bot/NiuMa/releases/tag/v0.1.3) | 下载 DMG，将快乐马拖入「应用程序」并启动。这个版本的菜单内置两款工具。 |
| 当前源码（宿主构建 14） | 按下方步骤构建插件平台，从「插件管理」按需安装工具。当前市场读取本地签名目录，可断网使用。 |

两者均适用于 Apple 芯片 Mac，要求 macOS 15 或更高版本。

## 安装和管理插件

1. 打开「快乐马 → 插件管理 → 插件市场」。如果市场文件和 App 分开放置，点「选择市场目录…」，选择包含 `catalog.json` 和插件包的文件夹。
2. 点击「安装」或「更新」。处理期间按钮置灰并显示进度指示，成功后显示「✓ 已安装」。也可以通过「从文件安装…」选择单个签名的 `.hhplugin` 包。完成后无需重启快乐马。
3. 在「已安装」中启用或停用工具，点「查看授权」逐项开启或关闭权限，从「…」菜单卸载。市场显示可安装的版本，已安装页显示本机的版本，两处都列出作者和对应安装包大小。

| 插件 | 用途 |
| --- | --- |
| PDF转换工具 | 选择或拖入一份 PDF、DOC、DOCX、PPT、PPTX、TXT、PNG、JPG 或 JPEG 文件。在缩略图中选页，预览文字水印或时间戳，按原顺序导出为普通或扫描型 PDF。转换组件随插件提供，首次使用也可离线。 |
| 防止休眠 | 打开菜单里的开关可阻止 Mac 因闲置而休眠或熄屏。关闭开关或退出快乐马即可恢复系统原有行为。 |

首次使用时，快乐马会询问是否允许该插件处理所选文件或控制空闲休眠。这两款插件均无需 macOS 辅助功能权限。

## 从源码开始

安装 Xcode Command Line Tools 后，在工程根目录执行：

```sh
./scripts/build.sh
```

打开 `build/快乐马.app`，在「从文件安装…」中选择同目录的 `KeepAwake.hhplugin`，即可试用防止休眠。示例包含在仓库中。

维护者构建完整本地市场时，还需 Python 3、OpenSSL 3、与宿主信任公钥匹配的发布者签名密钥，以及单独提供的 `Resources/OfflineOffice.dmg` 和 `Resources/LegacyOffice.dmg`。配置好 `NIUMA_PLUGIN_SIGNING_KEY` 和 `NIUMA_OPENSSL` 后运行：

```sh
./scripts/build-pdf-plugin.sh
python3 scripts/build-market.py build --key "$NIUMA_PLUGIN_SIGNING_KEY" --openssl "$NIUMA_OPENSSL"
./scripts/test-market.sh build
./scripts/test-pdf.sh
```

宿主默认使用临时签名，可通过 `NIUMA_SIGN_IDENTITY` 指定签名身份。`./scripts/test-plugins.sh` 验证示例的安装、更新、授权与卸载。想制作自己的插件，请从[插件开发指南](docs/plugins/README.md)开始。
