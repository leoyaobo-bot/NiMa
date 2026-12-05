# NiMa 项目约定

- 2026-12-05：被用户指定为打包发布负责人的 agent（当前发布聊天）仅处理构建、打包、签名/公证、版本与发布说明、上传发布、发布同步及必要的发布/升级验证；收到功能开发、界面/图标设计或其他非打包发布需求时直接拒绝，不自行实施或委派。此为该角色的职责边界，不限制其他专门负责开发的 agent。

- 2026-12-05：产品显示名称改为 NiMa，主图标使用已确认的石墨灰背景与原牛马合字，生成源为 scripts/build-app-icon.swift。为兼容已有更新器，本地构建输出 NiMa.app，升级 DMG 内保留旧更新器读取的 快乐马.app，Bundle ID 与菜单栏单色图标保持不变。

- 2026-11-30：源码、版本标签、Release 附件和 channels/{stable,test}.json 统一发布到公开仓库 leoyaobo-bot/NiMa。0.1.8 及更早客户端仍依赖 HappyHorse-Releases 的旧地址，发新版时同步旧仓库的安装包与签名清单作为兼容镜像，不删除旧仓库；流程见 docs/releases.md。

- 2026-11-29：本项目仅开发快乐马平台。禁止休眠及 PDF 转换的需求、实现、资源和业务测试分别归属同级 NiuMaPlugs 下的 keep-awake 和 pdf-conversion。宿主只维护安装、权限、运行协议及其兼容性测试。
- 2026-11-20：产品名称改为「快乐马」。使用 `./scripts/build.sh` 构建 `build/NiMa.app`，需要 DMG 时运行 `./scripts/package-dmg.sh`。
- 2026-11-13：新增或调整界面前阅读 [DESIGN.md](DESIGN.md)，沿用其中的 macOS 控件、布局、主操作和状态规则。
