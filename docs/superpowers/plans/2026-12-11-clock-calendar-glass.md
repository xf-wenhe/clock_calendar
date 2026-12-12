# 时钟与日历玻璃改造实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use `- [ ]` checkboxes for tracking.

**Goal:** 实现真实背景磨砂、方形指针表盘、清晰月历与持续计时秒表，升级 Windows 桌面和迷你模式。

**Architecture:** AppShell 继续持有窗口、托盘和计时控制器，独立组件负责玻璃、表盘、迷你视图与主工作区。Windows Runner 通过 MethodChannel 返回原生背景能力，失败使用不透明材质回退；计时和节日业务内核保持原样。

**Tech Stack:** 现有 Flutter / Dart、CustomPainter、window_manager、C++17 Runner、DWM、flutter_test；不新增 UI 包。

**Design:** [已批准设计](../specs/2026-12-11-clock-calendar-glass-design.md)

## 执行边界

- [x] 不清理现有未跟踪脚本、旧设计、截图和临时目录；只定向编辑与暂存本次文件。
- [x] 核对 worktree：交付目录位于 `main`，已有隔离 worktree `codex/glass-redesign`；当前收尾在交付目录，不新建重复 worktree。
- [x] 独立调查可并行；main.dart 由主代理统一整合，同一文件不让多个执行者同时修改。
- [x] 新的窗口能力协议、页面切换、生命周期、尺寸和键盘行为先写失败测试。纯配色、阴影和字体通过实际截图验收，不编写重复实现的测试。
- [x] 不升级 Flutter、不修改引擎、不用壁纸截图冒充实时桌面模糊、不移植 GPL 代码或受限字体。
- [x] 原生效果先经高对比条纹实机探针验证；确认 Windows 11 DWM Acrylic 可透出模糊后的桌面颜色后，默认启用。DWM 不支持或配置失败时使用不透明回退。

## 文件责任

| 文件 | 责任 |
| --- | --- |
| lib/theme/glass_theme.dart（新增） | 色板、字体、统一 ThemeData |
| lib/widgets/glass_surface.dart（新增） | 着色、圆角、细边、高光及回退 |
| lib/services/window_glass.dart（新增） | Dart 原生能力协议与错误处理 |
| windows/runner/window_glass.h、window_glass.cpp（新增） | 顶层 HWND 的 DWM 背景能力 |
| windows/runner/flutter_window.h、flutter_window.cpp | MethodChannel 生命周期与合成变化 |
| windows/runner/CMakeLists.txt | 新 C++ 文件注册 |
| lib/widgets/clock_dial_geometry.dart（新增） | 圆角方形外框刻度几何 |
| lib/widgets/clock_dial_painter.dart（新增） | 静态刻度、数字、动态指针 |
| lib/widgets/clock_widget.dart | 组件布局、扫秒刷新、兼容原参数 |
| lib/widgets/clock_workspace.dart（新增） | 时钟常驻与日历/秒表工作区 |
| lib/widgets/mini_clock_view.dart（新增） | 迷你表盘、时间、日期和操作栏 |
| lib/widgets/calendar_widget.dart | 月历样式；保留数据逻辑 |
| lib/widgets/stopwatch_view.dart | 秒表样式；保留计时内核 |
| lib/main.dart | 导航、主题、原生能力和视图接线 |
| test/window_glass_test.dart（新增） | 原生成功/失败/缺失回退 |
| test/clock_dial_geometry_test.dart（新增） | 方形外框几何边界 |
| test/clock_workspace_test.dart（新增） | 时钟常驻、切换、尺寸边界 |
| test/mini_clock_view_test.dart（新增） | 单处信息、hover、焦点与回调 |
| test/widget_test.dart、test/stopwatch_view_test.dart | 导航与计时生命周期回归 |
| docs/superpowers/validation/2026-12-11-glass-redesign.md（新增） | 实机证据、截图链接、限制 |

lib/timing/、lib/pomodoro/、lib/utils/chinese_holidays.dart、节日 JSON 和持久化模型不在修改范围。

## 任务 1 环境与回归基线

- [x] 核对工具链与工作区：

