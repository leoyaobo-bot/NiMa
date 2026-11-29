# 让 AI 做一个能装进快乐马的工具

离线网页、原生菜单开关（如防止休眠）和原生窗口（如 PDF 转换）均可投稿。原生应用在快乐马构建 24 起可从市场安装或更新；审核者在 macOS 上核对源码、权限、签名及实机试装结果。

这条路线适合整理清单、字数统计、计算器等**离线单页工具**。作者写自己的 HTML、CSS 和 JavaScript；快乐马负责打开窗口、验证签名和管理应用。本轮兼容客户端是 **macOS 15+、Apple 芯片、构建 20**，由维护者在本机提供。公开构建 19 仍使用旧格式。

已有自己的 macOS 窗口应用或离线转换引擎？使用[构建 22 的原生窗口打包流程](native-window.md)。

本地测试版构建 21 还支持独立作者用 Swift 制作菜单开关，使用该构建配套的打包器即可生成 .phk。详见[原生开关开发与试装](native-switch.md)。

## 做自己的应用

从 [NiuMa-app/skill](https://github.com/leoyaobo-bot/NiuMaStore/tree/main/skill) 下载技能包，解压到独立的第三方应用工作区。然后告诉 AI：

> 请读取 niuma-app/SKILL.md，帮我做一个快乐马购物清单工具，去掉重复项，保留原来的顺序。先给我点点看。

已安装技能时，直接说“用 niuma-app 做……”即可。各工具的安装入口见公开目录的 README。确认交互后，AI 用随包打包器制作 .phk。下面是手动使用 SDK 的方式。

**在 Mac 上准备一次环境。** 使用 Python 3、Git 和 OpenSSL 3。已用 Homebrew 的作者可用 `brew install openssl@3` 安装 OpenSSL；若安装在自定义目录，通过 `PHK_OPENSSL` 指向可执行文件。新建空工作目录，然后执行：

```sh
git clone https://github.com/leoyaobo-bot/NiuMaStore.git
python3 NiuMaStore/sdk/phk.py init MyTool
```

初始工程会生成两个文件：

| 文件 | 需要做什么 |
| --- | --- |
| MyTool/index.html | 放入自己的完整网页，CSS 和 JS 均内联。可以先用初始化生成的页面试装。 |
| MyTool/manifest.json | 保留生成的 UUID；填写 `name`、`summary` 的 `zh-Hans` 和 `en` 两种语言，以及 `authorName`。名称最多 24 字、介绍 120 字、作者 32 字；`build` 从正整数 1 开始。 |

现在打包：

```sh
python3 NiuMaStore/sdk/phk.py pack MyTool MyTool-1.phk
```

成功时会打印安装包路径与作者指纹。首次打包会在本机创建个人签名身份，默认私钥位于 `~/.happyhorse/author.pem`，仅当前用户可读写。备份原工程和私钥，公开分享安装包即可。需要隔离不同作者身份时使用 `--key /安全目录/author.pem`，把私钥放在工程和 Git 仓库之外。

在快乐马「设置 → 应用管理 → 从文件安装…」选择自己的 .phk，确认名称和用途，随后从菜单打开应用。**在快乐马窗口**运行自己的验收用例，再关闭窗口，检查停用、重新启用与卸载。更新时沿用应用 ID 和同一私钥，把 build 加一，重新打包并导入；更换签名或使用相同构建号会被拒绝。

## 分享给其他人

1. 在 [NiuMaStore](https://github.com/leoyaobo-bot/NiuMaStore) 发起投稿。可以从自己的 Fork 提交 Pull Request，将新版本 .phk、可审阅的源文件、作者指纹、应用 ID、更新说明和两条试用步骤放入 `submissions/应用ID/`。登录你自己的 GitHub 账号并创建 PR；PR 顶部的 @用户名就是投稿人。首次上架、更新说明、提交新版或申请下架都从这个账号发起。作者不需要市场写权限。
2. 维护者从 GitHub 的 PR 记录核实投稿人的账号 ID，登记应用 ID 与签名公钥；后续申请对照首次记录审核。作者显示名可自定义。维护者审阅源文件与包内页面，在兼容客户端试装。通过后收录原签名包，并用市场身份签署 apps/catalog.json。当前为人工审核。更新时须保持原作者身份、递增 build，并说明变化。
3. 请另一位使用兼容客户端的人打开应用市场，重新打开市场，安装并运行你提供的用例。上架成功应能从市场下载、在快乐马窗口运行，并显示你自己的作者名。

**当前能力。** 该格式只接受单个自包含 HTML 页面（最多 512 KiB），签名封装最多 1 MiB。用户可以输入或粘贴文字，程序可在页面内计算和展示结果。没有宿主文件、终端、相机或网络授权接口。带引擎的工具使用上方的原生窗口入口。防止休眠等后台工具使用[原生菜单开关](native-switch.md)。

[打包工具](https://github.com/leoyaobo-bot/NiuMaStore/blob/main/sdk/phk.py)

可选图标放在**打包输入目录**，与 `manifest.json` 同级，文件名为 `icon.png`。使用正方形静态 PNG，建议 256×256，最长边 512 像素、文件最大 128 KiB。打包器自动将其纳入作者签名。带图标的包使用快乐马构建 23 或更高兼容版试装，面板和「已安装」离线显示同一张图；缺图使用默认图标。更新时替换或删除该文件并递增 `build`。
