import { Workspace } from '../services/Workspace';
import { Chunk } from '../domain/Types';
import { cite, searchChunks, chunkOf } from '../domain/Library';
import { ModelProfile, hostLabel, remaining, provider } from '../domain/Model';
import { brief } from '../domain/Common';
import { RequestData, ChatMessage } from '../domain/Protocol';
import { Hint, ItemRow, Field, Action, LineText, SectionTitle, panel, ink } from './Controls';

@Component
export struct ModelChoice {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop kind: string = '';

  private settings(): void {
    this.getUIContext().getFocusController().clearFocus();
    // A normal push lets Workspace keep the caller's draft for this return only.
    this.ws.go('模型设置');
  }

  @Builder
  Current(p: ModelProfile) {
    ItemRow({title: p.label + ' · ' + p.model, subtitle: hostLabel(p.endpoint) + ' · 今日剩余 ' + remaining(p) + ' 次',
      icon: $r('app.media.ic_settings'), dark: this.dark, value: '设置', onTap: () => this.settings()})
  }

  build() {
    Column({space: 9}) {
      if (this.ws.models.paused) {
        ItemRow({title: '所有模型请求已暂停', subtitle: '本地记录仍可使用。可在模型设置中恢复。', dark: this.dark,
          icon: $r('app.media.ic_settings'), value: '设置', onTap: () => this.settings()})
      } else if (provider(this.ws.models, this.kind)) {
        ForEach(this.ws.models.profiles.filter((p: ModelProfile) => p.id === provider(this.ws.models, this.kind)?.id),
          (p: ModelProfile) => { this.Current(p) }, (p: ModelProfile) => JSON.stringify(p))
      } else {
        ItemRow({title: '设置模型连接', subtitle: '需要自带兼容 API。其余学习功能可在本机使用。', dark: this.dark,
          icon: $r('app.media.ic_settings'), onTap: () => this.settings()})
      }
    }.width('100%')
  }
}

@Component
export struct SourceChoice {
  @ObjectLink ws: Workspace;
  @Prop chosen: string = '';
  @Prop dark: boolean = false;
  @Prop maxChars: number = 6000;
  @Prop localLink: boolean = false;
  @State expanded: boolean = false;
  @State query: string = '';
  @State showCount: number = 3;
  @State previewAll: boolean = false;
  change: (id: string) => void = () => {};

  private rows(): Chunk[] { return searchChunks(this.ws.space, this.query, '', this.showCount + 1); }
  private text(): string { return chunkOf(this.ws.space, this.chosen)?.text || ''; }

  build() {
    Column({space: 10}) {
      SectionTitle({title: '引用原文 · 可选', dark: this.dark, action: this.expanded ? '收起' : this.chosen ? '更换' : '选择片段',
        onAction: () => { this.expanded = !this.expanded; }})
      if (this.chosen) {
        Column({space: 10}) {
          LineText({text: cite(this.ws.space, this.chosen), dark: this.dark, tone: 'accent'})
          LineText({text: this.previewAll ? this.text().slice(0, this.maxChars) : brief(this.text(), 175), dark: this.dark, tone: 'ink'})
          if (!this.localLink && this.text().length > this.maxChars) {
            LineText({text: '仅发送开头 ' + this.maxChars + ' 个字符。', dark: this.dark, tone: 'warn'})
          }
          Row({space: 8}) {
            if (this.text().length > 175) {
              Action({label: this.previewAll ? '收起原文' : this.localLink ? '展开原文' : '预览发送内容', dark: this.dark, kind: 'soft', compact: true,
                onTap: () => { this.previewAll = !this.previewAll; }})
            }
            Action({label: this.localLink ? '取消关联' : '不发送原文', dark: this.dark, kind: 'text', compact: true,
              onTap: () => { this.previewAll = false; this.change(''); }})
          }.width('100%')
        }.padding(14).width('100%').backgroundColor(panel(this.dark)).borderRadius(16)
      } else {
        LineText({text: this.localLink ? '关联一段本机资料，复盘时可跳转至原文。' : '不发送资料。无联网检索，未提供依据的结果属于模型补充。', dark: this.dark})
      }
      if (this.expanded) {
        Field({hint: '在本机资料中搜索', value: this.query, dark: this.dark,
          edit: (v: string) => { this.query = v; this.showCount = 3; }})
        if (!this.rows().length) { Hint({text: '没有匹配片段，请先添加资料或更换关键词。', dark: this.dark}) }
        ForEach(this.rows().slice(this.showCount - 3, this.showCount), (c: Chunk) => {
          ItemRow({title: brief(c.text, 98), subtitle: cite(this.ws.space, c.id), dark: this.dark, showIcon: false, onTap: () => {
            this.expanded = false; this.previewAll = false; this.change(c.id);
          }})
        }, (c: Chunk) => c.id)
        if (this.rows().length > this.showCount || this.showCount > 3) {
          Action({label: this.rows().length > this.showCount ? '下一组片段' : '回到第一组', kind: 'text', dark: this.dark,
            onTap: () => { this.showCount = this.rows().length > this.showCount ? this.showCount + 3 : 3; }})
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct PreviewData {
  @Prop requests: RequestData[] = [];
  @Prop dark: boolean = false;
  @State cursor: number = 0;
  @State expanded: boolean = false;

  @Builder
  Request(row: RequestData) {
    if (this.requests.length > 1) {
      Row({space: 10}) {
        Action({label: '上一批', compact: true, kind: 'soft', disabled: this.cursor === 0, dark: this.dark,
          onTap: () => { this.cursor--; }})
        Text((this.cursor + 1) + ' / ' + this.requests.length).fontColor(ink(this.dark)).fontSize(15)
        Action({label: '下一批', compact: true, kind: 'soft', dark: this.dark, disabled: this.cursor + 1 >= this.requests.length,
          onTap: () => { this.cursor++; }})
      }.width('100%').justifyContent(FlexAlign.Center)
    }
    ForEach(row.messages, (m: ChatMessage) => {
      Column({space: 7}) {
        LineText({text: m.role === 'system' ? '系统说明' : m.role === 'assistant' ? '上次回答' : '输入内容', dark: this.dark, tone: 'accent'})
        Text(m.content).width('100%').fontSize(14).lineHeight(22).fontColor(ink(this.dark))
      }.width('100%').padding(14).borderRadius(14).backgroundColor(panel(this.dark))
    }, (m: ChatMessage, i: number) => i + ':' + m.content)
  }

  build() {
    Column({space: 10}) {
      Action({label: this.expanded ? '收起请求正文' : '查看将发送的完整正文', dark: this.dark, kind: 'neutral',
        onTap: () => { this.expanded = !this.expanded; this.cursor = 0; }})
      if (this.expanded && this.requests.length) {
        ForEach([Math.min(this.cursor, this.requests.length - 1)], (i: number) => {
          this.Request(this.requests[i])
        }, (i: number) => i + '/' + this.requests.length)
      }
    }.width('100%')
  }
}
