# 时钟与日历玻璃改造验证记录

日期：2026-12-13（Asia/Shanghai）
分支：`main`
系统：Windows 11 Pro，build 26200
工具链：Flutter 3.16.0-8.0.pre，Dart 3.3.0-2.0.dev，MSVC 14.44，Windows SDK 10.0.22621.0

## 结果

- `flutter analyze`：通过，无问题。
- `flutter test`：本轮通过，116 项，覆盖窗口尺寸边界、DWM 通道参数、胶囊对比度与隐藏刷新、托盘事件链和原有计时功能。
- `flutter build windows --release`：通过，生成 `build/windows/x64/runner/Release/clock_calendar_app.exe`。
- `git diff --check`：通过；Git 仅提示部分旧 Dart/生成文件的 LF/CRLF 转换。
- Windows Release 构建编译了 DWM 与 Accent Acrylic 原生路径。胶囊可读性修复后，在隔离克隆中又构建并运行了最新 Release；MSBuild 仅提示临时目录不适合增量构建，构建成功。

Flutter 需要 Android SDK 探测变量才能在此主机启动；验证只在命令进程设置空探测路径，没有更改 Flutter SDK 或项目依赖：

```powershell
$env:ANDROID_HOME = Join-Path $env:TEMP 'clock-calendar-flutter-android-sdk-probe-20261213'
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
- 主窗口保存尺寸跨重启恢复已验证。异步保存增加几何版本守卫，拒绝在主窗/迷你窗切换后保存旧 bounds；短窗不会覆盖最后一个可恢复主窗尺寸。
- Windows Release 实机开启“关闭到托盘”后点击关闭，窗口隐藏且进程继续运行。Explorer 通知区图标的恢复点击还需手动验收；Widget 集成测试另覆盖 tray callback 的显示与 focus。
- 迷你窗口实测为 260 × 260、右上定位并保持置顶；展开后恢复完整窗口。真实动态高对比背景上确认圆角 region 生效，迷你表盘只显示一处时间和一处日期。
- 使用隔离副本验证 360 × 100 倒计时胶囊：开始后自动收缩，浅色表面、深色读数和操作按钮清晰；暂停后展开恢复倒计时页。隐藏时停止 UI 刷新，恢复后即时显示累计读数。生产实例原有暂停倒计时未修改。
- 本机只连接一台 1920 × 1080 显示器，不能实测跨显示器 DPI。原生 region 缓存已加入 DPI 值，使同物理尺寸下 DPI 改变也重建圆角。
- 代码审查修复了迷你表盘四向数字的二次缩放，并拒绝恢复高度不足 180 logical px 的损坏主窗口尺寸。
- 秒表使用 Windows `GetTickCount64`，单测模拟 8 小时休眠跳变；用户本轮选择暂不让电脑睡眠，因此真实睡眠/唤醒仍未实测。

## 桌面背景材质

Windows build 26200 的实机探针分别尝试 DWM System Backdrop 和 legacy `ACCENT_ENABLE_ACRYLICBLURBEHIND`。两种 API 路径都未让 Flutter 子表面透出高对比动态测试文字；API 返回成功不代表最终像素显示材质。

默认 Release 保持可读的不透明冰蓝回退。实验路径分别用 `--dart-define=CLOCK_CALENDAR_NATIVE_BACKDROP=true` 和 `--dart-define=CLOCK_CALENDAR_LEGACY_ACRYLIC=true` 显式启用，均不默认打开。

当前原项目目录已完成默认配置发布构建。DWM 真实背景纹理仍未达到目标，需要能呈现窗口后方内容的 Flutter/Windows 合成方案。

## 截图

- [主界面（真实 Windows release）](../../../screenshots/clock-calendar-glass-final/main.jpg)
- [迷你模式（真实 Windows release）](../../../screenshots/clock-calendar-glass-final/mini.jpg)

截图仅保存本项目的应用界面，不含背景壁纸素材或参考仓库图片。
