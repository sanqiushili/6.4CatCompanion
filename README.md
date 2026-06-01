# CatCompanion

> 本项目是 rivecn 创办的 rive 中文系列课的其中一个实战案例，仅供学习交流。
> 
> 🔗 **课程地址**: 
> - [【FlowUs 息流】国内首个 Rive 动效零基础入门到实践中文系列课](https://flowus.cn/rivecn/share/66045888-ac2b-4cc6-bca9-243d0a5e7e0a?code=GV269A)
> - [Bilibili 课堂版](https://www.bilibili.com/cheese/play/ss797529906?bsource=link_copy)

一个 AppKit macOS 桌面悬浮角色应用，加载 `cat.riv` 并绑定 Rive View Model `Cat`：

- `status`: `Default` / `Music` / `Listen`
- `speed`: `BPM / 60`

## 运行

1. 用 Xcode 打开 `CatCompanion.xcodeproj`
2. 选择 `CatCompanion` scheme
3. Run

首次启动会请求屏幕与系统音频录制权限。授权后如果没有立刻生效，退出 App 再运行一次。

## 行为

- 透明无边框窗口，只显示 Rive 角色
- 鼠标拖动角色可移动窗口，松手后保存位置
- 窗口使用 `.screenSaver` level，保持在其他窗口上方
- 检测到系统音频后进入 `Music`，按简易能量峰值估算 BPM
- 点击角色进入 `Listen`，静默 2 秒后回到 `Music` 或 `Default`

## 说明

系统音频监听使用 `ScreenCaptureKit` 的 audio stream，不走麦克风。BPM 检测是轻量实时估算：对 PCM RMS 能量做峰值检测，再用峰值间隔中位数换算 BPM，适合驱动动画速度，不等同专业 DJ 级拍点分析。

## 开源协议

本项目采用 [GPLv3](LICENSE) 协议开源。版权所有 © 2026 三秋十李 Sergio by RiveCN.com。
