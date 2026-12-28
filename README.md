# 题岸 · Tianan

题岸是一套面向学生和题库维护者的学习工具。管理员按学校、专业、学期和课程组织试卷，学生在手机或平板上下载试卷、离线练习、核对答案并整理错题。个人资料也可以单独导入设备，无需发布到学校题库。

**本项目由 AI 辅助完成。** AI 参与了代码编写、功能调试、测试和文档整理。应用内的 AI 讲解与审查是可选功能，常规练习无需配置模型密钥。

## 仓库内容

| 目录 | 当前状态 | 技术与用途 |
| --- | --- | --- |
| [tianan-harmonyos](tianan-harmonyos/) | 已提供源码 · 1.0.4 | ArkTS、ArkUI，手机和平板共用一个 entry 模块 |
| [tianan-server](tianan-server/) | 已提供源码 | Python 3.11、SQLite、Pillow，包含移动 API 和本机网页后台 |
| [tianan-android](tianan-android/) | 已提供源码 · 1.0.3 | Java 和 WebView，支持手机、平板和离线练习 |
| [tianan-ios](tianan-ios/) | 已提供源码 · 1.1.0 | Swift、UIKit 和 WKWebView，支持 iPhone、iPad、个人题库 AI 导入和 Apple Pencil |

## 可以怎样使用

- **学生练习**　按课程选卷，切换刷题、背题和即时判题。支持单选、多选、判断、填空和简答。交卷后查看得分和解析，按科目重新练习错题或收藏题。
- **平板手写**　鸿蒙端和 iPad 可在简答题卡片或全屏画布中作答，使用画笔和橡皮。部分笔身交互取决于设备及系统支持。
- **个人题库**　鸿蒙端和 iOS 端可直接导入 [标准 Markdown 样卷](tianan-harmonyos/标准题库示例.md)，也可配置模型后将照片、文档和粘贴文本整理成试卷。个人试卷与学校目录分开管理。
- **讨论与讲解**　有练习权限的用户可联网评论、回复和点赞。配置模型后可请求客观题讲解或简答题审查。生成的答案和解析需自行核对。
- **题库维护**　按角色管理账号和课程授权，批量导入题库、编辑题干图片、更新试卷版本。可见范围和练习权限分别设置，课程可关联多个专业。

## 在本机跑通第一套试卷

以下以 Windows PowerShell、Python 3.11 和已安装 HarmonyOS 5.0.0（API 12）SDK 的 DevEco Studio 为例。仓库不含预设账号、真实题库和生产连接配置。

### 1. 启动移动接口

从仓库根目录执行以下命令。首次设置管理员时按提示输入两次密码。已有同名管理员时，`--set-admin` 会重置密码并注销其会话，日常启动只需运行最后一行。

```powershell
cd tianan-server
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -B -X utf8 ip-gateway/mobile.py --set-admin admin
.\.venv\Scripts\python.exe -B -X utf8 ip-gateway/mobile.py
```

### 2. 建立本机目录

另开终端，从仓库根目录运行以下命令。健康检查应返回 `code=0`。

```powershell
cd tianan-server
Invoke-RestMethod http://127.0.0.1:18767/healthz
.\.venv\Scripts\python.exe -B -X utf8 ip-gateway/admin.py
```

