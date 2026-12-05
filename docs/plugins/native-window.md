# 用自己的 macOS 窗口应用制作 .phk

需要 Apple 芯片、macOS 15 或更高版本，以及快乐马本地构建 22 或更新的兼容版本。使用本版本随附的 SDK/phk.py、Python 3 和 OpenSSL 3。窗口和功能代码在作者自己的工程中实现。

1. 运行 `python3 phk.py init MyTool --native-window`。保留生成的 UUID，在 manifest.json 填写中英文名称、描述、作者与构建号。
2. 用自己的工具链构建普通 macOS .app。将 Info.plist 的 CFBundleIdentifier 设为 `local.niuma.plugin.<上述小写 UUID>`，CFBundleExecutable 设为 `PluginApp`，将入口放在 Contents/MacOS/PluginApp。首次运行需要的资源放在 Contents/Resources 中，签名须在资源齐备后进行。本地自测可用 `codesign --force --sign - Tool.app`。
3. 运行 `python3 phk.py pack MyTool MyTool-1.phk --app Tool.app`。打包器使用作者自己的 Ed25519 密钥，默认存放于 ~/.happyhorse/author.pem；也可以用 --key 指定已有密钥。保存好私钥供后续更新使用。
4. 在快乐马「设置 → 应用管理 → 从文件安装…」选包，核对作者和用途。首次从菜单打开时，用户确认允许运行。原生窗口按普通 macOS 应用权限运行，可访问文件及网络，系统隐私授权仍由 macOS 管理。关窗退出后可撤销运行授权、停用、升级或卸载。
5. 更新时保留 UUID、作者签名密钥和可执行入口，增加 build，再次打包导入。以前以其他发布者身份分发的工具使用新的 UUID 独立安装。

当前支持一个可执行入口及最多 256 个普通文件。每个文件最多 256 MiB，合计最多 512 MiB。包内路径使用 ASCII 字母、数字、点、横线、下划线和目录分隔符。不要使用隐藏文件、符号链接或依赖可执行权限的附带程序；外部转换引擎可放在随包提供的只读资源镜像中。打包保留已签名入口和资源，宿主校验清单签名、文件哈希和 macOS 代码签名。作者名由作者填写，后续更新按公钥验证归属。

本机试装通过后，可按投稿规则提交原生窗口 .phk。普通窗口构建 24 起支持市场安装和更新。托管窗口需要构建 27。

## 在 NiMa 菜单里运行自己的窗口工具

新工具和 GitHub 项目移植优先用这个模式。需要 NiMa 构建 27 或更高版本。先确认源码和依赖允许修改、再分发，保留许可声明。在独立作者工程里改应用，禁止修改 NiMa。下面的约定需要作者实现，打包器不会自动改写第三方程序。旧窗口工具可以保持原方式。

1. 在签名 **之前**，把下面两项放进应用的 `Contents/Info.plist` 字典，移除 `LSBackgroundOnly`。保留原有应用标识。按上文打包，打包器自动在作者签名中加入 `managedWindow: "1"`，不必另填清单。
2. 应用启动就展示窗口。使用 `NSApp.setActivationPolicy(.accessory)`，删除自建菜单栏图标、Dock 常驻、开机启动和后台更新入口。再次打开时把同一窗口恢复到前台。最后一个业务窗口关闭后正常退出。有未保存内容或正在下载时，先让用户决定是否退出。
3. 按下表改写路径，包括子进程、日志和第三方库。退出时停止并等待自己的辅助进程，卸载挂载卷。不要创建脱离父进程的服务。NiMa 在禁用、更新、卸载前请求正常退出。取消或超时会阻止继续操作，用户可稍后重试。

```xml
<key>NiMaManagedWindow</key><string>1</string>
<key>LSUIElement</key><true/>
```

在 Swift 中使用 `ProcessInfo.processInfo.environment["NIMA_DATA_DIR"]` 读取绝对路径，再用 `URL(fileURLWithPath: path, isDirectory: true)`。缺少路径就提示从兼容的 NiMa 打开，并停止启动。不要硬编码安装路径或读写 NiMa 的私有记录。

| 环境变量 | 放什么 | 卸载时 |
| --- | --- | --- |
| NIMA_DATA_DIR | 设置、应用数据库、历史 | 默认清除，可勾选保留 |
| NIMA_CACHE_DIR | 缓存、诊断日志 | 清除 |
| NIMA_COMPONENTS_DIR | 可替换的私有运行组件 | 清除 |
| NIMA_TEMP_DIR | 临时文件、挂载点 | 清除 |

更新沿用同一作者密钥、UUID 和托管模式，递增 build。目录跨版本稳定，数据迁移由作者负责。子进程继承或显式设置 TMPDIR 和各库缓存路径。用户下载、导出的成品始终保存到用户选择的外部目录，禁止放进安装或托管目录。不要给 NiMa 提交任意删除路径。原生应用以用户权限运行，这些约定不构成沙箱，也无法自动清理老版本在外部写过的文件。

试装时连续打开两次，确认只有一个进程、原窗口回到前台，Dock 和菜单栏没有新增图标。改一个设置，保存一个文件，更新后检查设置。让辅助进程运行，分别验证取消退出和正常卸载，核对辅助进程、缓存和组件清除，成品文件哈希不变。分别测试保留设置和默认删除。记录实际通过的项目及未测项目。

