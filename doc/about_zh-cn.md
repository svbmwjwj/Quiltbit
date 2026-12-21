# 关于 Quiltbit

## 开发缘由

Quiltbit 一开始并不是要做成独立的应用。我想为 qBittorrent 贡献一个 macOS 原生界面，于是提交了[一个 PR](https://github.com/qbittorrent/qBittorrent/pull/25263)。

一位维护者回复说，它不太可能被合并，并建议我开发自己的分支。于是就有了 Quiltbit。

## 特点

- BT 与 PT 都能用：BT 模式接受所有种子和磁力链接，私有种子仍遵循私有站点规则。PT 模式只接受私有种子，并关闭 DHT、PeX 和本地用户发现。
- 贴合 Mac：支持浅色与深色模式、快速查看和通知，程序坞图标和菜单栏可以显示传输速度。
- 照看硬盘：硬盘推出时，上面的种子会停止；硬盘快满时，下载会暂停。硬盘重新接上或腾出空间后，它们会自动继续。
- 站点统计：按天记录每个 Tracker 的传输量。
- 语言：英文与简体中文。

## 致谢

没有 [qBittorrent](https://www.qbittorrent.org) 和 [libtorrent](https://github.com/arvidn/libtorrent)，就没有 Quiltbit。Quiltbit 是独立项目，与 qBittorrent 团队没有隶属关系，也不由他们提供支持，所以问题请反馈到这里，不要反馈到那边。

## 许可证与改动说明

Quiltbit 基于 qBittorrent 5.2.4 修改而来，源代码以 GPLv2 或更高版本授权。改动清单和第三方组件的许可见[英文版说明](about.md#changes-to-qbittorrent)，以英文版为准。