打开 [本机管理后台](http://127.0.0.1:18770/)，使用刚创建的管理员登录。依次添加学校、专业、学期和课程，录入一份试卷或按 [批量导入说明](tianan-server/ip-gateway/管理后台使用说明.md) 导入 Markdown。两个服务默认共用 `tianan-server/ip-gateway/admin.sqlite3`。

### 3. 连接鸿蒙客户端

用 DevEco Studio 打开 `tianan-harmonyos`，同步工程，选择 `entry`、`default` 和 Debug。启动模拟器，在可调用 hdc 的终端执行端口转发。

```sh
hdc rport tcp:18767 tcp:18767
```

运行应用，注册测试账号并选择对应学校及专业。如果启用了等待授权，先由管理员分配可见范围和练习权限。下载试卷并交卷，再断网重开缓存试卷，确认离线练习可用。结束后用 `hdc rport rm tcp:18767 tcp:18767` 解除转发，在服务终端按 Ctrl+C 停止进程。

### 4. 连接 Android 客户端

进入 [Android 工程](tianan-android/README.md)，在 Windows 上使用 PowerShell 7、JDK、Node.js 24 和 Android SDK 构建。最低系统版本为 Android 8.0（API 26），目标 API 35。安卓端使用 HTTPS，需先为移动接口配置设备可访问的 HTTPS 网关。

```powershell
cd tianan-android
./build.ps1 -ApiOrigin $env:TIANAN_API_ORIGIN
```

请事先设置环境变量，填写不含路径的 HTTPS 地址。默认输出未签名 APK，安装前需自行签名。专用 CA、公钥固定和安装步骤见 [安卓端构建说明](tianan-android/README.md#配置服务端)。个人题库导入及全屏手写说明适用于鸿蒙端和 iOS 端。

### 5. 连接 iPhone 和 iPad

进入 [iOS 工程](tianan-ios/README.md)，在 Mac 上用 Xcode 打开 `Tianan.xcodeproj`。最低系统版本为 iOS / iPadOS 17。用本地 `Local.xcconfig` 配置 HTTPS 网关，选择 Tianan 方案运行。默认没有服务器地址或签名团队。iPad 宽屏并排显示试题和答题卡。简答笔迹只保存在设备上，纯手写按未判定计半分。从「题库 → 我的上传」导入个人试卷。支持 Apple Pencil 双击切换橡皮、Apple Pencil Pro 轻捏开关轮盘。详见 [个人题库](tianan-ios/README.md#个人题库) 和 [手写操作](tianan-ios/README.md#apple-pencil-与手写)。

## 数据流与隐私

| 数据 | 存储或传输方式 |
| --- | --- |
| 账号、授权、学校题库、题图、讨论 | 由服务端 SQLite 保存。客户端联网校验权限并缓存可练习的试卷 |
| 成绩、错题、收藏、个人试卷 | 保存在设备应用目录，按账号与专业隔离。卸载或清除数据前先导出重要个人试卷 |
| 最近练习 | 学校试卷同步试卷标识、版本及开始时间，供管理员查看最近练习。该记录不含答案和成绩 |
| AI 请求 | 启用相应功能后，所选题目、作答或附件会发送给配置的模型服务商。请先遮盖个人信息并了解费用。鸿蒙端使用安全存储，安卓端使用 Android Keystore，iOS 使用钥匙串保护凭据 |

离线时使用最近同步的权限。服务端撤销权限后，离线设备可能仍能打开已有缓存，直到下次同步。

## 测试与部署

以下命令从仓库根目录运行，需 Node.js 24 和已安装服务端依赖的 Python 环境。缺少原始题库时，服务端跳过三项依赖历史数据的测试。

```sh
node --test tianan-harmonyos/tests/personal-paper.test.mjs
python -B -X utf8 -m unittest discover -s tianan-server/tests -p "test_*.py"
```

三端源码均不含开发者签名。鸿蒙 Debug 可使用回环 HTTP，鸿蒙 Release、Android 和 iOS 需要显式配置 HTTPS。请在独立构建副本中配置网关和签名。移动端对外服务需配置 HTTPS 反向代理，本机管理网页仅供本机使用。不要提交私钥、签名材料、访问令牌、真实题库、数据库或生产配置。

- [iOS 与 iPadOS 使用、构建与测试](tianan-ios/README.md)
- [安卓端使用、签名与测试](tianan-android/README.md)
- [鸿蒙端使用与构建](tianan-harmonyos/README.md) · [题目解析示例](tianan-harmonyos/题目解析示例.md)
- [服务端安装与升级](tianan-server/README.md) · [账号角色与接口](tianan-server/ip-gateway/账号与权限.md)
- [课程与试卷编码](tianan-server/ip-gateway/五级题库编码规范.md) · [题干图片](tianan-server/ip-gateway/题干图片使用与升级.md)

## 许可

项目采用 [MIT + NO CLAUDE License（MITNC-1.0）](LICENSE)。许可包含对 Anthropic 等排除方的限制，具体范围以许可证原文为准。随附的 [KaTeX](tianan-harmonyos/entry/src/main/resources/rawfile/katex-license.txt) 与 [Marked](tianan-harmonyos/entry/src/main/resources/rawfile/marked-license.txt) 保留各自的许可证。
