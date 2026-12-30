import pasteboard from '@ohos.pasteboard';
import { context } from '../services/Files';
import { BANK_REPO, TEST_ORIGIN } from '../domain/BankServer';
import { DropChoice } from './DropChoice';
import { Action, Icon, ItemRow, LineText, SectionTitle, ink, pale, accent } from './Controls';

async function copyText(value: string): Promise<boolean> {
  try {
    await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, value));
    return true;
  } catch (_) { return false; }
}

@Component
export struct GuideLink {
  @Prop dark: boolean = false;
  @State private fallback: boolean = false;
  @State private copied: boolean = false;

  private async open(): Promise<void> {
    try { await context().openLink(BANK_REPO); }
    catch (_) { this.fallback = true; }
  }

  build() {
    Column({space: 9}) {
      ItemRow({title: 'GitHub · 下载题岸服务端', subtitle: 'shao-zi319/tianan · tianan-server',
        value: '打开', showIcon: false, dark: this.dark, tag: 'bank-github', onTap: () => { this.open(); }})
      if (this.fallback) {
        LineText({text: '未找到可打开链接的应用，可复制后在浏览器使用。', dark: this.dark})
        Text(BANK_REPO).width('100%').copyOption(CopyOptions.LocalDevice).fontSize(14).fontColor(accent(this.dark))
        Action({label: this.copied ? '已复制' : '复制服务端下载地址', kind: 'soft', dark: this.dark, onTap: () => {
          copyText(BANK_REPO).then((ok: boolean) => { this.copied = ok; });
        }})
      }
    }.width('100%')
  }
}

const TITLES: string[] = ['下载服务端', '初始化管理员', '启动两个服务', '发布第一份试卷', '连接手机或平板'];
const PLATFORMS: string[] = ['Windows · PowerShell', 'macOS / Linux'];
const ROUTES: string[] = ['服务器 · HTTPS', '本机调试 · HDC', '专用证书 · Linux'];

@Component
export struct ServerGuide {
  @Prop dark: boolean = false;
  @Prop wide: boolean = false;
  @State private page: number = 0;
  @State private platform: number = 0;
  @State private route: number = 0;
  @State private copied: string = '';
  @StorageProp('shoreMotion') motion: boolean = true;
  close: () => void = () => {};
  loopback: () => void = () => {};
  jump: () => void = () => {};

  private move(index: number): void {
    this.copied = '';
    this.page = index;
    this.jump();
  }

  private python(): string {
    return this.platform === 0 ? '.\\.venv\\Scripts\\python.exe' : '.venv/bin/python';
  }

  @Builder
  Command(title: string, value: string) {
    Column({space: 8}) {
      Row({space: 10}) {
        Text(title).fontColor('#B4D7D1').fontSize(14).layoutWeight(1)
        Text(this.copied === value ? '已复制' : '复制').fontColor('#91F3D0').fontSize(14).fontWeight(FontWeight.Medium)
          .height(38).padding({left: 10, right: 6}).accessibilityText('复制' + title).onClick(() => {
            copyText(value).then((ok: boolean) => { this.copied = ok ? value : ''; });
          })
      }.width('100%')
      Text(value).fontFamily('monospace').fontSize(14).lineHeight(22).fontColor('#F4FBFA').width('100%')
        .copyOption(CopyOptions.LocalDevice).wordBreak(WordBreak.BREAK_ALL)
    }.width('100%').padding({left: 16, right: 14, top: 5, bottom: 14}).borderRadius(16).backgroundColor('#163332')
  }

