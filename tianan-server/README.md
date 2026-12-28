# 题岸服务端

面向鸿蒙和 Android 客户端的题库服务。Python 提供移动 API 和本机管理网页，SQLite 保存账号、授权、试卷、题图、评论和最近练习。两个服务可独立运行，默认共用一个数据库。

## 快速开始

在仓库根目录执行 `cd tianan-server`。下列命令均在此目录运行，使用 Python 3.11。题图处理和测试需要支持 WebP 的 Pillow。以下命令使用 Windows PowerShell。

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -B -X utf8 ip-gateway/mobile.py --set-admin admin
.\.venv\Scripts\python.exe -B -X utf8 ip-gateway/mobile.py
```

按提示输入两次密码。首次启动自动建立空库，没有预置账号和正式题库。再次对同名管理员执行 `--set-admin` 会重置密码并注销其会话。

在第二个终端进入同一目录，检查接口并启动管理网页。

```powershell
Invoke-RestMethod http://127.0.0.1:18767/healthz
.\.venv\Scripts\python.exe -B -X utf8 ip-gateway/admin.py
```

健康检查应返回 `code=0`。打开 [本机管理后台](http://127.0.0.1:18770/)，用刚创建的管理员登录。依次新增学校、专业、学期和课程，再录入试卷或批量导入。按 Ctrl+C 分别停止服务。

Linux 和 macOS 可使用 `python3.11 -m venv .venv` 创建环境，将以上命令的解释器换成 `.venv/bin/python`，用 `curl http://127.0.0.1:18767/healthz` 检查服务。

| 入口 | 默认位置 | 用途 |
| --- | --- | --- |
| [mobile.py](ip-gateway/mobile.py) | 127.0.0.1:18767 | 移动端鉴权与题库 API |
| [admin.py](ip-gateway/admin.py) | 127.0.0.1:18770 | 仅限本机的管理网页 |
| [manifest.example.json](ip-gateway/manifest.example.json) | [paper.example.json](ip-gateway/paper.example.json) | 试卷清单和示例题 |
| [deploy](ip-gateway/deploy/) | Nginx、systemd | 既有 Linux 环境的部署模板和检查脚本 |

## 数据与配置

- 默认数据库为 `ip-gateway/admin.sqlite3`。更换位置时，初始化管理员和两个服务都传入相同的 `--db` 路径。先备份已有库，启动时可能执行迁移。
- 管理页可手动选择导入目录。“扫描本机”读取服务端目录的 `00_题库/`。旧版初始化仅在提供指定历史快照时启用，日常使用无需该快照。
- 可选的静态导出上传设置见 [remote.example.json](ip-gateway/remote.example.json)，本地保存为 `ip-gateway/remote.local.json`。静态导出含答案，不带逐用户权限。
- 两个端口默认仅监听回环地址。对外提供移动接口时配置 HTTPS 反向代理。仅当代理覆盖 `X-Real-IP` 时使用 `--behind-proxy`。不要公开本机管理页。
- 数据库、真实题库、证书、密钥、部署包和本机配置应留在仓库之外。提交前检查 `git status --short` 和 `git diff --cached`。

## 测试

在已安装依赖的 Python 环境中执行下列命令。Node.js 用于管理页面脚本的语法检查。

```sh
python -B -X utf8 -m unittest discover -s tests -p "test_*.py" -v
node --check ip-gateway/admin.js
node --check ip-gateway/admin-media.js
```

测试使用临时 SQLite 数据库和本机随机端口。标准源码包会跳过 3 项依赖原始题库的回归测试。GitHub Actions 在推送和拉取请求时运行检查，不执行部署。

## 已有服务器的发布包

迁移专用的配置请参考 [本地迁移配置](ip-gateway/migration.example.json)。将副本命名为 `ip-gateway/migration.local.json`，填写原学校名称及必要的旧题答案修正映射。将原安装的编码表另存为 `ip-gateway/catalog-codes.local.json`。这两个文件均由 Git 忽略。部署包只包含校名和经摘要验证的原编码表，不包含手工答案修正映射。普通新建空库无需这两份配置。

仅在维护原有部署时使用以下命令，替换快照路径、输出路径及示例 IP。打包工具需要与原安装匹配的 `banks.json`，会校验摘要并在临时库中演练迁移。新建本地服务直接按快速开始操作。

```sh
python -B -X utf8 ip-gateway/deploy/package_release.py /private/banks.json /private/release.zip --address 192.0.2.1
```

实际 IPv4 地址须与证书匹配，仅写入生成的发布包。源码模板使用 `api.example.invalid` 占位。保管好发布包，不要将其提交到仓库。首次迁移脚本依赖旧服务，升级脚本会停服、备份并切换版本。运行前先核对目标环境和回退方案。

## 使用文档

- [账号、权限和接口](ip-gateway/账号与权限.md)
- [管理后台、批量导入与备份](ip-gateway/管理后台使用说明.md)
- [课程和试卷编码](ip-gateway/五级题库编码规范.md)
- [题干图片与升级](ip-gateway/题干图片使用与升级.md)
