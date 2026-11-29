# 快乐马

[English](README.en.md)

**用 AI 做一个合你心意的小工具，放进 Mac 菜单栏，天天用。**

快乐马是一个 macOS 菜单栏里的第三方应用平台。你可以从应用市场安装别人做好的工具，也可以用平时熟悉的 AI 编程助手做一个自己的。一个工具可以小到只有一个开关，也可以有完整的操作窗口。做好后可以留给自己用，觉得别人也用得上，再分享给他们。

## 从一个你想解决的小问题开始

比如，你开会投屏时，总要时不时碰一下鼠标，让屏幕保持亮着。你可以这样跟 AI 说：

> @NiuMaStore 帮我做一个投屏时用的开关，放在快乐马菜单里。打开后，即使我一小时都不碰电脑，屏幕也要一直亮着。关掉后，恢复我原来的休眠设置。先让我看看这个开关的原型。

打开快乐马的 **设置 → 快速接入**，把第一步的安装指令复制给你的 AI 编程助手，让它装好 NiuMaStore 技能。第二步的示例可以直接改成你的想法，点 **复制给 AI**，发给同一个助手。

看过原型后，你可以接着说「给我加一个 30 分钟后自动关闭的选项」。等操作合你心意，再让 AI 实现并打包。把生成的 **`.phk` 文件拖进「应用管理」**，确认安装，就能从快乐马菜单打开你自己的工具。想改时，继续告诉 AI，装上它打包的新版本即可。

## 也可以直接用别人做好的工具

在 **设置 → 应用管理 → 应用市场** 搜索并安装。快乐马本体只包含平台，你用到哪个工具，就装哪个。

| 市场里的应用 | 装好后可以做什么 |
| --- | --- |
| 禁止休眠 | 开会投屏前，点开菜单里的开关，电脑空闲时也能保持亮屏。会后关掉，恢复原来的休眠设置。 |
| PDF转换工具 | 把 Word、PowerPoint 文件或图片拖进转换窗口，预览、选页、加水印，再导出 PDF。安装后断网也能转换。 |

工具有新版时，可以在市场里更新。在 **应用管理 → 已安装** 可以查看授权、停用或卸载单个工具。[浏览 NiuMaStore 应用目录](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/apps)

## 让有同样需要的人也能用上

你可以直接把签名的 `.phk` 文件发给同事，对方拖进快乐马就能安装。想让更多人找到它，可以在「快速接入」展开可选的第三步，请 AI 用**你自己的 GitHub 账号**向 NiuMaStore 投稿。通过审核并上架后，其他人就能从应用市场安装，你也可以用同一作者身份提交新版。[投稿入口](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/submissions)

## 给应用作者和平台开发者

- **做自己的应用。** 在独立工程里编写功能，把代码和资源一起打成 `.phk`。快乐马支持离线网页工具、原生菜单开关和原生窗口应用。接入已有工具也沿用这套方式，无需修改快乐马源码。[NiuMaStore 技能](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/skill/niuma-app) · [作者指南](docs/plugins/quick-start.md) · [原生窗口接入](docs/plugins/native-window.md)
- **维护快乐马本体。** 本仓库维护菜单栏、设置、应用安装与运行、授权和更新。两款示例工具由独立工程维护。使用本文中的两款市场应用需要快乐马**构建 24 或更高版本**。

在配备 Apple 芯片、运行 macOS 15 或更高版本的 Mac 上，安装 Xcode Command Line Tools 后，从本目录构建并检查平台包：

```sh
./scripts/build.sh
bash scripts/test-host-bundle.sh
```

生成的应用在 `build/快乐马.app`。快乐马启动时检查客户端更新；有新版时，点击菜单面板「设置」旁的上箭头即可下载、校验、安装并重新打开。请从可写入的目录运行应用。[客户端发布记录](https://github.com/leoyaobo-bot/HappyHorse-Releases/releases)

<details>
<summary>平台测试渠道与分发</summary>

默认构建使用正式更新渠道。用 `NIUMA_UPDATE_CHANNEL=test ./scripts/build.sh` 构建测试渠道版本。对外分发时，使用 `NIUMA_SIGN_IDENTITY` 指定 Developer ID Application 签名身份，再以相同身份和已配置的钥匙串公证描述文件 `NIUMA_NOTARY_PROFILE` 运行 `./scripts/package-dmg.sh`。

</details>
