# 微信输入法听写静音

FineTune 中文社区版从 v1.0.1 开始支持微信输入法听写静音。下载见 [GitHub Releases](https://github.com/Devin-026/FineTune/releases)。从源码构建时，请在 Xcode 中打开 FineTune.xcodeproj，选择 FineTune 方案。

## 使用

- 菜单栏 → FineTune → 窗口底部的「听写静音」可以快速开关。
- 设置 → 通用 → 微信输入法语音输入中可以更改静音范围。默认只静音当前默认的 USB、蓝牙或耳机口输出。取消「仅限外接音频设备」可应用到内置扬声器。
- 照常使用微信输入法。自动静音期间音乐照常前进。微信输入法释放麦克风后约半秒恢复。原本已静音的设备保持静音。
- 触发依据是微信输入法进程的系统麦克风占用标记。新增逻辑不录音、不读键盘或输入文本。同一进程的录音功能也可能触发，会议软件单独开麦不会触发。听写时，这个输出上的其他声音也会受影响。
- 优先使用设备静音，其次暂时把设备音量调为零。若设备不支持上述控制，则临时将由 FineTune 管理且单独路由到该设备的应用增益降为零。此时被忽略、绕过 FineTune 或同时输出到多个设备的应用可能仍会播放。软件控制需要 FineTune 原有的音频权限。
- 如果应用意外退出时设备仍静音，可用音量键恢复。需要回退时，退出 FineTune，将备份解压并用其中的 FineTune.app 替换新版。

## 相关代码

FineTune/Audio/Engine/WeTypeMuteController.swift 在 FineTuneApp 中随应用启动和退出。AudioEngine 负责临时软件增益。SettingsManager 保存开关，旧设置缺少这两个字段时默认启用。界面和翻译位于 MenuBarPopupView、GeneralTab 和 Localizable.xcstrings。测试见 FineTuneTests/WeTypeMuteTests.swift。
