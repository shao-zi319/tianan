# 第三方组件与分发说明

项目自身的许可见 [LICENSE](LICENSE)。以下组件保留各自的版权和许可，MITNC-1.0 的排除条款不改变第三方作者对这些组件授予的权利。应用内可通过「我的 → 关于与隐私 → 许可声明」阅读随包文本。

| 组件 | 随包文件和用途 | 许可文本 |
| --- | --- | --- |
| [KaTeX 0.16.22](https://github.com/KaTeX/KaTeX/tree/v0.16.22) | `katex.js`、`katex.css`，本机公式排版 | [MIT](entry/src/main/resources/rawfile/katex-license.txt) |
| [KaTeX 字体](https://github.com/KaTeX/KaTeX/tree/v0.16.22/fonts) | `katex.css` 中内嵌 WOFF2。版权、保留字名见随附声明 | [SIL Open Font License 1.1](entry/src/main/resources/rawfile/katex-fonts-license.txt) |
| [Marked 17.0.5](https://github.com/markedjs/marked/tree/v17.0.5) | `marked.js`，本机 Markdown 词法分析。保留上游附加声明 | [MIT 及上游声明](entry/src/main/resources/rawfile/marked-license.txt) |
| [Mozilla PDF.js](https://github.com/mozilla/pdf.js) / [pdfjs-dist 6.5.438](https://www.npmjs.com/package/pdfjs-dist/v/6.5.438) | `pdf.js`、`pdf.worker.js`，本机提取 PDF 文字层的备用实现 | [Apache License 2.0](entry/src/main/resources/rawfile/pdfjs-license.txt) |

这些资源位于 [entry/src/main/resources/rawfile](entry/src/main/resources/rawfile)。KaTeX、Marked 和内嵌字体沿用题岸鸿蒙端本地资源。应用构建时无需联网获取上述文件。DevEco Studio、HarmonyOS SDK 及其平台组件由开发者单独安装，不包含在源码分发中。

## PDF.js 处理记录

从 npm 官方注册表取得 `pdfjs-dist@6.5.438`，原始压缩包 integrity 为

```text
sha512-vg8Pw1x+AFKy4AMDvhuWl5cOYV8d698UoEANoFFhc79hqXDnZQqnOXoxw3HG907WHOg1JYOvLhP756boddFxpA==
```

[转换脚本](tools/vendor-pdf.mjs) 先核对 `legacy/build/pdf.min.mjs` 和 `legacy/build/pdf.worker.min.mjs` 的 SHA-256。为支持本地 ArkWeb 资源加载，去除文件末尾的 ESM 导出，改用当前页面地址获取模块位置，包装成独立脚本并在顶部标明修改。脚本无安装步骤，不用于正常构建。

维护者如需复原本版本，先自行取得并验证上述包，将其解压在源码分发目录之外，再从项目根目录执行以下命令。

```sh
node tools/vendor-pdf.mjs <解压后的package目录>
node tools/audit.mjs
node --test tests/pdf.test.mjs tests/render.test.mjs
```

更换上游版本时需一并复查许可、嵌入内容和本地渲染限制，更新随包声明和哈希，再验证离线提取与损坏文件处理。用户自行导入的题库、文档和会话不随源码发布。
