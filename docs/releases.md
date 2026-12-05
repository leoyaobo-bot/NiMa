# 快乐马客户端发布

主仓库：[leoyaobo-bot/NiMa](https://github.com/leoyaobo-bot/NiMa)。源码、版本标签、Release 附件与签名更新清单统一放在这里。第三方应用市场仍由 NiuMaStore 管理。

## 构建与版本

1. 在 `Config/NiuMa.plist` 递增版本与构建号，在 `Config/releases/` 写中英文更新说明，记录源码提交。
2. 正式渠道用 `NIUMA_UPDATE_CHANNEL=stable`，测试渠道用 `NIUMA_UPDATE_CHANNEL=test`。分别指定独立的 `NIUMA_BUILD_DIR` 运行 `scripts/build.sh` 和 `scripts/package-dmg.sh`。
3. 更新器会核对应用内的渠道。正式和测试 DMG 必须分别构建或在已验证资源副本中调整渠道并重新签名，不可只修改更新清单的渠道。
4. 运行宿主包检查及与改动相关的测试，再验证实际安装包、版本、渠道和 SHA-256。当前未公证的测试签名包不应描述为已通过 Developer ID 公证。

## 发布顺序

1. 在 NiMa 创建 Release：正式标签 `v版本` 并设为 Latest；测试标签 `v版本-test` 并标为预发布。标签应指向与该安装包相符的源码提交；不替换已发布的同版本安装包。
2. 上传 DMG，匿名回下载并核对 SHA-256。
3. 为目标渠道生成 manifest：`schema=1`，`channel=stable` 或 `test`，release 包含 `version`、`build`、`minimumBuild`、`notes`（zh-Hans/en）、`downloadURL` 和 `sha256`。主仓库两个渠道的下载地址均直接使用对应附件的 `https://github.com/leoyaobo-bot/NiMa/releases/download/…` 地址。改名前仅识别旧地址的开发副本需手动安装 0.1.9。
4. 使用 `scripts/sign-client-feed.swift` 和 `Sources/ClientRelease.swift` 编译签名工具。通过现有登录钥匙串的 Happy Horse Client Update Feed / ed25519-v1 密钥签名，不导出或更换私钥。签名命令是 `sign-feed sign 渠道 manifest.json 输出.json`。
5. 只更新 NiMa 的对应 `channels/stable.json` 或 `channels/test.json`。先上传附件，再改清单；以当前文件 SHA 做并发检查。建议更新应使目标用户构建号不低于 `minimumBuild`；不要因发布新版而自动抬高这个门槛。
6. 匿名读取实际 main 分支清单，用宿主公钥验签，验证版本门槛及下载摘要。GitHub Raw 存在约五分钟缓存，固定提交地址的新清单正确不代表 main 地址已刷新。

## 旧客户端兼容镜像

已发布的 0.1.8 及更早客户端，内嵌的清单地址和下载地址白名单均指向 HappyHorse-Releases，无法通过只改服务器清单切换仓库。

在仍支持这些客户端时，每次发版还需：

1. 把 NiMa 对应的同一份 DMG 上传到 HappyHorse-Releases 的兼容 Release。
2. 从主清单复制 manifest，只把 `downloadURL` 改为 HappyHorse-Releases 对应附件地址，保持版本、构建、门槛、说明和 SHA-256 一致；用同一密钥重新签名。
3. 更新 HappyHorse-Releases 的对应渠道清单，回读验签和下载验证。不要直接复制带 NiMa 下载地址的签名清单，否则旧客户端会拒绝。

主仓库迁移后的源码改用 NiMa 更新源，并接受新仓库地址、既有签名清单中的 NiuMa 地址及 HappyHorse-Releases 兼容镜像地址。已发布的 0.1.8 包保持原字节，其旧更新源继续通过兼容镜像工作。旧仓库不承担独立主发版入口，不删除或归档，以便继续推送兼容更新。

## 0.1.8 迁移记录

NiMa 的 `v0.1.8` 为正式版、`v0.1.8-test` 为测试版，分别复制原已验证的构建 25 安装包。版本说明来自 Config/releases/0.1.8.md。旧仓库的两份渠道清单及安装包保留，避免改变现有客户端行为。更新源迁移代码位于 main，供后续版本构建；不追改 v0.1.8 标签的程序行为。