~~~powershell
git status --short
git rev-parse --git-dir
git rev-parse --git-common-dir
git rev-parse --show-superproject-working-tree
flutter --version
flutter doctor -v
Get-CimInstance Win32_OperatingSystem | Select-Object Caption, BuildNumber
~~~

现有 `.dart_tool/package_config.json` 标示 Dart 3.3.0-2.0.dev；实际 SDK 以本次命令为准，不使用新版本专属 API。读取现有 `window_manager` Windows `SetBackgroundColor`，确认透明合成路径，不修改插件缓存或生成文件。现有调研显示 `window_manager 0.3.9` 的透明背景实现会设置 Win32 accent policy，且当前 `_exitMini` 会把背景改成黑色；DWM Acrylic 必须在透明背景设置之后重新应用。

- [x] 执行基线：最终 `flutter analyze` 与 `flutter test` 均通过；本机 Android SDK 探测用临时环境变量绕过 Flutter 的 `where` 探测故障。

~~~powershell
flutter pub get
flutter analyze
flutter test
~~~

预期静态分析与既有测试通过。依赖恢复不主动升级锁定版本。失败先区分环境或既有问题，记录确切错误，不删断言制造绿灯。Visual Studio 构建需要用户 profile 时保留环境配置；普通文件读取可跳过 profile 降低延迟。

## 任务 2 原生桌面背景与回退协议

**新增：** window_glass Dart/C++ 文件、test/window_glass_test.dart。
**修改：** windows/runner/flutter_window.h、flutter_window.cpp、CMakeLists.txt。任务 7 接入 AppShell。

- [x] 核对官方 API：使用 [DWMWA_SYSTEMBACKDROP_TYPE](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute)、[DWM_SYSTEMBACKDROP_TYPE](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwm_systembackdrop_type)、[DwmExtendFrameIntoClientArea](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/nf-dwmapi-dwmextendframeintoclientarea)。Windows 11 build 22621 起支持 system backdrop；使用 `DWMSBT_TRANSIENTWINDOW`。未设置 build 26100 才支持的 redirection alpha 属性。HRESULT 不代表最终像素效果，需实机确认。

- [x] 先写通道测试，固定名称 clock_calendar_app/window_glass，方法 apply，参数 enabled。覆盖 true、false、null、缺失插件、PlatformException 并清理 handler。

~~~dart
const channel = MethodChannel('clock_calendar_app/window_glass');
final requests = <MethodCall>[];
TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    .setMockMethodCallHandler(channel, (call) async {
  requests.add(call);
  return true;
});
expect(await WindowGlass().apply(enabled: true), isTrue);
expect(requests.single.method, 'apply');
expect(requests.single.arguments, <String, Object>{'enabled': true});
~~~

运行 flutter test test/window_glass_test.dart，确认缺失功能导致失败后实现：

~~~dart
import 'package:flutter/services.dart';

class WindowGlass {
  static const _channel =
      MethodChannel('clock_calendar_app/window_glass');

