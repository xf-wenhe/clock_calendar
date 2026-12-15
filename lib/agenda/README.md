# CHRONO 本机日程

从月历选中日期打开，或在主窗按 **Ctrl+N**。标题回车新增，展开备注后可用 **Ctrl+Enter** 保存。支持今天/明天、前后一天、完成/撤销、编辑改期和确认删除。通过「全部待办」（**Ctrl+F**）跨日期搜索标题、备注或 `YYYY-MM-DD`，可包含已完成项。只在本机记录，不触发闹钟，也不访问系统日历或网络。

## 接入

- 入口 `lib/agenda/agenda.dart`。主窗持有一个 `AgendaController(File?)`，启动时 `load()`，退出前 `await flush()`，最后 `dispose()`。测试可用 `AgendaController.memory()`。
- 月历监听控制器，以 `countFor(date)` / `pendingFor(date)` 做日期标记，用 `showAgendaDialog(context, controller: agenda, initialDate: selected)` 打开。可注入 `now` 以复现跨日场景。
- `add` / `update` / `toggle` / `delete` 仅在保存成功时更新快照并返回 `true`。失败查看 `message`、`readOnly`，显式 `reload()` 重读；编辑发现原条目已改变时只允许另存。日期保留原有年月日，不转换 UTC。

## 数据与验证

`agenda_v1.json` 是未加密的 UTF-8 JSON（`version: 1`，`entries` 含 id/date/title/note/done）。单行标题最多 120 个可见字符，备注 640 个；文件上限 4 MiB。保存时独占 `.lock`，核对原始快照，同目录临时文件写入、刷新并重命名。第二次成功写入后 `.bak` 留存上一代（可能含刚删除的记录），并非永久归档。遇到损坏、未知格式或冲突不自动覆盖；主档损坏时可只读查看有效备份。手动恢复前请先保留原文件和备份，再关闭所有实例。

```powershell
flutter test --no-pub -j 1 test/chrono_agenda_store_test.dart test/chrono_agenda_dialog_test.dart test/chrono_agenda_visual_test.dart
```

测试使用内存或独立临时目录。视觉测试可选 `--dart-define=CHRONO_AGENDA_VISUAL=true` 加载项目字体，并将虚构数据的测试画面写入新的系统临时目录；不会截取用户窗口。
