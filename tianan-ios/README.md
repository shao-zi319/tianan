# 题岸 · iOS / iPadOS

题岸让学生按学校、专业、学期和课程查找试卷，下载后可离线练习。此版以 Android 1.0.3 的界面和业务逻辑为基础，参考鸿蒙端的平板手写、题目解析和学习流程，使用 Swift、UIKit 和 WKWebView。**本项目由 AI 辅助完成**，包括移植、适配、测试和文档编写。

## 使用方式

1. 首次使用需联网。注册或登录，通过审核并选择学校与专业后，同步可用课程。打开试卷时下载题目和题图。离线时使用上次同步的权限和本机已缓存内容。
2. 在刷题和背题之间切换，支持单选、多选、判断、填空和简答。可选择即时判题、左右滑动切题或使用答题卡。交卷后查看逐题解析、错题、收藏及练习记录。解析和评论支持 Markdown、表格、数学公式与高亮。
3. 窄屏使用底部导航和弹出答题卡。可用宽度达到 760 点且高度达到 500 点时，主导航移至左侧，答题卡与试题并排。支持横竖屏、深色模式和减少动态效果。
4. 简答题点“手写作答”可用手指或兼容触控笔书写，支持整笔擦除、撤销、清空。切题保留笔迹，交卷后随本机记录回看。纯手写按未判定计 0.5 题并加入错题本。混合输入时 AI 只审查文字。退出未交卷的练习可能丢失作答。
5. 联网后可参与讨论。管理功能按服务端角色开放，包括账号审核、课程与试卷维护、题图上传和回收站。可选的 AI 讲解和简答审查需在应用内配置模型与密钥，可能产生费用。

与鸿蒙端仍有差异。此版没有个人试卷 AI 导入、导出、手写识别或笔的专用快捷手势。使用系统 HTTPS 信任链，不随包分发私有 CA 或证书指纹。

## 在 Mac 上构建

建议使用 Xcode 16 或更新版本和 iOS 17 及以上模拟器。工程不依赖 CocoaPods 或远程 Swift 包。

1. 在本目录创建仅本机使用的 `Local.xcconfig`，与 [Config.xcconfig](Config.xcconfig) 同级。将下面的保留示例域名替换为设备可访问的 [题岸网关](../tianan-server/README.md)，可加端口。保留 `$()`，避免 xcconfig 把连续斜线解析为注释。

   ```xcconfig
   TIANAN_ORIGIN = https:/$()/api.example.invalid
   ```

   只填写 HTTPS 源地址，不带路径、查询参数、账号或密码。客户端自动拼接 `/api/`。网关应直接响应请求，使用系统信任的有效证书。默认地址留空，可打开登录界面，无法登录同步。修改配置后重新构建。网关地址会写入构建产物，请勿在此处填写密钥。
2. 打开 `Tianan.xcodeproj`，选择 **Tianan** 方案和 iPhone 或 iPad 模拟器，按 ⌘R。真机运行请在本地 Signing & Capabilities 中设置自己的 Team 和唯一 Bundle Identifier，并确保设备可访问网关。请勿提交签名修改。
3. 也可在本目录进行无签名模拟器构建。

   ```sh
   xcodebuild -project Tianan.xcodeproj -scheme Tianan -configuration Debug \
     -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
   ```

## 工程与隐私

- [Sources/App.swift](Sources/App.swift) 管理窗口、安全区、边缘返回和消息桥。仅允许随包的本地主页面使用桥接接口。[Web](Web/) 作为完整目录复制到应用包，请保持目录结构。
- [Sources/Transport.swift](Sources/Transport.swift) 使用临时 URLSession 发送 HTTPS 请求，拒绝重定向。题图下载后验证 SHA-256。配置 AI 后，调用相关功能会将题目、选项、文字作答或参考答案发往所选服务。笔迹不上传。练习开始时可同步试卷标识、版本和时间。
- [Sources/Storage.swift](Sources/Storage.swift) 按网关隔离数据。会话令牌和模型配置存入本机钥匙串。缓存、设置和练习记录使用文件保护并排除备份。退出登录会保留学习记录，清除应用数据可能导致记录丢失。
- 仓库不提供真实网关、账号、模型密钥、证书、签名或个人数据。请保持本地配置与签名文件在版本控制之外。

## 本地验证

在完整仓库的本目录运行以下命令。测试读取相邻鸿蒙目录的解析样例并对比共用资源。独立构建应用无需这些样例。

```sh
npm install --no-save --package-lock=false playwright@1.48.2
npx playwright install webkit
node test.cjs
```

测试使用虚构账号和模拟响应，覆盖本地页面启动、未配置网关、登录、离线缓存、五种题型、手写记录、评分、评论、管理、图片和不同屏幕尺寸。Windows WebKit 的页面测试和 Swift 语法检查不能验证 Apple SDK 类型、签名或真机行为。本次未运行 Xcode。发布前请在 Mac 上构建并实测钥匙串、真实网关、相册、键盘、分屏、旋转及 Apple Pencil。

## 许可

遵循仓库 [MIT + NO CLAUDE（MITNC-1.0）](../LICENSE)。随附的 [KaTeX](Web/katex-license.txt) 和 [Marked](Web/marked-license.txt) 保留各自许可。
