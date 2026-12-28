# 题岸 · Android 1.0.3

**本项目由 AI 辅助完成。** AI 参与代码编写、功能调试、测试和文档整理。应用内的模型审查与讲解为可选功能，日常刷题无需模型密钥。

题岸 Android 端面向手机和平板。用户登录后选择学校和专业，按课程下载试卷，离线练习并复盘。管理员可在授权范围内编辑题库、管理账号和查看最近练习。参见 [项目总览](../README.md) 和 [服务端说明](../tianan-server/README.md)。

| 项目 | 说明 |
| --- | --- |
| 应用标识 | `com.tianan.questions`，版本号 1000003 |
| 系统要求 | Android 8.0（API 26）及以上，目标 API 35，系统 WebView 需支持 ES2020 |
| 页面与交互 | [assets](assets/) 内置 HTML、CSS、JavaScript 和图标，支持平板分栏、深浅色和减少动画 |
| 原生功能 | [MainActivity.java](src/MainActivity.java) 负责 WebView、HTTPS、系统密钥库、文件读写、返回键和文件选择 |
| 工程结构 | 使用 [PowerShell 构建脚本](build.ps1) 调用 Android SDK 命令行工具，无需 Gradle |

## 从源码构建

在 Windows 上准备 PowerShell 7、Node.js 24、JDK 11 或兼容版本、Android SDK Platform 35 和 Build Tools 35.0.0。将 `node`、`java`、`javac`、`jar` 加入 PATH，设置 `ANDROID_HOME` 指向 SDK 根目录。以下命令从仓库根目录开始。

```powershell
cd tianan-android
./build.ps1
```

脚本检查 JavaScript 语法、编译资源与 Java、生成 DEX 并校验 APK 对齐。输出为 `build/Tianan-unsigned.apk`。默认未配置网关，可用于编译检查，登录和下载需要重新构建联网版本。SDK、预编译 APK 和开发者签名材料均未随源码分发。

如果本机 SDK 目录布局不同，可传入 `-BuildTools` 指定含有 aapt2、zipalign 和 lib/d8.jar 的目录，并通过 `-AndroidJar` 指定平台 android.jar。

### 配置服务端

先按 [服务端快速开始](../tianan-server/README.md) 建立账号与课程。在设备可访问的 HTTPS 网关后运行移动 API。管理网页仅供电脑本机使用。安卓端禁用明文 HTTP，不能直接使用鸿蒙 Debug 的回环 HTTP 地址。

在本机设置环境变量 `TIANAN_API_ORIGIN`，格式如 `https://api.example.invalid:8766`。示例地址无法联网，请替换为实际 HTTPS 来源，不含用户名、路径或查询参数。脚本自动追加 `/api/`。

```powershell
./build.ps1 -ApiOrigin $env:TIANAN_API_ORIGIN
```

默认信任 Android 系统证书。若使用专用 CA，请同时传入单张 PEM 格式的公开 CA 证书路径和服务器公钥 SPKI 的 Base64 编码 SHA-256 摘要。证书须覆盖所用域名或 IP。

```powershell
./build.ps1 -ApiOrigin $env:TIANAN_API_ORIGIN -CaFile $env:TIANAN_CA_FILE -PublicKeyPin $env:TIANAN_PUBLIC_KEY_PIN
```

各次构建使用独立的 `build/` 子目录生成 Target.java 和网络资源。配置后的 APK 和中间文件可能包含地址、公开证书与指纹，请勿提交。服务器私钥不应交给客户端。

### 签名与安装

构建脚本不创建、查找或读取个人签名。安装前使用自己的签名库和 Android SDK 的 apksigner。以下示例假定已将 Build Tools 和 adb 加入 PATH，`TIANAN_KEYSTORE` 指向仓库外的签名库。按工具提示输入口令。

```powershell
apksigner sign --ks $env:TIANAN_KEYSTORE --out build/Tianan.apk build/Tianan-unsigned.apk
apksigner verify --verbose build/Tianan.apk
adb install -r build/Tianan.apk
```

覆盖已有安装需使用兼容的签名。更换签名后请使用独立测试设备或模拟器，避免卸载导致本地数据丢失。

## 使用与数据流

1. **同步与练习**　首次登录和下载需联网。刷新目录后按最新授权显示课程，已缓存试卷按最近同步的权限离线使用。支持刷题、背题、即时判题、答题卡和长按进度条拖动跳题。
2. **交卷与复习**　单选、多选、判断按标准答案计分。填空题逐空核对，全部正确才得分，无标准答案时待自评。简答题空白计错，部分正确计半题。已作答但未获判定的简答按半对处理并记入错题本。可按科目使用错题与收藏组成独立练习卷。
3. **图片与讨论**　首次下载题图后校验摘要并缓存，点按可放大。题干、选项、解析和评论支持 Markdown，评论每条最多 500 字。参见 [题目示例](../tianan-harmonyos/题目解析示例.md) 和 [题图说明](../tianan-server/ip-gateway/题干图片使用与升级.md)。
4. **管理与同步**　在「我的 → 后台管理 → 账号管理」可按权限查看最近 5 套不同试卷及开始时间。最近练习同步不含作答和成绩。离线练习在下次同步或开始练习时补传。
5. **AI 功能**　可选 DeepSeek 或自定义 HTTPS 接口。配置后确认交卷可能批量发送未判定简答题、作答和参考答案。手动讲解会发送所选题目的相关内容。请先移除个人信息并了解服务商费用，取消等待无法撤回已经发出的请求。

登录凭据和模型配置通过 Android Keystore 管理的密钥加密。试卷缓存和学习记录保存在设备端。更换服务地址可能导致原凭据不可读取。清除应用数据或卸载会丢失本机记录。

## 回归测试与共享资源

从完整仓库运行测试，保留 Android、鸿蒙与服务端三个目录的相对位置。测试需要本机 Microsoft Edge 和可由 Node.js 加载的 Playwright。

```powershell
npm install --no-save --package-lock=false playwright
node test.cjs
```

测试使用模拟原生桥接、样卷和模拟 API，覆盖登录、离线菜单、五种题型、评分、题图、评论、AI 取消、管理员入口和平板布局。它不验证真机安装、真实账号或生产 HTTPS 连接。

常规构建直接使用随仓库提供的 `assets/core.js`。仅在计划同步跨端逻辑时运行 `node port.mjs`。它会从相邻的鸿蒙和服务端目录生成共享逻辑并复制 Markdown 和题图资源，不读取网关或签名配置。各端版本可能不同，运行后请审查差异并重新测试。

项目许可见 [MITNC-1.0](../LICENSE)。内置 [Marked](assets/marked-license.txt) 和 [KaTeX](assets/katex-license.txt) 分别保留原许可。
