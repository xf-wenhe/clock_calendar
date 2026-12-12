# 时钟与日历玻璃改造验证记录

日期：2026-12-12（Asia/Shanghai）
分支：交付目录 `main`；隔离实现工作树 `codex/glass-redesign`
系统：Windows 11 Pro，build 26200
工具链：Flutter 3.16.0-8.0.pre，Dart 3.3.0-2.0.dev，MSVC 14.44，Windows SDK 10.0.22621.0

## 结果

- `flutter analyze`：通过，无问题。
- `flutter test --reporter expanded`：审查修复后通过，109 项，包含迷你拖动、表盘数字最小字号、损坏窗口尺寸和关闭到托盘事件链回归。
- `flutter build windows --release`：通过，生成 `build/windows/x64/runner/Release/clock_calendar_app.exe`。
- `git diff --check`：通过；Git 仅提示部分旧 Dart/生成文件的 LF/CRLF 转换。
- 原生 `DWMWA_REDIRECTIONBITMAP_ALPHA` helper 使用 MSVC `/W4 /WX` 和 SDK 10.0.22621.0 单文件编译通过。属性 39 及最低 build 26100 有微软头文件/文档依据。

Flutter 需要 Android SDK 探测变量才能在此主机启动；验证只在命令进程设置空探测路径，没有更改 Flutter SDK 或项目依赖：

```powershell
$env:ANDROID_HOME = Join-Path $env:TEMP 'clock-calendar-flutter-android-sdk-probe-20261212'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
```

## 实机检查

- 原项目目录 `D:\work\flutter\timer\clock_calendar_app` 的 release 显示方形刻度表盘、数字时间、完整月历和节日/农历信息。
- 秒表启动、计圈、跨日历页和迷你模式继续运行；展开后累计读数仍前进。
- 选择 2026 年 11 月后进入并退出迷你模式，月份和原选中日期保留。
- 实测进入/展开迷你模式 5 次；Tab 显示操作栏，Enter 展开有效。修复后的 release 也实测拖动：窗口从屏幕 x=1660 移到 x=1610，再展开恢复主窗口。
- 迷你窗口 260 × 260，只有一处数字时间和一处日期。深色数字使用浅色底板，实机可读。
- 选中 2026-12-22 冬至后，标签在青蓝选中底上保持白色高对比度。
- 短窗 760 × 406 的生产月历测试验证网格、日期详情和操作行无需内部滚动即可查看，并可切换到下一月。无界高度工作区测试通过。
- 原项目 release 实测窄窗 800 × 700（可见客户区 786 × 693）纵向重排，滚动后完整显示月份网格；短窗 760 × 520（可见客户区 746 × 513）可滚动查看完整月历。
- 用损坏的旧窗口偏好模拟 136 px 主窗后启动 release，应用恢复到约 1106 × 753 的默认主窗。测试结束后按备份恢复原有窗口偏好。
- 设置页、闹钟、倒计时、番茄钟入口与既有页面回归测试通过。
- 拖动区改为鼠标主键按下立即请求 Windows 原生移动，解决旧版等到首个 pan 移动后才请求导致松键竞态的问题。Widget 测试确认按下即发出调用，release 实测确认窗口位移。
- 主窗口保存尺寸跨重启恢复已验证。关闭到托盘后恢复、迷你透明圆角与 native region 的组合未实测；多屏/DPI、系统休眠累计未实测。
- Widget 集成测试模拟 `window_manager` close 与 `tray_manager` 单击事件，验证 prevent-close、隐藏、恢复显示和 focus 调用；这不是 Explorer 通知区实机验收。
- 代码审查修复了迷你表盘四向数字的二次缩放，并拒绝恢复高度不足 180 logical px 的损坏主窗口尺寸。
- 多屏/DPI、系统休眠累计未实测。

## 桌面背景材质

Windows build 26200 与当前 SDK 接受 DWM Acrylic、frame extension 和 redirection alpha 设置。实机探针没有证实 Flutter child surface 显示动态桌面模糊：后方窗口文字仍清晰，因此不把 HRESULT 成功视作视觉成功。

默认 release 走可读的不透明冰蓝回退；DWM 集成留作显式实验选项 `--dart-define=CLOCK_CALENDAR_NATIVE_BACKDROP=true`。此选项只表示 API 配置被接受，不保证最终像素实际显示材质。

当前原项目目录已完成发布构建。

## 截图

- [主界面（真实 Windows release）](../../../screenshots/clock-calendar-glass-final/main.jpg)
- [迷你模式（真实 Windows release）](../../../screenshots/clock-calendar-glass-final/mini.jpg)

截图仅保存本项目的应用界面，不含背景壁纸素材或参考仓库图片。