  @Builder
  NodeCard(icon: Resource, label: string) {
    Column({space: 6}) {
      Image(icon).width(this.wide ? 78 : 56).height(this.wide ? 71 : 52).objectFit(ImageFit.Contain)
        .draggable(false).accessibilityLevel('no')
      Text(label).fontSize(14).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center).fontColor(ink(this.dark))
        .width('100%').maxLines(2).minFontSize(11).maxFontSize(14)
    }.layoutWeight(1)
  }

  @Builder
  Arrow() {
    Icon({src: $r('app.media.ic_arrow'), color: accent(this.dark), scaleVp: 18})
  }

  @Builder
  Diagram() {
    Row({space: 4}) {
      if (this.page === 0) {
        this.NodeCard($r('app.media.guide_folder'), '代码仓库')
        this.Arrow()
        this.NodeCard($r('app.media.guide_server'), '服务端')
        this.Arrow()
        this.NodeCard($r('app.media.guide_terminal'), '打开终端')
      } else if (this.page === 1) {
        this.NodeCard($r('app.media.guide_terminal'), '虚拟环境')
        this.Arrow()
        this.NodeCard($r('app.media.guide_folder'), '安装依赖')
        this.Arrow()
        this.NodeCard($r('app.media.guide_server'), '创建账号')
      } else if (this.page === 2) {
        this.NodeCard($r('app.media.guide_terminal'), '管理网页\n18770')
        Icon({src: $r('app.media.ic_arrow'), color: accent(this.dark), scaleVp: 18})
        this.NodeCard($r('app.media.guide_server'), '共用数据\nSQLite')
        Icon({src: $r('app.media.ic_arrow'), color: accent(this.dark), scaleVp: 18}).rotate({angle: 180})
        this.NodeCard($r('app.media.guide_phone'), '移动接口\n18767')
      } else if (this.page === 3) {
        this.NodeCard($r('app.media.guide_folder'), '学校与专业')
        this.Arrow()
        this.NodeCard($r('app.media.guide_folder'), '学期与课程')
        this.Arrow()
        this.NodeCard($r('app.media.guide_paper'), '发布试卷')
      } else {
        this.NodeCard($r('app.media.guide_phone'), '题岸应用')
        this.Arrow()
        this.NodeCard($r('app.media.guide_server'), this.route === 1 ? 'HDC 转发' : 'HTTPS 入口')
        this.Arrow()
        this.NodeCard($r('app.media.guide_paper'), '移动接口')
      }
    }.width('100%').padding({left: 10, right: 10, top: 18, bottom: 18}).borderRadius(18).backgroundColor(pale(this.dark))
  }

  @Builder
  Instructions() {
    if (this.page === 0) {
      LineText({text: '将下方链接复制到电脑浏览器。点击仓库名 tianan，选择 Code → Download ZIP，解压后进入 tianan-server。', dark: this.dark, tone: 'ink', scaleVp: 16})
      GuideLink({dark: this.dark})
      this.Command('服务端下载地址', BANK_REPO)
      LineText({text: '准备 Python 3.11。在 tianan-server 内打开终端，确认能看到 requirements.txt 和 ip-gateway 文件夹。', dark: this.dark})
    } else if (this.page === 1) {
      DropChoice({title: '电脑系统', tag: 'guide-platform', selected: this.platform, labels: PLATFORMS, dark: this.dark,
        choose: (i: number) => { this.platform = i; this.copied = ''; }})
      this.Command('首次安装', (this.platform === 0 ? 'python' : 'python3.11') +
        ' -m venv .venv\n' + this.python() + ' -m pip install -r requirements.txt')
      this.Command('创建管理员', this.python() + ' -B -X utf8 ip-gateway/mobile.py --set-admin admin')
      LineText({text: '按提示输入两遍密码。新库没有预置账号。已有管理员时跳过这条命令，重复执行会重置密码并注销原会话。', dark: this.dark, tone: 'warn'})
    } else if (this.page === 2) {
      LineText({text: '在同一个服务端目录开两个终端。分别运行下方命令，使用期间保持两个窗口打开。', dark: this.dark, tone: 'ink', scaleVp: 16})
      this.Command('终端一 · 移动接口', this.python() + ' -B -X utf8 ip-gateway/mobile.py')
      this.Command('终端二 · 管理网页', this.python() + ' -B -X utf8 ip-gateway/admin.py')
      this.Command('在电脑浏览器检查', TEST_ORIGIN + '/healthz')
      LineText({text: '看到 code 为 0 即可继续。默认两个服务只监听本机，使用同一份 admin.sqlite3。', dark: this.dark})
    } else if (this.page === 3) {
      this.Command('仅在服务器本机打开', 'http://127.0.0.1:18770/')
      LineText({text: '用刚才创建的管理员登录，按图中顺序建立目录。在课程下导入 ip-gateway/paper.example.json，保存并确认试卷已启用。', dark: this.dark, tone: 'ink', scaleVp: 16})
      LineText({text: '为练习账号分配学校和专业，并确认该课程同时具有可见与练习权限。新注册的账号可能需要审批。管理网页只供本机使用。', dark: this.dark})
    } else {
      DropChoice({title: '连接方式', selected: this.route, labels: ROUTES, dark: this.dark, tag: 'guide-route',
        choose: (i: number) => { this.route = i; this.copied = ''; }})
      if (this.route === 0) {
        LineText({text: '参考 ip-gateway/deploy/nginx.conf 配置 HTTPS 反向代理。设置域名、监听端口和证书路径。把 /healthz 和 /api/ 转发到本机 18767。管理端口 18770 只在本机使用。', dark: this.dark, tone: 'ink', scaleVp: 16})
        LineText({text: '按模板让代理覆盖 X-Real-IP，再停止第 3 步的移动接口，用下方命令重新启动。', dark: this.dark})
        this.Command('通过反向代理提供服务', this.python() + ' -B -X utf8 ip-gateway/mobile.py --behind-proxy')
        LineText({text: '填写手机可访问的 IP 或域名。只填 IP 时使用 8766 端口，其他端口可填 IP:端口。证书须匹配这个地址。系统已信任的证书无需导入。', dark: this.dark})
        Action({label: '使用专用证书', tag: 'guide-cert', kind: 'soft', dark: this.dark,
          onTap: () => { this.route = 2; this.copied = ''; this.jump(); }})
      } else if (this.route === 2) {
        LineText({text: '在 Linux 服务器的 tianan-server 目录执行。把示例 IP 换成实际地址，使用全新的证书目录。已有证书请跳过签发。', dark: this.dark, tone: 'ink', scaleVp: 16})
        this.Command('首次签发 · 先替换 IP', 'bash ip-gateway/deploy/issue-cert.sh 192.0.2.1 ./tianan-tls')
        LineText({text: '让 Nginx 使用 server.pem 和 server.key。私钥留在服务器上。只将公开的 issuer.pem 和下方命令输出的指纹通过可信方式交给使用者。', dark: this.dark})
        this.Command('在证书目录计算公钥指纹', 'openssl x509 -in server.pem -noout -pubkey | openssl pkey -pubin -outform DER | openssl dgst -sha256 -binary | openssl base64 -A')
        LineText({text: '先填 IP，再打开「HTTPS 证书」，选择 issuer.pem 并粘贴指纹。管理员提供了 JSON 连接文件时，也可直接导入并核对地址和指纹。', dark: this.dark})
        Action({label: '返回 HTTPS 配置', kind: 'soft', dark: this.dark,
          onTap: () => { this.route = 0; this.copied = ''; this.jump(); }})
      } else {
        LineText({text: '在电脑上通过 HDC 连接模拟器或调试设备，在 DevEco 终端运行下方命令。多台设备请在 hdc 后加 -t 和设备标识。', dark: this.dark, tone: 'ink', scaleVp: 16})
        this.Command('转发至电脑的移动接口', 'hdc rport tcp:18767 tcp:18767')
        LineText({text: '转发成功后可使用 ' + TEST_ORIGIN + '。HTTP 仅供本机测试，请使用独立测试账号。', dark: this.dark})
        Action({label: '填入本机调试地址', tag: 'guide-loopback', kind: 'soft', dark: this.dark, onTap: this.loopback})
      }
      LineText({text: '点「测试并保存」，登录后选择学校、专业和试卷，预览确认后可在本机题库继续练习。', dark: this.dark, tone: 'accent'})
    }
  }

  build() {
    Column({space: 14}) {
      SectionTitle({title: '服务端配置教程', action: '返回设置', dark: this.dark, onAction: this.close})
      DropChoice({title: '步骤 ' + (this.page + 1) + ' / ' + TITLES.length, tag: 'guide-page',
        selected: this.page, labels: TITLES, dark: this.dark, choose: (i: number) => this.move(i)})
      ForEach([this.page + this.route * 10 + this.platform * 100], (index: number) => {
        Column({space: 14}) {
          this.Diagram()
          this.Instructions()
        }.alignItems(HorizontalAlign.Start).width('100%')
          .transition(this.motion ? TransitionEffect.opacity(0).combine(TransitionEffect.translate({y: 8}))
            .animation({duration: 180, curve: Curve.EaseOut}) : TransitionEffect.IDENTITY)
      }, (index: number) => index.toString())
      Row({space: 10}) {
        if (this.page > 0) {
          Action({label: '上一步', kind: 'neutral', dark: this.dark, tag: 'guide-back',
            onTap: () => this.move(this.page - 1)}).layoutWeight(1)
        }
        Action({label: this.page < 4 ? '下一步 · ' + TITLES[this.page + 1] : '完成', dark: this.dark, tag: 'guide-next',
          onTap: () => { if (this.page < 4) this.move(this.page + 1); else this.close(); }}).layoutWeight(2)
      }.width('100%')
    }.alignItems(HorizontalAlign.Start).width('100%')
  }
}
