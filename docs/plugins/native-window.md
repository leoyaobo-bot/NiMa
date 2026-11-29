# 用自己的 macOS 窗口应用制作 .phk

需要 Apple 芯片、macOS 15 或更高版本，以及快乐马本地构建 22 或更新的兼容版本。使用本版本随附的 SDK/phk.py、Python 3 和 OpenSSL 3。窗口和功能代码在作者自己的工程中实现。

1. 运行 `python3 phk.py init MyTool --native-window`。保留生成的 UUID，在 manifest.json 填写中英文名称、描述、作者与构建号。
2. 用自己的工具链构建普通 macOS .app。将 Info.plist 的 CFBundleIdentifier 设为 `local.niuma.plugin.<上述小写 UUID>`，CFBundleExecutable 设为 `PluginApp`，将入口放在 Contents/MacOS/PluginApp。首次运行需要的资源放在 Contents/Resources 中，签名须在资源齐备后进行。本地自测可用 `codesign --force --sign - Tool.app`。
3. 运行 `python3 phk.py pack MyTool MyTool-1.phk --app Tool.app`。打包器使用作者自己的 Ed25519 密钥，默认存放于 ~/.happyhorse/author.pem；也可以用 --key 指定已有密钥。保存好私钥供后续更新使用。
4. 在快乐马「设置 → 应用管理 → 从文件安装…」选包，核对作者和用途。首次从菜单打开时，用户确认允许运行。原生窗口按普通 macOS 应用权限运行，可访问文件及网络，系统隐私授权仍由 macOS 管理。关窗退出后可撤销运行授权、停用、升级或卸载。
5. 更新时保留 UUID、作者签名密钥和可执行入口，增加 build，再次打包导入。以前以其他发布者身份分发的工具使用新的 UUID 独立安装。

当前支持一个可执行入口及最多 256 个普通文件。每个文件最多 256 MiB，合计最多 512 MiB。包内路径使用 ASCII 字母、数字、点、横线、下划线和目录分隔符。不要使用隐藏文件、符号链接或依赖可执行权限的附带程序；外部转换引擎可放在随包提供的只读资源镜像中。打包保留已签名入口和资源，宿主校验清单签名、文件哈希和 macOS 代码签名。作者名由作者填写，后续更新按公钥验证归属。

本机试装通过后，可按投稿规则提交原生窗口 .phk。构建 24 起支持通过市场安装和更新。
