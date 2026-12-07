# Mejournal

一张纸的日记，给 macOS。原生 Swift + AppKit 写成，没有网页引擎，整个应用 1.1 MB。

改自 linzifeng 的 MyJournal。

[官网](https://taekchef.github.io/Mejournal/) · [下载](https://github.com/taekchef/Mejournal/releases/latest/download/Mejournal-macOS.zip)

![页面](Screenshots/page.png)

## 用起来是这样

- **一天一页。** 页头只有日期：点它打开日历；鼠标停在这一行，日期后面出现 ‹ ›，翻前一天、后一天。页面上只有日期、字和光标。
- **日历。** 日、月、年三层，点标题逐层放大。今天有底色；写过的日子加粗并带一个小角标；没写过的变淡；还没到的更淡，点不了。翻走了，右上的返回箭头随时回到今天。
- **搜日期，也搜文字。** 日历右上的搜索框，或 ⌘F。日期是边输边出的：`1` 列出 1月 和最近的一个 1 号，`12` 是 12月 和最近的一个 12 号，`12月4日` 是那一天；`昨天`、`星期一` 也认。文字则列出写到它的每一天和那句话。↑ ↓ 选，回车打开；打开后框里显示「第几处 / 共几处」，‹ › 逐处跳。没写过的日子也在列表里。
- **补写。** 没写的一天，页面上只用灰字写着一句：今天是「今日无事。」，过去了的是「这一天无事。」。直接在上面打字就能补。
- **批注。** 读以前的日子时，选中一段字，可以在右边栏里写批注；一条线把它挂在那段文字上。
- **图片和格式。** 图片粘贴或拖进来就行。选中文字出现一排小工具：加粗、下划线、删除线，以及墨黑和丹红两种颜色。斜体在「格式」菜单里。
- **深色模式**跟随系统。凌晨四点以前写的，算前一天。

![日历](Screenshots/calendar.png)
![搜索](Screenshots/search.png)
![深色模式](Screenshots/dark.png)

### 快捷键

| | |
|---|---|
| ⌘F | 搜索 |
| ⌘G / ⇧⌘G | 下一处 / 上一处 |
| ⌘T | 今天 |
| ⌘[ / ⌘] | 前一天 / 后一天 |
| ⌘D | 日历 |
| Esc | 退一步：先清搜索词，再收日历 |

## 数据

全在自己的文件夹里，没有账号，不联网：

```
~/Documents/Mejournal/
  entries/2026-12-07.json     一天一个文件
  images/2026-12-07/…         这一天的图片
```

空的一天不留文件。它不读也不改 MyJournal 的数据（那边在 `~/Documents/MyJournal/data`）。

## 安装

需要 macOS 12 或更新，Apple 芯片。从[官网](https://taekchef.github.io/Mejournal/)下载，或者在 [Releases](https://github.com/taekchef/Mejournal/releases) 里取 `Mejournal-macOS.zip`。

解压，把 Mejournal 拖进「应用程序」。它没有经过 Apple 公证，第一次打开会被系统拦下：打开「系统设置 › 隐私与安全性」，在安全性一栏点「仍要打开」。或者在终端运行一次：

```sh
xattr -dr com.apple.quarantine /Applications/Mejournal.app
```

## 自己编译

需要 Xcode 的命令行工具（`xcode-select --install`）。

```sh
git clone https://github.com/taekchef/Mejournal.git
cd Mejournal
tools/build.sh            # → build/Mejournal.app
build/Mejournal.app/Contents/MacOS/Mejournal --selftest
```

`tools/snap-all.sh` 离屏渲染出每个界面的图，`tools/measure.py` 量启动时间和内存，都不需要打开窗口。

官网由 GitHub Pages 从 `docs/` 发布，`site.js` 控制首页图标收进玻璃栏的动效。

## 它有多轻

在一台 Apple 芯片的 Mac 上实测：启动到第一帧 0.12–0.15 秒（其中约 0.08 秒是系统打开任何窗口都要花的），空闲时 CPU 0%，常驻内存二十多 MB，安装包 1.1 MB。

## 和 MyJournal 的关系

MyJournal 是 linzifeng 用 Tauri 做的日记应用。Mejournal 沿着它的想法重做了一遍：界面、交互、存储格式和代码都是重新写的，没有用到原应用的源代码或资源。

## 许可

项目代码使用 MIT 许可。官网「感谢林圣开源」题字以云峰静龙行书排印。[云峰字库授权说明](https://mp.weixin.qq.com/s/B1dnjAWS2MrZrXvYkcGgCQ)
