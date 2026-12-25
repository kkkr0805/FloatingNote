# 浮动便签 · FloatingNote

一张常驻 Mac 桌面的 Markdown 便签。切换桌面或进入常规全屏应用时，便签跟着你走。今天勾掉的事按日期留下记录，明天打开，没做完的还在原处。

[下载 Mac 通用版](https://github.com/kkkr0805/FloatingNote/releases/latest/download/FloatingNote-macOS.zip) · [查看版本与校验文件](https://github.com/kkkr0805/FloatingNote/releases/latest) · [MIT 许可证](LICENSE)

<p>
  <img src="docs/note.png" alt="浮动便签，支持三级标题、待办进度和加粗" width="32%">
  <img src="docs/history.png" alt="完成记录，按日期分组并显示任务所在的标题" width="32%">
  <img src="docs/shortcut.png" alt="设置显示和隐藏便签的快捷键" width="32%">
</p>

## 安装

需要 macOS 14 或更高版本。下载包包含 Apple 芯片和 Intel 两种架构。

1. 下载并解压 `FloatingNote-macOS.zip`，将「浮动便签」拖入「应用程序」。
2. 双击打开。便签出现在桌面右上角，菜单栏也会出现便签图标。
3. 想从桌面打开时，在访达里选中应用，按 `⌘L` 制作替身，再将替身移到桌面。

发布包采用本地签名，未经 Apple 公证。如果系统拦截首次打开，请先核对下载来源和校验文件。可以选择自行编译，或参考 [Apple 的说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

## 每天怎么用

- **随手记**　拖动顶栏调整位置，拉动边缘调整尺寸。点右上角的向上箭头收成一行，仍可看到完成进度。
- **列待办**　点底栏的勾选图标输入任务，按回车继续下一项。空白待办再按一次回车就能回到正文。点击方框标记完成，再点一次取消。
- **看今天完成了什么**　点顶栏时钟打开「完成记录」。当天的勾选会立即显示，修改或取消勾选也会同步。当天的记录以主便签中保留的已勾选内容为准。
- **回看往日**　过了本地零点，已完成的任务会从主便签移入历史。未完成项、标题、普通段落和列表保留原位。睡眠或退出期间错过零点，下次唤醒或启动会补做。点记录页右上方的日历，跳到有完成记录的日期。
- **分享文字**　点顶栏复制按钮，复制整张便签的 Markdown 原文。应用不会替你发送内容。

### 隐藏和唤回

默认按 **fn + 空格** 隐藏整个窗口，再按一次唤回。也可以点菜单栏的便签图标。分享屏幕前可先隐藏便签。

点「…」→「快捷键设置…」→「修改快捷键」，按下想用的组合键。按 Esc 取消。键盘不支持 fn 组合或与系统功能冲突时，可改成其他组合。若启动时默认键注册失败，应用会尝试 `⌃⌥⌘N`，设置页会显示实际可用的组合。

点「退出便签」会结束应用和快捷键。再次使用时，从应用程序或桌面替身打开。

## Markdown 和编辑快捷键

| 操作 | 输入 | 快捷键 |
| --- | --- | --- |
| 一、二、三级标题 | 行首输入 `# `、`## `、`### ` | `⌘1`、`⌘2`、`⌘3` |
| 恢复正文 | 再点一次当前标题按钮 | `⌘0` |
| 待办 | `- [ ] ` 或 `- [x] ` | `⇧⌘T` |
| 勾选或取消当前任务 | 点击方框 | `⌘回车` |
| 列表 | `- ` 或 `* ` | `⇧⌘L` |
| 加粗 | `**文字**` | `⌘B` |

<p><img src="docs/dark.png" alt="深色模式下的浮动便签" width="350"></p>

## 从对话里记一条

应用包含命令行工具和通过标准输入输出通信的 MCP 服务，不需要后台网络端口。可用于支持本机 MCP 的 Claude、Gemini、Codex 和 Grok Build 客户端。

> 帮我在浮动便签里加个待办，明天把新版报价发给客户。
>
> 把这段会议结论追加到浮动便签。

只提供两个写入工具。`add_note` 接受一段 Markdown，`add_todo` 接受一条单行任务。参数都是 `text`。工具只返回写入结果，不提供查询、删除或替换便签的能力。便签已退出时，首次写入会尝试打开它。如果客户端提示工具授权，请核对内容后再决定。

应用放在「应用程序」时，可直接在终端运行下面的命令。

```sh
NOTE="/Applications/浮动便签.app/Contents/MacOS/floating-note"
"$NOTE" note "会议结论已确认"
"$NOTE" todo "核对新版报价"
```

在客户端的 MCP 配置里合并下面的条目，保留现有服务。如果应用装在个人目录，请换成实际绝对路径。

```json
{
  "mcpServers": {
    "floating-note": {
      "command": "/Applications/浮动便签.app/Contents/MacOS/floating-note",
      "args": ["mcp"]
    }
  }
}
```

Codex 用户也可在终端注册。

```sh
codex mcp add floating-note -- "/Applications/浮动便签.app/Contents/MacOS/floating-note" mcp
```

保存配置后重新打开客户端或新建会话。仅在远端运行工具的助手无法直接访问这台 Mac 的程序。

## 数据和备份

应用本身无需登录，不联网。助手的对话和工具调用由各客户端处理。便签与完成记录都在本机，以明文保存。点「…」→「在访达中显示便签文件」可打开所在目录。

- `~/Library/Application Support/浮动便签/便签.md` 保存正文。
- `~/Library/Application Support/浮动便签/完成记录.json` 保存每天的已完成事项和标题路径。

备份或迁移时请先退出便签，复制整个「浮动便签」数据文件夹。安装包、源码和示例图片都不包含使用者的记录。

## 从源码构建

在 Mac 上准备好 Xcode 或包含 Swift 编译器的 Xcode 命令行工具。在仓库根目录运行以下命令。

```sh
bash check.sh
bash build.sh
```

第一步执行类型检查、归档、快捷键、编辑与 MCP 协议测试。第二步生成并校验 `.build/浮动便签.app`，打包为 `.build/FloatingNote-macOS.zip`。应用使用 Swift 和 AppKit，无第三方依赖。MCP 测试使用 Python 3 标准库。
