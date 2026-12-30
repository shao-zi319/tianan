# 题岸 Offline · HarmonyOS

打开就能刷题。首页延续题岸的最近练习和科目入口，题库管理本机试卷，「我的」汇总错题、收藏和记录。需要安排进度时，再从「计划」开始。手机底栏和平板左栏的四个入口依次为「首页、题库、我的、计划」。平板左下角保留「设置」，手机和平板也可从「我的」里的独立设置卡片调整外观、动效、判题和手写偏好。

![题岸平板首页，定量分析科目和启用计划后的今日提醒](docs/screens/tablet-home.jpg)

## 从哪里开始

- **先做题**　在首页点「定量分析」试做五道示例题，或在「题库」导入 Markdown、JSON、CSV。选科目和试卷即可刷题或背题。退出可保存进度。
- **从远端取卷**　在「设置 → 题库 → 远端题库」填写管理员提供的地址，或跟随[图文教程](docs/远端题库.md)搭建自己的[题岸服务端](https://github.com/shao-zi319/tianan/tree/main/tianan-server)。选卷预览后保存到本机，断开连接仍可练习。
- **按试卷制定计划**　在「计划 → 新建目标」选[从远端题库制定计划](docs/从远端题库制定计划.md)，跨课程选择试卷。保存后可预览并确认发送题干，让自己的模型归纳考点、逐题分组，也可以直接在本机按卷排期。
- **加一个计划**　打开「计划」，选择一个方向，点「直接选内容」采用推荐节奏。也可以按方向、起点、时间、内容、确认五步调整。已经在刷题时，点「从当前空间制定计划」沿用原题库。也可新建独立目标，或选「试学定量分析」体验内置讲义和练习。
- **开始联动**　启用后，首页会显示今日安排。计划里的练习自动跟踪进度。平常从题库做题，交卷后也可选一项任务，或按知识点一次计入多项练习。同一张卷的每道题和总用时各计一次。未作答和背题不会增加任务完成数。
- **保管资料**　从「我的 → 备份与恢复」导出当前空间，换设备时恢复成独立副本。建议选密码加密。普通备份是明文，应用 PIN 仅保护本机界面。

| 平板新建目标 | 手机引导 |
| --- | --- |
| <img src="docs/screens/tablet-guide.jpg" alt="按步骤选择学习方向" width="640"> | <img src="docs/screens/phone-guide.jpg" alt="选择基础和学习偏好" width="185"> |

| 平板答题 | 手机计划 |
| --- | --- |
| <img src="docs/screens/tablet-question.jpg" alt="题岸答题与右侧答题卡" width="640"> | <img src="docs/screens/phone-14-today.jpg" alt="手机今日计划" width="185"> |

## 计划里有什么

**今日**只放下一步、最近任务和每日回顾。题量不足时可直接补题，生成的题优先核验，完成后入口自动收起。**学习工具**按课程、练习、助手分组。**进度**用来查看报告、日程和目标。

新建目标时可直接导入讲义，按章节整理知识点，或勾选片段交给自己的模型起草。审阅学习范围和日程后再启用。出题按缺口分批，核验时可对照原文。生成互动课堂时已带入本节课名、目标和关联片段，选好讲法后查看发送内容。所有模型请求都需要主动确认。

计划预览中可选「灵活推荐」「每周巩固」或「定期模拟」。启用后从「进度 → 复习日程」预览修改。小结和测验只占用余量，到期复习和主要任务优先。出题可先补今日缺口，课堂可用本地笔记或资料自学。草稿、正式计划、待核验题目分别保存。

| 规划前选取资料 | 按需建库 | 课堂引导 |
| --- | --- | --- |
| ![选择资料](docs/screens/tablet-14-source.jpg) | ![出题](docs/screens/tablet-14-bank.jpg) | ![互动课堂](docs/screens/tablet-14-lesson.jpg) |

月历可拖动或点选改期。三栏学习台可对照讲义、笔记和自测题，手机上可分栏切换。互动课堂支持保存、调参、分步演示和离线重放。

![每周巩固和复习日程](docs/screens/tablet-14-dark.jpg)

![三栏学习台，目录、原文与笔记](docs/screens/tablet-14-desk.jpg)

## 用题库规划学习

新建目标时选卷，应用会自动填写课程名称。核对卷名、题数、重复和冲突后，保存到独立空间。模型规划支持逐批预览和中断后继续。可以按题干查找考点、改正分组、查看未覆盖内容，确认后再启用。已有计划也能从「学习工具 → 练习」补卷并调整。

| 按课程选卷 | 核对题目 | 按卷复习 |
| --- | --- | --- |
| <img src="docs/screens/phone-16-choose.jpg" width="205" alt="跨课选择三套卷"> | <img src="docs/screens/phone-16-lookup.jpg" width="205" alt="按题干查找并更改知识点"> | <img src="docs/screens/phone-16-progress.jpg" width="205" alt="已关联、已答、到期复习"> |

没有讲义时，学习台也能展示关联例题。可选一道题准备课堂，或直接开始专项练习。「计划 → 进度 → 用卷进度」可以按卷查看已答、到期以及各知识点的下一项任务。详见[手机和平板图解](docs/从远端题库制定计划.md)。

## 让题目、讲义和课堂一起用

1. **查找依据**　在「计划 → 学习工具 → 课程 → 资料与笔记」导入讲义。AI 规划时点「用试卷内容查找教材」，可以仅在本机匹配，也可预览并确认向量查询。最多带回 6 段，先对照原文再发送。
2. **检查计划**　查看每个考点对应的题干和教材节选。需要第二个模型检查时，点「协作复核」。逐条选用修改建议，本机重新检查日程，确认后才启用。
3. **从课堂出题**　给例题选一段主要原文，按需增加补充依据。可试播、修改、保存课堂，接着按本节生成练习。批量复核时隐藏参考答案，分歧由你逐题决定。交卷后可以继续看复习建议。
4. **保留学习过程**　把导师问答整理为可回看来源的笔记。备份保留学习成果、引用和已存复核意见，换机后重新配置连接并按需建索引。

| 按任务分配模型 | 手机查找依据 |
| --- | --- |
| <img src="docs/screens/tablet-17-roles.jpg" alt="在平板上分别设置八类模型任务" width="640"> | <img src="docs/screens/phone-17-search.jpg" alt="手机上核对用试卷生成的检索文字" width="185"> |

[查看完整操作图解与异常处理](docs/向量检索与多模型协作.md) · [1.7 验收范围与实测结果](docs/1.7-逐项验收.md)

## 自建题库

手机从「我的 → 设置」进入，平板也可以直接点左下角「设置」。默认没有题库地址。配置后可分别管理账号、学校与专业，按课程预览有权练习的试卷。「导入题库」也会显示「从远端题库取卷」。确认前可选择当前空间的知识点，导入后沿用题岸的练习、错题、复习和计划统计。

| 手机设置 | 平板选卷 |
| --- | --- |
| <img src="docs/screens/phone-15-settings.jpg" alt="填写服务地址或打开图文教程" width="185"> | <img src="docs/screens/tablet-15-catalog.jpg" alt="按账号权限显示课程与试卷" width="640"> |

## 数据与模型

不需要题岸服务器、账号或模型。资料、题目、作答、笔迹、计划和笔记保存在本机。联网入口分为用户选择的远端题库和模型服务，默认均未配置。题库只在主动测试、登录、选择专业、刷新、取卷和退出时访问用户指定的地址，不上传作答、笔记或学习进度。教程里的 GitHub 链接经点击交由外部应用打开。

对话和生成使用用户配置的 Chat Completions 兼容 API。向量检索可单独接入 Embeddings。内置 OpenAI、Kimi、智谱、DeepSeek 和 Kimi 国际的接口地址模板，也可以自定义。初次安装没有已启用的连接、密钥或预置模型清单。点「获取模型列表」并确认后，向该服务实时查询，选定后只保存所选 ID。可按规划、课程、出题、导师、复核、向量检索、摘要与笔记、错因诊断分别选择连接，设置请求次数和估算费用上限，也能暂停所有模型请求。

取卷只会在本机保存。按卷规划需要另行确认发送给模型的题干节选、临时题号、题型、题图标志、卷名和课程名。规划不会额外附上选项、答案、解析、题图、题库凭据或个人作答。目标、标题和题干本身仍可能含个人信息。

模型可能出错、留存输入或计费。请查看请求预览，尤其注意可选手写图。生成题进入待核验队列。本机检索使用关键词和相邻字词相似度。可选的向量建库会把预览中列出的正文发给指定服务，混合查询只发送查询文字。索引保存在本机，断网可用文字检索。图片或扫描页可手动校订，设备支持时可用系统本机文字识别。

| 平板接入 | 手机接入 |
| --- | --- |
| <img src="docs/screens/tablet-models.jpg" alt="提供商下拉菜单" width="640"> | <img src="docs/screens/phone-models.jpg" alt="手机模型选择" width="185"> |

## 文档与样例

- [1.7 逐项验收](docs/1.7-逐项验收.md) · [向量检索与多模型协作](docs/向量检索与多模型协作.md)
- [1.6 逐项验收](docs/1.6-逐项验收.md) · [从远端题库制定计划](docs/从远端题库制定计划.md)
- [1.5 远端题库验收](docs/1.5-远端题库验收.md) · [服务器配置图解](docs/远端题库.md) · [GitHub 服务端](https://github.com/shao-zi319/tianan/tree/main/tianan-server)
- [1.4 逐项验收](docs/1.4-逐项验收.md) · [历史验收](docs/1.3-逐项验收.md) · [目标与 AI 规划](docs/目标与资料.md) · [题库建设](docs/题库建设与分批出题.md) · [每日回顾](docs/每日回顾与顺延.md)
- [本机 PIN](docs/本机隐私保护.md) · [加密备份](docs/加密备份.md) · [本地诊断](docs/本地诊断.md)
- [1.2 历史记录](docs/1.2-逐项验收.md) · [逐页对照](docs/首页题库逐页对照.md) · [答题与动效](docs/答题逐页对照.md) · [计划联动](docs/计划联动.md) · [模型接入](docs/模型接入.md)
- [使用指南](docs/使用指南.md) · [目标与资料](docs/目标与资料.md) · [题库与扩展题型](docs/题库与扩展题型.md) · [刷题与课堂](docs/刷题与课堂.md)
- [1.1 历史记录](docs/1.1-逐项验收.md) · [1.0 历史记录](docs/验收记录.md) · [备份格式](docs/备份格式.md) · [第三方声明](THIRD_PARTY_NOTICES.md)
- [标准五题](标准题库示例.md) · [六种扩展题型](docs/examples/extended.md) · [JSON 样例](docs/examples/questions.json) · [CSV 样例](docs/examples/questions.csv)

## 构建鸿蒙应用

项目根目录就是 DevEco Studio 工程。应用标识为 `com.tianan.offline`，版本 `1.7.0`。支持 phone 和 tablet，工程的 compatible / target 配置均为 `5.0.0(12)`。本次构建使用 Windows、DevEco Studio `26.0.0.821` 和本机 OpenHarmony SDK `26.0.0.105`。低版本兼容性仍需真机测试。

**使用 IDE**　打开本目录，选择 `entry` 和目标模拟器运行。工程不包含开发者签名、证书或私钥。真机安装或分发请在自己的本地副本配置匹配包名的签名，避免把签名材料和修改后的签名配置提交到仓库。

**Windows 命令行**　在项目根目录运行以下 PowerShell 命令。`$Studio` 指向包含 `jbr`、`tools`、`sdk` 的安装目录。也可设置环境变量 `DEVECO_STUDIO_HOME` 后省略 `-Studio`。

```powershell
$Studio = Read-Host 'DevEco Studio 安装目录'
./tools/build.ps1 -Studio $Studio -Mode debug
./tools/build.ps1 -Studio $Studio -Mode release
```

脚本检查 HAP 的实际包名、构建模式、权限、字节码和随包资源。两种构建都写入 `entry/build/default/outputs/default/entry-default-unsigned.hap`，需要保留时请在下一次编译前复制。未签名包只适用于允许相应调试安装的环境。项目无业务依赖包需要另外部署，SDK 和构建工具需已就绪。

## 复现验证

使用 Node.js 24（本次为 24.21.0），无需安装 npm 依赖。测试载入应用实际的 ArkTS 领域逻辑和随包渲染脚本，端侧的 ArkUI、文件选择器、数据库和安全资产能力需结合模拟器验证。

```powershell
node --test --test-reporter=spec tests/*.test.mjs
node tools/audit.mjs
node tools/audit.mjs --tracked
```

`--tracked` 用于 Git 工作区。检查刚解压且尚未构建的源码时改用 `node tools/audit.mjs --archive`。静态检查是发布前辅助措施，仍需人工核对提交历史、数据来源与分发权利。

可选的真实服务端联调需要本地的 [题岸服务端](https://github.com/shao-zi319/tianan/tree/main/tianan-server)、Python 3.11 和该项目的依赖。在客户端工程目录运行 `node tests/check-server.mjs ../tianan-server`，路径改为自己的服务端目录。测试仅在回环地址创建临时服务和全新数据库，结束自动清理。可用环境变量 `PYTHON` 指定安装了 Pillow 的 Python 解释器。

如需从系统权限层验证离线闭环，可在未签名源码上运行下列命令。脚本在 `.local` 下新建验证副本，更改显示名和包名，去掉全部申请权限。原工程保持不变。

```powershell
./tools/build.ps1 -Studio $Studio -Mode debug -Proof
```

验证包名为 `com.tianan.offline.proof`。标准包仅声明 `ohos.permission.INTERNET` 供可选模型和自建题库使用。验证副本和本地 API 测试桩都不参与标准包运行。

## 源码导航

| 目录 | 用途 |
| --- | --- |
| [domain](entry/src/main/ets/domain) | 知识点和计划、题库、作答证据、报告、资料索引、AI 协议和数据校验 |
| [model](entry/src/main/ets/model) | 题岸题目格式、判题、手写几何和显示逻辑 |
| [services](entry/src/main/ets/services) | 本机关系数据库、文件和备份、密钥、独立的模型与题库请求入口、任务恢复 |
| [pages](entry/src/main/ets/pages) / [ui](entry/src/main/ets/ui) | ArkUI 页面、宽窄布局、笔迹与复盘 |
| [rawfile](entry/src/main/resources/rawfile) | 随包样例、许可文本、本地公式和 PDF 资源 |
| [tests](tests) / [tools](tools) | 自动化测试、合成样本、构建和发布检查 |

## 许可

项目自身代码和文档采用 [MITNC-1.0（MIT + NO CLAUDE）](LICENSE)，标识 `LicenseRef-MITNC-1.0`。该许可包含对特定使用方的排除和再分发要求，属于源码可见许可，不符合 [OSI 开源定义](https://opensource.org/definition-annotated)。请在使用、修改或再分发前阅读完整条款。第三方组件各自的许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
