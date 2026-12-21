# 使用 Quiltbit

## 安装

Quiltbit 需要 Apple 芯片的 Mac 和 macOS 14.4 或更高版本。目前只在 macOS 27 上测试过。

1. 从[发布页](https://github.com/svbmwjwj/Quiltbit/releases)下载磁盘映像，打开后把 Quiltbit 拖进“应用程序”。
2. 打开一次 Quiltbit，关掉弹出的警告：它没有经过苹果公证，所以 macOS 会拦下第一次打开。
3. 打开“系统设置”>“隐私与安全性”，向下滚动到“安全性”，点击“仍要打开”并确认。

## 验证下载的文件

发布的安装包由 GitHub 用本仓库的代码编译。要确认你下载的就是其中之一，可以使用 [GitHub CLI](https://cli.github.com)：

```sh
gh attestation verify Quiltbit-*.dmg --repo svbmwjwj/Quiltbit
```

## BT 模式与 PT 模式

在“设置”>“常规”>“种子”里选择模式。切换后请重新启动 Quiltbit，PeX 的设置才会生效。

| | BT 模式（默认） | PT 模式 |
| --- | --- | --- |
| 私有种子 | 可以 | 可以 |
| 公开种子、磁力链接 | 可以 | 不可以 |
| DHT、PeX、本地用户发现 | 开，仅用于公开种子 | 关 |
| 匿名模式 | 关 | 关 |

切换到 PT 模式时，公开种子会停止并隐藏，直到你切回 BT 模式。

## 退出与做种

退出 Quiltbit 后，它可以在后台继续做种，但需要 macOS 允许：“系统设置”>“通用”>“登录项与扩展”>“允许在后台”。

- 已允许：“退出 Quiltbit”只关闭应用。要同时停止做种，请在菜单栏图标的菜单里选取“完全退出 Quiltbit”，或在 Quiltbit 菜单中按住 Option 键。
- 未允许：退出后种子随之停止。

## 数据位置

- 设置：`~/Library/Preferences/Quiltbit`
- 种子、日志与统计：`~/Library/Application Support/Quiltbit`
