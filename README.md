# Mejournal

一张纸的日记，给 macOS。原生 Swift + AppKit 写成，没有网页引擎。

改自 linzifeng 的 MyJournal。

[官网](https://taekchef.github.io/Mejournal/) · [下载 Mac 版](https://github.com/taekchef/Mejournal/releases/latest/download/Mejournal-macOS.dmg) · [更新说明](https://github.com/taekchef/Mejournal/releases/latest) · [LINUX DO 社区](https://linux.do/)

![页面](Screenshots/page.png)

## 语言

Mejournal 支持简体中文、繁體中文、English、日本語、한국어、Deutsch、Español、Français、Italiano、Nederlands、Português (Brasil)、Русский、Bahasa Indonesia、Tiếng Việt、Türkçe 和 Polski。

应用默认跟随 Mac 的语言偏好。要单独设置，在「系统设置 → 通用 → 语言与地区 → 应用程序」中为 Mejournal 选择语言，重新打开应用即可。切换语言会改变菜单、日期和提示，日记原文、批注和文件名保持不变。日历遵循系统的每周起始日，日期搜索支持当前语言的星期、月份和相对日期，例如英文的 `Monday`、`yesterday` 或法文的 `4 décembre`。

官网首次打开时匹配浏览器语言，也会记住你手动选择的语言。切换语言后，界面截图和下载的 DMG 安装指引会一起变化。每份安装包都包含同一个多语言应用。

## 用起来是这样

第一次打开时，点欢迎信右下角的「开始」，就能写今天的日记。把鼠标停在信里的「反馈」上，可以看到入口演示。以后可以从「Mejournal → 欢迎信…」重读。

[查看欢迎信和反馈窗口](https://taekchef.github.io/Mejournal/#welcome)

- **一天一页。** 点日期打开日历。鼠标停在日期上，点 ‹ › 翻到前一天或后一天。看旧日记时，点日期旁的「回到今天」就能继续写日记。
- **日历。** 日、月、年三层，点标题逐层放大。今天有底色，写过的日子加粗并带一个小角标。没写过的日期变淡，还没到的更淡，点不了。翻到其他月份时，月份旁会出现「回到本月」。
- **日历摘录。** 鼠标移到有记录的日期、月份或年份上，日历下方就会显示原文。按日查看时，短日记尽量显示全文，较长的日记按窗口剩余高度显示多段正文。按月看月内第一篇、中间一篇和最后一篇。按年看每个有记录的季度各一篇。月、年摘录取每篇的第一句，最多两行。点击摘录打开当天的日记，用「返回日历」或 Esc 回到刚才的位置。
- **搜日期，也搜文字。** 日历右上的搜索框，或 ⌘F。日期是边输边出的：`1` 列出 1月 和最近的一个 1 号，`12` 是 12月 和最近的一个 12 号，`12月4日` 是那一天；`昨天`、`星期一` 也认。文字则列出写到它的每一天和那句话。↑ ↓ 选，回车打开；打开后框里显示「第几处 / 共几处」，‹ › 逐处跳。没写过的日子也在列表里。
- **补写。** 没写的一天，页面上只用灰字写着一句：今天是「今日无事。」，过去了的是「这一天无事。」。直接在上面打字就能补。
- **批注。** 鼠标移到右栏的批注上，对应的原文才会高亮，移开就恢复。今天的日记、补写的日记和以前的日记都可以批注。鼠标停在一段文字上，点击行尾右侧的「+ 批注」即可给整段留句话，空间不足时按钮会缩为「+」。也可以先选中文字，跨行、跨段都可以。直接在页边写批注，回车换行，⌘ 回车保存，Esc 取消。继续写时，批注会跟着原文移动。删掉整段原文后，已保存的批注仍留在右栏。
- **图片和格式。** 图片粘贴或拖进来就行。选中文字出现一排小工具：加粗、下划线、删除线，以及墨黑和丹红两种颜色。斜体在「格式」菜单里。
- **深色模式**跟随系统。凌晨四点以前写的，算前一天。
- **应用图标。** 在「Mejournal → 设置… → 应用图标」里选择款式，点「重启 Mejournal」后，程序坞和访达都会显示新图标。六款图标均由系统绘制。取消会保留当前图标。
- **关闭和退出。** 点窗口的红色按钮会关上日记，点程序坞图标或桌面小组件可以重新打开。按 ⌘Q 或在程序坞里选「退出」会退出 Mejournal。

![日历下方的日记摘录](Screenshots/calendar.png)

[查看月视图](docs/shots/months.png) · [查看年视图](docs/shots/years.png)

![搜索](Screenshots/search.png)
![深色模式](Screenshots/dark.png)

### 小组件

打开一次 Mejournal，在 Mac 的「编辑小组件」里搜索 Mejournal。可以在通知中心添加小组件，macOS 14 及以上也可以右键点桌面来添加。三个小组件和日记一样，在凌晨四点换日。

- **今日**显示日期和「今日未记」或「今日已记」。点一下，打开今天这一页。
- **月历**圈出今天，写过的日子加粗。点一下，打开本月日历。
- **日记**只显示今天的第一段正文，保存后自动更新。还没写或清空今天这一页时，显示「今日未记」。只有图片或批注时，显示「今日已记」。点一下就能打开今天这一页。刚添加时如果提示打开 Mejournal，点一次即可。

在「Mejournal → 设置… → 小组件 → 日记样式」切换排版。「扉页」默认居中排列，「手札」在右下角落款，「竖排」从右向左读，「留白」隐藏日期，只留正文和飞页标志。四款都不展示批注。

三个小组件默认都用松绿，随系统外观切换暖白或墨绿底色。在同一页的「强调色」里，选「今日」「月历」或「日记」单独改色，选「全部」一起改。可用五款预设、系统选色器或六位色值，点「原色」恢复松绿。刷新时间由 macOS 安排。

### 快捷键

| | |
|---|---|
| ⌘, | 设置 |
| ⌘F | 搜索 |
| ⌘G / ⇧⌘G | 下一处 / 上一处 |
| ⌘T | 回到今天 |
| ⌘[ / ⌘] | 前一天 / 后一天 |
| ⌘D | 日历 |
| Esc | 从摘录打开日记后返回日历。在日历里先清搜索词，再收日历 |

## 数据

写日记、查找和批注都能离线使用，无需账号。日记和图片保存在自己的文件夹里。

```
~/Documents/Mejournal/
  entries/2026-12-07.json     一天一个文件
  images/2026-12-07/…         这一天的图片
```

空的一天不留文件。它不读也不改 MyJournal 的数据（那边在 `~/Documents/MyJournal/data`）。

小组件扩展读取本机摘要 `~/Library/Caches/com.changfenhuang.mejournal.widgets/timeline.json`，不直接访问日记文件夹。摘要包含样式、配色和本月写过的日期。应用确认已添加「日记」小组件时，才会放入一段原文。移除「日记」后，再次打开或切回 Mejournal，应用确认移除后会清掉这段摘录。批注和图片不会写进摘要。

## 反馈

在「Mejournal → 设置… → 反馈」里写下内容，标题、问题或建议、相关功能都可以不填。相关功能支持多选。没写标题时，会用第一句话生成标题。

「发送」会以你的 GitHub 账号在 [Mejournal 的 Issues](https://github.com/taekchef/Mejournal/issues) 公开发布。只发送表单里的文字和所选分类，不附带日记、图片或日志。请勿在表单中填写私人信息。

应用优先使用这台 Mac 上 GitHub CLI（`gh`）当前登录的账号。没有可用的登录时，可在发送窗口输入有权创建 Issue 的 GitHub 个人访问令牌。令牌仅用于本次发送，应用不会保存。发布成功后点「查看」打开对应的 Issue。未能确认结果时，先查看仓库以免重复发送，草稿会在本次运行中保留。

## 安装

适用于配备 Apple 芯片、运行 macOS 12 或更新版本的 Mac。在[官网](https://taekchef.github.io/Mejournal/#download)下载并打开 DMG，把 Mejournal 拖入「应用程序」，再从那里打开。

从 v1.0.8 或更早版本升级，请先退出 Mejournal，再用新版替换原应用。此版本未经 Apple 公证。若 macOS 阻止打开，请先核实下载来源，再查看[安装帮助](https://taekchef.github.io/Mejournal/#install-help)。

## 更新

Mejournal 默认在启动时检查更新。关掉日记窗口后，从程序坞重新打开也会检查。过去 15 分钟内已经查过，就沿用上次的结果。保持运行时每 4 小时检查一次，检查失败会在 15 分钟后重试。Mac 睡眠期间错过的检查会在唤醒后补上。

发现新版时，日记窗口右上角会出现版本号。把指针停在更新按钮上就能读到这版的改动，移开后说明会收起。点击「更新至 … 并重启」才会下载。下载期间可以继续写，等你写完再点「重启以完成更新」。批注和反馈草稿未处理、日记无法保存时，应用会暂缓重启。

- 想立即检查或重读最新版说明，在菜单栏点「Mejournal → 检查更新…」。
- 想关闭后台检查，取消勾选「Mejournal → 自动检查更新」。随时可以手动检查。

检查时只读取官网的[版本清单](https://taekchef.github.io/Mejournal/update.json)，不上传日记、图片或反馈。更新说明随清单一起获取，悬停时不再联网。安装包来自本项目的 GitHub Releases。应用会验证清单签名和安装包的 SHA-256，解压后再核对应用标识、版本和代码签名。

## 自己编译

构建需要带有 Icon Composer 的完整 Xcode（已用 Xcode 27.3 验证）。请将命令行工具指向这个 Xcode。

```sh
git clone https://github.com/taekchef/Mejournal.git
cd Mejournal
tools/build.sh            # → build/Mejournal.app
build/Mejournal.app/Contents/MacOS/Mejournal --selftest
```

`tools/snap-all.sh` 离屏渲染出每个界面的图，`tools/measure.py` 量启动时间和内存，都不需要打开窗口。

默认主图标为「飞页」。构建脚本会用同一份程序、译文和小组件生成六个已签名的原生版本。首装包内含签过名的图标包，首次切换时保存在用户的 `~/Library/Application Support/Mejournal Icons/`，不写入日记目录。之后可离线切换。只有本地图标包缺失或损坏时，确认切换后才会从对应的 GitHub Release 重新获取，并用当前应用内的公钥核验。切换沿用更新时的保存保护、签名检查和失败恢复。

官网由 GitHub Pages 从 `docs/` 发布。应用译文在 `Resources/<语言>.lproj/Localizable.strings`，官网译文在 `docs/languages.js`，安装指引在 `tools/guides/<语言>.strings`。

应用编译后，运行 `tools/site-shots.sh` 为所有语言生成官网的浅色、深色和窄窗口截图。也可以用 `tools/site-shots.sh en ja` 只更新英语和日语。截图使用 `tools/samples.json` 中的示例日记，在临时目录独立运行。

### 发布安装包与应用内更新

在 `tools/release-notes/<版本号>.json` 按语言填写[本次改动](tools/release-notes/1.2.5.json)。每种语言按「新功能」「改进」「修复」分组，一条只写一件事，没有内容的分组直接省略。应用优先使用界面语言，缺少对应译文时显示英文。签名脚本会把说明与本次安装包绑定，单独签名后写入版本清单。旧版应用仍能校验原来的安装包签名。

发布者需同时递增 `tools/build.sh` 中的版本号和构建号。官网提供各语言的 DMG。应用内更新统一使用一份 ZIP 和对应的签名清单，所有安装包与更新包都用同一次编译的应用生成。每次构建会生成独立的图标包签名密钥，必须使用同一次构建的图标包。仅制作 DMG 时需要 Python 环境中的 [dmgbuild](https://pypi.org/project/dmgbuild/)（已用 2.0.0 验证）。

```sh
python3 tools/build-dmg.py
ditto -c -k --keepParent --norsrc build/Mejournal.app build/Mejournal-macOS.zip
tools/sign-update.sh build/Mejournal-macOS.zip
```

打包脚本按应用内的语言生成 DMG。简体中文沿用 `Mejournal-macOS.dmg`，其他语言使用 `Mejournal-macOS-<语言>.dmg`。将本次生成的所有 DMG 和签名时使用的 `build/Mejournal-macOS.zip` 上传至对应版本的 GitHub Release。核对 `docs/index.html` 的版本链接和 `docs/languages.js` 中各包的字节数，随官网提交 `docs/update.json`。

签名工具会比对应用内置的公钥。私钥只保存在发布机上，请单独加密备份。丢失原私钥后，已安装的应用无法验证用新密钥签名的更新。

## 它有多轻

v1.2.5 的每份 DMG 约 7.31–7.36 MB，包含全部 16 种语言。此前测试 v1.2.0 时，在一台搭载 Apple 芯片的 Mac 上，用 365 篇样例日记运行 `tools/measure.py`，三次离屏测试中，从启动到绘制日记首页的中位数为 0.16 秒，物理内存占用中位数为 22 MB。

## 和 MyJournal 的关系

MyJournal 是 linzifeng 用 Tauri 做的日记应用。Mejournal 沿着它的想法重做了一遍：界面、交互、存储格式和代码都是重新写的，没有用到原应用的源代码或资源。

## 许可

项目代码使用 MIT 许可。新版图标和字标沿用 Mejournal 宣传片的设计。生成图标时使用 [Cormorant Garamond](tools/fonts/OFL.txt)，字体只参与构建，不装进应用。官网「感谢林圣开源」题字以云峰静龙行书排印。[云峰字库授权说明](https://mp.weixin.qq.com/s/B1dnjAWS2MrZrXvYkcGgCQ)
