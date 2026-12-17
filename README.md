# Mejournal

一张纸的日记，给 macOS。原生 Swift + AppKit 写成，没有网页引擎。

改自 linzifeng 的 MyJournal。

[官网](https://taekchef.github.io/Mejournal/) · [下载](https://github.com/taekchef/Mejournal/releases/latest/download/Mejournal-macOS.zip)

![页面](Screenshots/page.png)

## 用起来是这样

- **一天一页。** 点日期打开日历。鼠标停在日期上，点 ‹ › 翻到前一天或后一天。看旧日记时，点日期旁的「回到今天」就能继续写日记。
- **日历。** 日、月、年三层，点标题逐层放大。今天有底色；写过的日子加粗并带一个小角标；没写过的变淡；还没到的更淡，点不了。翻到其他月份时，月份旁会出现「回到本月」。
- **搜日期，也搜文字。** 日历右上的搜索框，或 ⌘F。日期是边输边出的：`1` 列出 1月 和最近的一个 1 号，`12` 是 12月 和最近的一个 12 号，`12月4日` 是那一天；`昨天`、`星期一` 也认。文字则列出写到它的每一天和那句话。↑ ↓ 选，回车打开；打开后框里显示「第几处 / 共几处」，‹ › 逐处跳。没写过的日子也在列表里。
- **补写。** 没写的一天，页面上只用灰字写着一句：今天是「今日无事。」，过去了的是「这一天无事。」。直接在上面打字就能补。
- **批注。** 今天的日记、补写的日记和以前的日记都可以批注。鼠标停在一段文字上，向右点「批注」即可给整段留句话。也可以先选中文字，跨行、跨段都可以。直接在页边写批注，回车换行，⌘ 回车保存，Esc 取消。继续写时，批注会跟着原文移动。删掉整段原文后，已保存的批注仍留在右栏。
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
| ⌘T | 回到今天 |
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

v1.0.4 的安装包约 2.1 MB。在一台搭载 Apple 芯片的 Mac 上，用 365 篇样例日记运行 `tools/measure.py`，三次启动到首帧的中位数为 0.13 秒，物理内存占用中位数为 21 MB。

## 和 MyJournal 的关系

MyJournal 是 linzifeng 用 Tauri 做的日记应用。Mejournal 沿着它的想法重做了一遍：界面、交互、存储格式和代码都是重新写的，没有用到原应用的源代码或资源。

## 许可

项目代码使用 MIT 许可。新版图标和字标沿用 Mejournal 宣传片的设计。生成图标时使用 [Cormorant Garamond](tools/fonts/OFL.txt)，字体只参与构建，不装进应用。官网「感谢林圣开源」题字以云峰静龙行书排印。[云峰字库授权说明](https://mp.weixin.qq.com/s/B1dnjAWS2MrZrXvYkcGgCQ)
