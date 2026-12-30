# 题岸 Offline

**只需一部鸿蒙手机或平板，就能用自己的资料和题库安排学习。** 选一个目标，明确每天能投入的时间。题岸会根据知识点、前置关系和练习情况排出今日任务。答完题，复盘错因，再看明天有哪些题和卡片到期。

应用不需要题岸服务器、账号或模型。题库、原件、作答、笔迹、计划和笔记保存在本机。仅在你明确发起模型测试、规划、出题或导师请求时，应用才通过你配置的 API 与模型交互。首次启动没有预置服务商、地址或密钥。

[入门与数据说明](docs/使用指南.md) · [实际验收记录](docs/验收记录.md) · [备份格式](docs/备份格式.md) · [Markdown 示例](标准题库示例.md) · [JSON 示例](docs/examples/questions.json) · [CSV 示例](docs/examples/questions.csv) · [第三方声明](THIRD_PARTY_NOTICES.md)

![题岸 Offline 平板首页，展示目标与今日任务](docs/screens/tablet-home.jpg)

## 先试五道题

1. 打开「试学定量分析」，内置讲义、三个知识点和五类题目。也可以选「导入已有题库」，直接从本机文件开始。
2. 选择题目作答。试试退出后续答、给题目加星、写下简答题的解题步骤，再交卷复盘。
3. 在「我的」查看练习记录和复习队列。想把记录带到另一台设备，在「备份与恢复」导出当前空间，到新设备确认恢复为独立副本。

| 平板答题 | 手机深色模式 |
| --- | --- |
| <img src="docs/screens/tablet-question.jpg" alt="平板作答界面" width="640"> | <img src="docs/screens/phone-dark.jpg" alt="手机深色界面" width="204"> |

## 功能范围

- **目标与计划**　按学习空间隔离数据，支持手工建图、AI 草案、基线诊断、时间预算、休息与锁定日期、版本对比和回退。无题知识点会显示缺口。
- **题库与作答**　Markdown、JSON、CSV 导入，重复及答案冲突检查，题图、数学公式、表格、手写、错题、收藏、组卷、限时模拟和复盘。新版本保留旧题作答依据。
- **资料与复习**　读取本机文字、PDF 文字层及 DOCX 正文，全文检索并回看引用的具体版本。笔记可以制成到期卡片。报告区分独立作答、提示和延迟复习。
- **可选模型**　支持 Chat Completions 兼容 API，可分用途选择连接，也能一键暂停所有模型请求。手工确认发送范围，规划结果先预览，分批生成的题先审核再入正式练习。可回看本机保存的问答。
- **边界**　目前没有扫描件 OCR、向量检索、多模型协作、远程同步或跨平台客户端。空间备份为明文文件，请妥善保管。模型服务商可能留存请求或计费。

## 构建鸿蒙应用

项目根目录就是 DevEco Studio 工程。应用标识为 `com.tianan.offline`，版本 `1.0.0`。支持 phone 和 tablet，工程的 compatible / target 配置均为 `5.0.0(12)`。本次构建使用 Windows、DevEco Studio `26.0.0.821` 和本机 OpenHarmony SDK `26.0.0.105`。低版本兼容性仍需真机测试。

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

如需从系统权限层验证离线闭环，可在未签名源码上运行下列命令。脚本在 `.local` 下新建验证副本，更改显示名和包名，去掉全部申请权限。原工程保持不变。

```powershell
./tools/build.ps1 -Studio $Studio -Mode debug -Proof
```

验证包名为 `com.tianan.offline.proof`。标准包仅声明 `ohos.permission.INTERNET` 供可选模型功能使用。验证副本和本地 API 测试桩都不参与标准包运行。

## 源码导航

| 目录 | 用途 |
| --- | --- |
| [domain](entry/src/main/ets/domain) | 知识点和计划、题库、作答证据、报告、资料索引、AI 协议和数据校验 |
| [model](entry/src/main/ets/model) | 题岸题目格式、判题、手写几何和显示逻辑 |
| [services](entry/src/main/ets/services) | 本机关系数据库、文件和备份、密钥、唯一模型请求入口与任务恢复 |
| [pages](entry/src/main/ets/pages) / [ui](entry/src/main/ets/ui) | ArkUI 页面、宽窄布局、笔迹与复盘 |
| [rawfile](entry/src/main/resources/rawfile) | 随包样例、许可文本、本地公式和 PDF 资源 |
| [tests](tests) / [tools](tools) | 自动化测试、合成样本、构建和发布检查 |

## 许可

项目自身代码和文档采用 [MITNC-1.0（MIT + NO CLAUDE）](LICENSE)，标识 `LicenseRef-MITNC-1.0`。该许可包含对特定使用方的排除和再分发要求，属于源码可见许可，不符合 [OSI 开源定义](https://opensource.org/definition-annotated)。请在使用、修改或再分发前阅读完整条款。第三方组件各自的许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
