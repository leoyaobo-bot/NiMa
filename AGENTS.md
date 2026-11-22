# 快乐马项目约定

- 2026-11-13：PDF 转换全程离线，首次使用也无需下载。构建 8 起，转换组件随可独立安装的 PDFConversion.hhplugin 一起交付。其他功能有联网需求时按功能另议。
- 2026-11-20：产品名称改为「快乐马」。使用 `./scripts/build.sh` 构建 `build/快乐马.app`，需要 DMG 时运行 `./scripts/package-dmg.sh`。清理构建产物时保留 `Resources/OfflineOffice.dmg` 与 `Resources/LegacyOffice.dmg`。
- 2026-11-13：新增或调整界面前阅读 [DESIGN.md](DESIGN.md)，沿用其中的 macOS 控件、布局、主操作和状态规则。