  Future<bool> apply({required bool enabled}) async {
    try {
      return await _channel.invokeMethod<bool>(
            'apply', <String, Object>{'enabled': enabled}) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
~~~

- [x] C++ helper 暴露 `bool ApplyWindowGlass(HWND window, bool enabled) noexcept`。检查 HWND、系统 build、composition、frame 与 backdrop HRESULT；可选 caption 属性失败不会关闭 backdrop。DWM 配置在 Flutter 首帧前执行。MSVC 14.44、SDK 10.0.22621.0 `/W4 /WX` Release 编译通过。

~~~cpp
const DWM_SYSTEMBACKDROP_TYPE backdrop =
    enabled ? DWMSBT_TRANSIENTWINDOW : DWMSBT_NONE;
const HRESULT result = DwmSetWindowAttribute(
    window, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
~~~

仅在必要且已验证的路径扩展 client frame，关闭/失败时撤销扩展，不遗留全窗黑底。使用 Windows 10.0.22621 SDK 的官方枚举；如果构建环境缺少该枚举，才加有条件编译的兼容定义并核对官方 numeric value。透明 accent policy 要先申请；之后每次透明色或窗口模式被重设，都要按顺序重新申请 DWM backdrop。DWM HRESULT 仅证明 API 请求结果，原生效果必须实机另测。

- [x] FlutterWindow::OnCreate 注册 MethodChannel 并校验参数；销毁时先解绑。DWM 合成变化后重试并通知 Dart。状态命名表示 API 配置接受，不代表像素渲染已确认。

- [x] Windows 11 build 26200 Release 高对比条纹验收通过：透明面板间隙可见背景色，文字条纹经 DWM Acrylic 模糊；使用系统 backdrop 前先清理 accent、扩展 DWM frame，并在首帧前应用。系统不支持或 API 失败时保留不透明回退。未修改 Flutter 引擎或 region 策略。

- [x] 重跑通道测试；[验证记录](../validation/2026-12-11-glass-redesign.md)区分 API 接受状态与实机像素效果。

## 任务 3 主题和玻璃表面

**新增：** lib/theme/glass_theme.dart、lib/widgets/glass_surface.dart。
**修改：** main.dart 的主题与背景。

- [x] 固定基础色板；通过实机截图校准：

~~~dart
abstract final class GlassPalette {
  static const accent = Color(0xFF4DD5F6);
  static const ink = Color(0xFF16354B);
  static const mutedInk = Color(0xFF587184);
  static const ice = Color(0xFFF1FAFF);
  static const edge = Color(0xB3FFFFFF);
  static const fallback = Color(0xFFF0F6FA);
}
~~~

正文 Noto Sans SC，时间 Cascadia Mono 与 tabularFigures。前景不依赖壁纸颜色直接决定对比度；白色指针下方保留细暗投影/描边，兼容亮暗背景。

- [x] GlassSurface 使用裁切圆角、细边缘和高光；回退模式使用不透明浅底；不使用 BackdropFilter 冒充系统模糊。

- [x] 移除旧 Aurora 背景与无用 import。默认回退由 Flutter 绘制并保持窗口圆角透明；设置和次级功能使用浅色主题。

- [x] 用亮、暗、彩色条纹及动态高对比文字检查默认回退与 DWM Acrylic；Windows 11 Release 的透明面板间隙透出经 DWM 模糊的桌面颜色，回退路径仍保持不透明和可读。

## 任务 4 方形外框刻度与平滑扫秒

**新增：** clock_dial_geometry.dart、clock_dial_painter.dart、test/clock_dial_geometry_test.dart。
**修改：** clock_widget.dart。

- [x] 先测试 dialBoundary 的四向、圆角对角、60 个有限边界端点。

~~~dart
final frame = RRect.fromRectAndRadius(
  const Rect.fromLTWH(0, 0, 200, 200), const Radius.circular(28));
final top = dialBoundary(frame, -math.pi / 2);
expect(top.dx, closeTo(100, .01));
expect(top.dy, closeTo(0, .01));
final diagonal = dialBoundary(frame, -math.pi / 4);
expect((diagonal - frame.outerRect.center).distance, greaterThan(100));
~~~

运行 flutter test test/clock_dial_geometry_test.dart 观察失败，随后实现射线二分：

~~~dart
Offset dialBoundary(RRect frame, double angle) {
  final center = frame.outerRect.center;
  final direction = Offset(math.cos(angle), math.sin(angle));
  var inside = 0.0;
  var outside = frame.outerRect.longestSide * 2;
  for (var i = 0; i < 24; i++) {
    final candidate = (inside + outside) / 2;
    if (frame.contains(center + direction * candidate)) {
      inside = candidate;
    } else {
      outside = candidate;
    }
  }
  return center + direction * inside;
}
~~~

- [x] 静态 painter 绘制方形外框刻度、高光及 12/3/6/9 数字。

- [x] 动态 painter 按当前时间绘制时、分、秒针，不累积角度漂移。

~~~dart
final second = now.second + now.millisecond / 1000;
final minute = now.minute + second / 60;
final hour = now.hour % 12 + minute / 60;
final hourAngle = hour * math.pi / 6 - math.pi / 2;
final minuteAngle = minute * math.pi / 30 - math.pi / 2;
final secondAngle = second * math.pi / 30 - math.pi / 2;
~~~

时针长约边长 0.24、分针 0.35、秒针 0.39；秒针青蓝小范围辉光，白色时分针保持亮暗壁纸可读。日期、时间独立排布，不覆盖指针。

- [x] 保持 ClockWidget 参数兼容；秒针只重绘动态层，文字按秒刷新，遵循 TickerMode/减少动画并清理计时资源。

- [x] 几何、格式化测试与 Windows 主界面/迷你截图通过。

## 任务 5 主工作区、月历与秒表

**新增：** clock_workspace.dart、test/clock_workspace_test.dart。
**修改：** calendar_widget.dart、stopwatch_view.dart、test/stopwatch_view_test.dart。

- [x] ClockWorkspace 保持主时钟常驻；切换测试覆盖秒表可见性。

~~~dart
await tester.pumpWidget(MaterialApp(home: Scaffold(
  body: ClockWorkspace(
    clock: const Text('主时钟'),
    calendar: const Text('月历区'),
    stopwatch: const Text('秒表区'),
    showStopwatch: true,
  ),
)));
expect(find.text('主时钟'), findsOneWidget);
expect(find.text('秒表区'), findsOneWidget);
expect(find.text('月历区').hitTestable(), findsNothing);
~~~

测试尺寸 1120 × 760、840 × 620、420 × 780、760 × 480，无布局异常；测试结束恢复 view，持续动画用有界 pump，不用 pumpAndSettle。

- [x] 宽窗采用约 52/48 布局；窄/短窗纵向滚动，日历获得有限高度；无界父约束走有限布局。

- [x] 月历状态由 AppShell 持有的 CalendarController 保留；日历/秒表 IndexedStack 与非活动 TickerMode 保留；StopwatchController 仍由 AppShell 持有。

- [x] 月历交互、农历节日节气和休/班标记保留；选中节日说明对比度测试通过。

- [x] 秒表保持 HH:mm:ss.hh、突出主操作并弱化小数；显示切页继续/退出清零语义。

- [x] 注入时间覆盖视图切换后的累计；保留并运行暂停/继续/计圈/页面移除测试。

~~~powershell
flutter test test/clock_workspace_test.dart test/calendar_navigation_test.dart test/stopwatch_view_test.dart test/stopwatch_core_test.dart
~~~

## 任务 6 迷你组件

**新增：** mini_clock_view.dart、test/mini_clock_view_test.dart。
**修改：** main.dart 的原 _MiniView 接线，移除被替换的私有辅助类。

- [x] MiniClockView 接收窗口行为回调与显示参数，不创建 tray/controller。

- [x] 测试覆盖 260 × 260、单处时间日期、hover、Tab/Enter 与对应回调。

- [x] MouseRegion/Focus 显隐、180 ms 动画、隐藏 IgnorePointer 与稳定布局已实现并测试。

- [x] 迷你视图显示单处表盘、数字时间、日期；按钮独立响应，不拦截表盘拖动。
- [x] 鼠标主键按下表盘立即请求原生窗口移动。Widget 测试验证调用顺序，Windows release 实测窗口从 x=1660 移到 x=1610。

- [x] 实机验证 260 × 260 迷你窗、圆角 region、置顶、右上定位、主窗口 bounds 恢复，以及 360 × 100 高对比倒计时胶囊暂停/展开。
- [ ] 多屏/DPI 下实机确认圆角与位置变化；当前主机只有一台显示器。Explorer 通知区真实图标恢复仍需手动验收。

- [x] 运行迷你窗、窗口 bounds、偏好和计时胶囊回归：

~~~powershell
flutter test test/mini_clock_view_test.dart test/window_bounds_test.dart test/window_preferences_test.dart test/timer_capsule_test.dart
~~~

## 任务 7 AppShell 接线与导航回归

**修改：** lib/main.dart、test/widget_test.dart。

- [x] 主工作区、迷你视图接线完成；闹钟/倒计时/番茄钟/计时胶囊保留在更多功能，导航回归通过。

- [x] FlutterWindow 通道与 AppShell 回退接线完成。DWM System Backdrop 默认启用；legacy Accent Acrylic 仍需显式 dart-define。首次 DWM 配置移到 `runApp` 前，避免窗口先以不透明回退绘制首帧。
- [x] AppShell 管理 DWM 配置状态并在窗口形态切换后应用；API 状态清楚表示配置接受，失败使用 Flutter fallback。

- [x] 异步生命周期、窗口切换串行保护、通道解绑已实现。

- [x] 移除迷你退出黑背景，保留自动缩放阈值、置顶与位置恢复路径。

- [x] 应用回归覆盖主时钟、日历状态、更多功能与 420 宽布局。

~~~powershell
flutter test test/widget_test.dart test/clock_workspace_test.dart test/mini_clock_view_test.dart test/window_glass_test.dart
~~~

## 任务 8 整体验证与实机审美校准

**新增：** docs/superpowers/validation/2026-12-11-glass-redesign.md。
**截图：** screenshots/clock-calendar-glass-final/，仅本次实际应用截图。

- [x] Dart 格式化、`flutter analyze`、`flutter test`、Windows release build、`git diff --check` 全通过；收尾后 116 项测试。

~~~powershell
flutter analyze
flutter test
flutter build windows --release
git diff --check
~~~

记录退出码。分析、测试、构建通过不能代替真实 UI 验证。失败修复后重跑相关检查，最终完整分析与测试各通过一次。

- [x] 运行原项目目录 exe；本机 release 确认主日历、秒表路径、迷你表盘、hover/Tab/Enter 和真实拖动；保存主界面与迷你截图。
- [x] Release 实测 800 × 700 窄窗纵向重排、760 × 520 短窗滚动；月份网格可完整查看。
- [x] 模拟旧的 136 px 损坏主窗偏好后重启，release 回退到约 1106 × 753 默认尺寸；测试后恢复原偏好。

- [x] Windows 11 build 26200 实测默认 DWM Acrylic；高对比动态条纹在透明区域透出模糊后的颜色。关闭 DWM 能力后确认 Flutter 不透明回退仍可读。系统版本、API 结果和像素验证分别记录。

- [x] 进入/展开迷你至少 5 次；Tab/Enter 与 hover 有效。修复后 release 实测拖动与展开返回。
- [x] 主窗口保存尺寸跨重启恢复。
- [x] 实测关闭到托盘会隐藏窗口并保留进程；迷你透明窗口与 native region 的圆角组合实测通过。
- [ ] Explorer 通知区图标恢复点击待手动验收；用户本轮选择暂不睡眠，多屏/DPI 待连接第二显示器后实测。

- [x] 实机启动/计圈并跨日历与迷你检查累计；月份导航、农历、节气、节日显示正常；设置与次级功能回归通过。

- [x] 对照 GitHub 第 2 款参考复核方形表盘、外框刻度、四向数字、玻璃高光和青蓝秒针；亮暗高对比背景上的文字可读，连续扫秒正常。DWM Acrylic 实机条纹验证见验证记录。

- [x] 使用 open-code-review-delegate 覆盖审查并修复布局、日历对比度、导航文案、动画停刷、迷你拖动字级和生命周期缺陷；最终分析/测试通过。

- [x] 更新计划与验证记录；当前收尾后 `flutter analyze`、116 项 `flutter test`、隔离 Windows Release build 与 `git diff --check` 均通过。修复窗口 bounds 异步竞态、native DPI region 缓存、胶囊对比度与隐藏刷新，并让 DWM Acrylic 在首帧前初始化。

## 依赖顺序

任务 1 先完成。任务 2 的原生适配与任务 4 的独立几何可分工，任务 3 提供共享视觉接口后再执行任务 5、6。主代理在任务 7 顺序整合 main.dart，任务 8 验收。原生探针不通过时仍完成回退和 UI，明确保留玻璃能力限制。

## 设计覆盖自查

| 要求 | 任务 |
| --- | --- |
| 真实桌面背景模糊、明确回退 | 2、3、7、8 |
| 第 2 款方形表盘、外框刻度与扫秒 | 4、8 |
| 指针为主、数字为辅、单处日期 | 4、5、6 |
| 完整月历、农历、节日、节气、调休 | 5、8 |
| 秒表切页/迷你继续计时 | 5、7、8 |
| 迷你 hover、键盘、拖动、透明边角 | 6、8 |
| 保留次级功能及托盘、偏好 | 7、8 |
| 窄窗重排、不动业务内核与旧数据 | 5、6、7、8 |
| 分析、测试、Windows 构建、实际截图 | 1、8 |
