# 照片压缩

设定照片的文件大小和像素要求，预览并导出达标的 JPG。Windows、macOS 和 Android 版共用同一套压缩逻辑，压缩在本机完成，应用不会上传照片。

## 下载与安装

在 [最新发布页](https://github.com/OscarJHLin/photo-size-tool/releases/latest) 选择对应的文件。

| 平台 | 下载文件 | 如何打开 |
| --- | --- | --- |
| Windows 11（x64） | `PhotoSizeTool-1.0.1-Windows-x64.zip` | 解压整个文件夹，再双击 `照片压缩.exe`。需要 [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/)。 |
| macOS 12 或更新版本 | `PhotoSizeTool-1.0.1-macOS-universal.zip` | 解压并打开「照片压缩.app」。通用包包含 Apple 芯片和 Intel 两种架构。 |
| Android 8.0 或更新版本 | `PhotoSizeTool-1.0.1-Android.apk` | 下载 APK 后打开系统安装器。按系统提示允许当前来源安装，并使用已更新的 Android System WebView。 |

Windows 版未使用可信发布者证书，macOS 版使用临时签名、未经 Apple 公证。系统可能显示发布者验证提示。确认下载自本仓库并核对发布页的 SHA-256 后，按 [Apple 的说明](https://support.apple.com/zh-cn/102445)处理 macOS 提示。也可以直接在浏览器打开仓库里的 [`index.html`](index.html) 使用。

## 使用场景

- **报名照片**。在上传前将 JPG 处理到「100 KB 以内」，或同时满足「20–50 KB、480 × 640 像素」。
- **网页和表单附件**。遇到单张图片的大小限制时，保留原尺寸压缩，或允许等比例缩小。
- **邮件和文档配图**。从 PNG、WebP 或已有 JPG 生成体积更小的 JPG，保存为新文件。

## 用法

1. 选择一张 JPG、PNG 或 WebP。桌面版也可把照片拖进预览区。
2. 选择「不超过」或「指定范围」，填写文件大小。工具按 **1 KB = 1,000 字节**核对。
3. 有像素要求时同时填写宽和高。工具会按目标比例居中裁切并锁定输出尺寸。宽高留空时默认保留原尺寸，按需勾选「达不到目标时，允许等比例缩小」。
4. 点「压缩照片」，确认结果后下载或保存 JPG。工具会显示实际大小和像素；当前设置达不到时会提示调整要求。

每次处理一张静态照片。导出为 JPG 时，透明区域会填白。已满足体积要求的 JPG 在无需调整像素时可保留原文件。预览支持切换原图和压缩结果。

## 从源码构建

先在浏览器打开 `index.html`，可直接验证页面。三个原生外壳在构建时都使用这个文件。

| 平台 | 构建环境 | 命令 |
| --- | --- | --- |
| Windows | Windows、PowerShell 7、Visual Studio C++ Build Tools | `pwsh -File desktop/windows/package.ps1 -OutputZip PhotoSizeTool-1.0.1-Windows-x64.zip` |
| macOS | macOS、Xcode Command Line Tools | `bash desktop/macos/package.sh PhotoSizeTool-1.0.1-macOS-universal.zip` |
| Android | JDK 17 或 21、Android SDK API 35、Build Tools 35.0.0 | `bash android/package.sh PhotoSizeTool-1.0.1-Android.apk` |

Android 发行包使用项目专用签名。自行构建时可提供 `ANDROID_KEYSTORE`、`ANDROID_KEYSTORE_PASSWORD` 和 `ANDROID_KEY_ALIAS`。更新已安装的发行版需要同一个签名。
