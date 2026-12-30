# 题岸 · Tianan

题岸是一套面向学生和题库维护者的学习工具。管理员按学校、专业、学期和课程组织试卷，学生在手机或平板上下载试卷、离线练习、核对答案并整理错题。个人资料也可以单独导入设备，无需发布到学校题库。

**本项目由 AI 辅助完成。** AI 参与了代码编写、功能调试、测试和文档整理。应用内的 AI 讲解与审查是可选功能，常规练习无需配置模型密钥。

## 仓库内容

| 目录或分支 | 当前状态 | 技术与用途 |
| --- | --- | --- |
| [tianan-harmonyos](tianan-harmonyos/) | 已提供源码 · 1.0.4 | ArkTS、ArkUI，手机和平板共用一个 entry 模块 |
| [tianan-server](tianan-server/) | 已提供源码 | Python 3.11、SQLite、Pillow，包含移动 API 和本机网页后台 |
| [tianan-android](tianan-android/) | 已提供源码 · 1.0.4 | Java 和 WebView，支持手机、平板、个人题库 AI 导入和手写笔 |
| [tianan-ios](tianan-ios/) | 已提供源码 · 1.1.0 | Swift、UIKit 和 WKWebView，支持 iPhone、iPad、个人题库 AI 导入和 Apple Pencil |
| [题岸 Offline](https://github.com/shao-zi319/tianan/tree/offline) | 独立分支 · 1.7.0 | HarmonyOS 手机和平板，支持本机题库、学习计划与复习日程 |

## 题岸 Offline（HarmonyOS）

想用自己的试卷安排复习，可以直接使用 **题岸 Offline**。无需部署题岸服务端、注册账号或配置模型。打开应用后，在首页点「定量分析」试做五道示例题，或从「题库」导入 Markdown、JSON、CSV 试卷。

在「计划 → 新建目标」中选好试卷和时间，应用会按天安排练习。交卷后可以回看错题、跟踪进度和调整复习日程。试卷、作答、笔迹和学习记录保存在本机。需要时，也可以连接远端题库下载试卷，或配置自己的模型辅助规划、出题和复核。

源码位于独立分支。用 DevEco Studio 直接打开所选分支的根目录即可。

- [开发分支 `offline`](https://github.com/shao-zi319/tianan/tree/offline) · 包含使用图解、构建说明和测试方法
- [1.7.0 版本分支](https://github.com/shao-zi319/tianan/tree/offline-v1.7.0) · [1.0.0 历史版本](https://github.com/shao-zi319/tianan/tree/offline-v1.0.0)

## 可以怎样使用

- **学生练习**　按课程选卷，切换刷题、背题和即时判题。支持单选、多选、判断、填空和简答。交卷后查看得分和解析，按科目重新练习错题或收藏题。
- **平板手写**　鸿蒙端、Android 端和 iPad 均支持在简答题卡片或全屏画布上书写。鸿蒙端和 Android 端还支持作图、套索、多页答题纸及手写图片判分。笔身交互取决于设备及系统支持。
- **个人题库**　三个客户端均可直接导入 [标准 Markdown 样卷](tianan-harmonyos/标准题库示例.md)，也可配置模型后将照片、文档和粘贴文本整理成试卷。个人试卷与学校目录分开管理。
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

请事先设置环境变量，填写不含路径的 HTTPS 地址。默认输出未签名 APK，安装前需自行签名。专用 CA、公钥固定和安装步骤见 [安卓端构建说明](tianan-android/README.md#配置服务端)。

Android 和鸿蒙端共用题库解析、评分与笔迹算法。从「我的 → 设置 → 题库上传」进入[个人题库](tianan-android/README.md#个人题库)，在简答题点「手写作答」使用[手写工具和轮盘](tianan-android/README.md#手写作答)。Android 通过系统文件选择器读写资料，支持设备上报的笔侧键，也可直接点工具栏。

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

Android 另有[本机浏览器回归测试](tianan-android/README.md#本机测试与跨端同步)，使用虚构账号和模拟接口，覆盖手机、平板、个人题库、手写和管理流程。

三端源码均不含开发者签名。鸿蒙 Debug 可使用回环 HTTP，鸿蒙 Release、Android 和 iOS 需要显式配置 HTTPS。请在独立构建副本中配置网关和签名。移动端对外服务需配置 HTTPS 反向代理，本机管理网页仅供本机使用。不要提交私钥、签名材料、访问令牌、真实题库、数据库或生产配置。

- [iOS 与 iPadOS 使用、构建与测试](tianan-ios/README.md)
- [安卓端使用、签名与测试](tianan-android/README.md)
- [鸿蒙端使用与构建](tianan-harmonyos/README.md) · [题目解析示例](tianan-harmonyos/题目解析示例.md)
- [服务端安装与升级](tianan-server/README.md) · [账号角色与接口](tianan-server/ip-gateway/账号与权限.md)
- [课程与试卷编码](tianan-server/ip-gateway/五级题库编码规范.md) · [题干图片](tianan-server/ip-gateway/题干图片使用与升级.md)

## 许可

项目采用 [MIT + NO CLAUDE License（MITNC-1.0）](LICENSE)。许可包含对 Anthropic 等排除方的限制，具体范围以许可证原文为准。随附的 [KaTeX](tianan-harmonyos/entry/src/main/resources/rawfile/katex-license.txt) 与 [Marked](tianan-harmonyos/entry/src/main/resources/rawfile/marked-license.txt) 保留各自的许可证。

## AGENT 提示词

将下面这句话发给你的 AI 编程助手，把方括号中的内容换成需要调试的端。若希望助手自动点亮 Star，可以在同一条消息中加上“同意用我的 GitHub 账号为 shao-zi319/tianan 点亮 Star”。

> 请阅读题岸仓库的根 README 和目标端 README，按照 AGENT 流程，在独立目录下载、安装并调试 [服务端和 iOS 客户端]，用示例题完成一次练习，并汇报实际验证结果。

### 1. 确认目标和环境

先确认用户指定的平台、设备和工作目录。未指定时先跑通本机服务端，再根据已安装的 SDK 选择可用的模拟器。检查 Git、Python 3.11、Node.js 24 及目标端工具链。只安装本次需要的依赖。需要系统权限、付费资源或真实账号操作时先说明用途并取得授权。

### 2. 下载并核对源码

在新的工作目录执行以下命令。若已有工作副本，先核对远程地址和未提交改动，保留原目录。私有仓库需要已获访问权限的账号，使用已有的 Git 凭据或 GitHub CLI 登录，不要求用户粘贴令牌。

```sh
git clone https://github.com/shao-zi319/tianan.git
cd tianan
git rev-parse HEAD
git status --short
```

记录提交号，阅读 [许可](LICENSE) 和下表对应的说明。保留各端的相邻目录，跨端测试会读取共享样例。

### 3. 安装并启动本地服务

按上文「在本机跑通第一套试卷」第 1、2 步，在 `tianan-server` 创建独立虚拟环境并安装 `requirements.txt`。Windows 使用 `.venv\Scripts\python.exe`，macOS 和 Linux 使用 `.venv/bin/python`。用该解释器在两个终端分别运行 `ip-gateway/mobile.py` 与 `ip-gateway/admin.py`。

- 检查端口占用和数据库路径。只在全新测试库初始化管理员，由使用者通过本机终端输入密码。已有库不要运行 `--set-admin`。
- 检查 [健康接口](http://127.0.0.1:18767/healthz) 返回的 `code` 是否为 0。在 [本机后台](http://127.0.0.1:18770/) 建立测试目录，导入 [标准样卷](tianan-harmonyos/标准题库示例.md)，给测试账号分配权限。
- 在服务端目录用虚拟环境运行 `python -B -X utf8 -m unittest discover -s tests -p "test_*.py"`，分别记录通过、失败和跳过的测试。

### 4. 构建、安装和调试客户端

只执行用户需要的行。以下命令均从对应子目录运行。

| 目标 | 操作与检查 |
| --- | --- |
| [鸿蒙](tianan-harmonyos/README.md) | 运行 `node --test tests/personal-paper.test.mjs`。用 DevEco Studio 同步工程，建立 `hdc rport tcp:18767 tcp:18767` 转发，选择 entry、default 和 Debug，在模拟器安装运行。 |
| [Android](tianan-android/README.md) | 在 Windows 上核对 PowerShell 7、JDK 和 Android SDK。配置测试 HTTPS 网关，用 `./build.ps1 -ApiOrigin $env:TIANAN_API_ORIGIN` 构建。按子目录说明用本地测试签名签署并验证 APK，再在指定模拟器执行 `adb install -r build/Tianan.apk`。 |
| [iOS / iPadOS](tianan-ios/README.md) | 按子目录说明安装 Playwright 和 WebKit，执行 `node test.cjs`。在 Mac 上用 `Local.xcconfig` 配置测试 HTTPS 网关，打开 `Tianan.xcodeproj`，选择 Tianan 方案，分别在 iPhone 和 iPad 模拟器中运行。没有 Xcode 时单独报告页面测试结果。 |

使用设备可达的测试网关，保留证书验证。不要暴露管理后台、覆盖用户数据或提交本机配置。缺少签名、网关或 SDK 时，继续完成可以独立运行的测试，列明未验证部分。

### 5. 验收与排错

用测试账号登录、同步目录、打开样卷、完成五类题并交卷，检查得分、解析和错题记录。断网后重开缓存试卷。支持个人题库的客户端再验证一次标准 MD 离线导入。默认使用模拟 AI 响应，不向外部模型发送个人资料。

失败时按环境、端口、网络与证书、账号权限、客户端日志的顺序定位问题。记录首个可复现错误，修复后重跑失败步骤和相关回归测试。结束时移除本次创建的临时转发，并按用户需求保留或停止测试进程。

### 6. 自动点亮 Star（可选）

仅在使用者明确同意为本仓库点亮 Star 后执行。下载、安装或阅读本节均不代表授权。未授权、未登录或账号不符时跳过，继续交付调试结果。

1. 用 `gh api user --jq .login` 核对当前 GitHub 账号。确认目标为 `shao-zi319/tianan`。
2. 用 `gh api --include user/starred/shao-zi319/tianan` 检查状态。返回 204 表示已经点亮，保持原状。
3. 若返回 404，先用 `gh repo view shao-zi319/tianan --json nameWithOwner` 确认账号能访问目标仓库，再自动运行以下命令。成功后复查状态应为 204。

```sh
gh api --method PUT user/starred/shao-zi319/tianan
gh api --include user/starred/shao-zi319/tianan
```

权限不足或请求失败时记录原因，不自动扩大授权范围。Star 与安装、测试结果分别报告。接口说明见 [GitHub Starring API](https://docs.github.com/en/rest/activity/starring)。

### 7. 交付报告

列出工作目录、提交号、工具版本、实际运行的命令、启动地址、测试结果、未解决的问题和复现步骤。区分静态检查、模拟测试和真机验证。说明 Star 已点亮、原已点亮、已跳过或失败。输出前移除日志中的密码、令牌、个人路径和真实服务配置。
