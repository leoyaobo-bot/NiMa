# 快乐马项目约定

- 2026-11-30：源码、版本标签、Release 附件和 channels/{stable,test}.json 统一发布到公开仓库 leoyaobo-bot/NiuMa。0.1.8 及更早客户端仍依赖 HappyHorse-Releases 的旧地址，发新版时同步旧仓库的安装包与签名清单作为兼容镜像，不删除旧仓库；流程见 docs/releases.md。

- 2026-11-29：本项目仅开发快乐马平台。禁止休眠及 PDF 转换的需求、实现、资源和业务测试分别归属同级 NiuMaPlugs 下的 keep-awake 和 pdf-conversion。宿主只维护安装、权限、运行协议及其兼容性测试。
- 2026-11-20：产品名称改为「快乐马」。使用 `./scripts/build.sh` 构建 `build/快乐马.app`，需要 DMG 时运行 `./scripts/package-dmg.sh`。
- 2026-11-13：新增或调整界面前阅读 [DESIGN.md](DESIGN.md)，沿用其中的 macOS 控件、布局、主操作和状态规则。
