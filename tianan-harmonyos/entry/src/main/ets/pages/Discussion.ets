import { post, expired, problemText } from '../services/Gateway';
import { ReviewText } from './ReviewText';

interface CommentRow {
  id: number;
  author: string;
  content: string;
  created: number;
  likes: number;
  liked: boolean;
  isReply?: boolean;
  parentId?: number;
  replyAuthor?: string;
  replyCount?: number;
}

interface DiscussionPage {
  items: CommentRow[];
  more: boolean;
}

class Thread {
  root: CommentRow;
  replies: CommentRow[] = [];
  expanded: boolean = false;
  more: boolean = false;
  revision: number = 0;

  constructor(root: CommentRow) {
    this.root = root;
  }
}

@Component
export struct Discussion {
  admin: boolean = false;
  token: string = '';
  bank: string = '';
  code: string = '';
  version: string = '';
  qid: string = '';
  onExpired: (message: string) => void = () => {};
  @Prop reducedMotion: boolean = false;
  @Prop dark: boolean = false;
  @State items: Thread[] = [];
  @State draft: string = '';
  @State replyDraft: string = '';
  @State previewOpen: boolean = false;
  @State targetId: number = 0;
  @State deleting: number = 0;
  @State error: string = '';
  @State busy: boolean = false;
  @State more: boolean = false;
  @State page: number = 0;
  private active: boolean = false;
  private focusTimer: number = -1;
  private drafts: Map<number, string> = new Map();

  aboutToAppear(): void {
    this.active = true;
    this.load();
  }

  aboutToDisappear(): void {
    this.active = false;
    clearTimeout(this.focusTimer);
  }

  private target(id: number): void {
    if (this.targetId) {
      if (this.replyDraft) this.drafts.set(this.targetId, this.replyDraft);
      else this.drafts.delete(this.targetId);
    }
    this.deleting = 0;
    clearTimeout(this.focusTimer);
    const duration = this.reducedMotion || id === this.targetId ? 0 : (id ? 280 : 220);
    if (id !== this.targetId) {
      this.previewOpen = false;
      this.getUIContext().animateTo({duration: duration, curve: Curve.EaseInOut}, () => {
        this.targetId = id;
        this.replyDraft = this.drafts.get(id) || '';
      });
    }
    if (id) {
      // Let the inline editor settle before the keyboard scrolls it into view.
      this.focusTimer = setTimeout(() => {
        if (this.active && this.targetId === id) {
          this.getUIContext().getFocusController().requestFocus('reply-input-' + id);
        }
      }, duration || 40);
    }
  }

  private async roots(page: number): Promise<void> {
    const data = await post<DiscussionPage>('banks/threads', this.token, JSON.stringify({
      code: this.code, id: this.bank, version: this.version, qid: this.qid, page: page
    }));
    if (!this.active) return;
    if (page > 0 && !data.items.length) {
      await this.roots(0);
      return;
    }
    this.target(0);
    this.items = data.items.map((row: CommentRow) => new Thread(row));
    this.more = data.more;
    this.page = page;
  }

  private async children(thread: Thread, append: boolean): Promise<void> {
    const before = append && thread.replies.length ? thread.replies[thread.replies.length - 1].id : 0;
    const data = await post<DiscussionPage>('banks/replies', this.token, JSON.stringify({
      code: this.code, id: this.bank, version: this.version, qid: this.qid, comment: thread.root.id, before: before
    }));
    if (!this.active) return;
    thread.replies = before ? thread.replies.concat(data.items) : data.items;
    thread.more = data.more;
    thread.expanded = thread.replies.length > 0;
    if (!data.more) thread.root.replyCount = thread.replies.length;
    thread.revision++;
    this.items = this.items.slice();
  }

  private notify(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({message: message});
    } catch (_) {
      // A closing window must not interrupt refresh or session expiry handling.
    }
  }

  private async load(page: number = 0, action: string = '', thread?: Thread, row?: CommentRow): Promise<void> {
    if (!this.token || this.busy) return;
    this.busy = true;
    this.error = '';
    try {
      if (thread && action === 'expand') {
        if (thread.expanded) {
          if (thread.replies.some((item: CommentRow) => item.id === this.targetId)) this.target(0);
          thread.expanded = false;
          thread.revision++;
          this.items = this.items.slice();
        } else await this.children(thread, false);
        return;
      }
      if (thread && action === 'more') {
        await this.children(thread, true);
        return;
      }
      if (thread && row && action === 'reply' && this.targetId === row.id) {
        await post<Object>('banks/reply', this.token, JSON.stringify({
          code: this.code, id: this.bank, version: this.version, qid: this.qid,
          content: this.replyDraft.trim(), comment: row.id
        }));
        if (!this.active) return;
        this.replyDraft = '';
        this.target(0);
        thread.root.replyCount = (thread.root.replyCount || 0) + 1;
        this.notify('回复已发布');
        await this.children(thread, false);
        return;
      }
      if (action === 'publish') {
        await post<Object>('banks/publish', this.token, JSON.stringify({
          code: this.code, id: this.bank, version: this.version, qid: this.qid, content: this.draft.trim()
        }));
        if (!this.active) return;
        this.draft = '';
        this.previewOpen = false;
        this.notify('评论已发布');
      } else if (row && action === 'delete' && this.admin) {
        await post<Object>('banks/deletecomment', this.token, JSON.stringify({
          code: this.code, id: this.bank, version: this.version, qid: this.qid, comment: row.id
        }));
        if (!this.active) return;
        this.target(0);
        this.drafts.delete(row.id);
        await this.roots(page);
        if (row.parentId && thread) {
          const updated = this.items.find((item: Thread) => item.root.id === thread.root.id);
          if (updated && updated.root.replyCount) await this.children(updated, false);
        }
        return;
      } else if (thread && row && action === 'like') {
        await post<Object>('banks/like', this.token, JSON.stringify({
          code: this.code, id: this.bank, version: this.version, qid: this.qid, comment: row.id, enabled: !row.liked
        }));
        if (!this.active) return;
        row.likes += row.liked ? -1 : 1;
        row.liked = !row.liked;
        thread.revision++;
        this.items = this.items.slice();
        return;
      }
      await this.roots(page);
    } catch (e) {
      if (!this.active) return;
      this.error = problemText(e as Error);
      if (this.targetId) this.notify(this.error);
      if (expired(e as Error)) this.onExpired(this.error);
    } finally { this.busy = false; }
  }

  private ink(): string { return this.dark ? '#EDF5F3' : '#192A27'; }
  private cancelColor(): string { return this.dark ? '#FFAAA7' : '#AB2929'; }
  private accent(): string { return this.dark ? '#82E3CB' : '#006F60'; }
  private muted(): string { return this.dark ? '#A0ADAB' : '#596B68'; }

  private age(created: number): string {
    const minutes = Math.floor((Date.now() / 1000 - created) / 60);
    if (minutes < 1) return '刚刚';
    if (minutes < 60) return minutes + '分钟前';
    if (minutes < 1440) return Math.floor(minutes / 60) + '小时前';
    const date = new Date(created * 1000);
    return date.getFullYear() + '-' + (date.getMonth() + 1) + '-' + date.getDate();
  }

  @Builder
  Composer(thread?: Thread, row?: CommentRow) {
    Column({space: 10}) {
      TextArea({text: row ? this.replyDraft : this.draft, placeholder: row ? '回复 @' + row.author : '分享解题思路或提问…'})
        .id(row ? 'reply-input-' + row.id : 'discussion-input')
        .height(row ? 94 : 104).maxLength(500).fontColor(this.ink()).placeholderColor(this.muted())
        .backgroundColor(this.dark ? '#252B2C' : '#F2F6F5')
        .onChange((text: string) => {
          if (row) this.replyDraft = text;
          else this.draft = text;
          if (!text.trim()) this.previewOpen = false;
        }).enabled(!this.busy)
      Row({space: 8}) {
        Text('Markdown · ' + (row ? this.replyDraft : this.draft).length + '/500')
          .fontSize(13).fontColor(this.muted()).layoutWeight(1)
        Button(this.previewOpen ? '收起预览' : '预览').height(32).padding(0).fontSize(14)
          .id(row ? 'reply-preview-' + row.id : 'discussion-preview').backgroundColor(Color.Transparent)
          .fontColor(this.accent()).enabled(!this.busy && !!(row ? this.replyDraft : this.draft).trim())
          .onClick(() => { this.previewOpen = !this.previewOpen; })
      }.width('100%')
      if (this.previewOpen) {
        ReviewText({content: (row ? this.replyDraft : this.draft).trim(), dark: this.dark, textSize: row ? 15 : 16})
          .padding(10).borderRadius(12).backgroundColor(this.dark ? '#252B2C' : '#F2F6F5')
      }
      Row() {
        if (this.busy) { LoadingProgress().width(22).height(22).color(this.accent()) }
        else if (!row) {
          Button(this.error ? '重试' : '刷新').backgroundColor(Color.Transparent).fontColor(this.accent())
            .onClick(() => { this.load(this.page); })
        }
        Blank()
        if (row) {
          Button('取消回复', {type: ButtonType.Normal}).borderRadius(12)
            .backgroundColor(this.dark ? '#492528' : '#FFE5E5').fontColor(this.cancelColor())
            .border({width: 2, color: this.cancelColor(), radius: 12}).margin({right: 10})
            .enabled(!this.busy).onClick(() => { this.target(0); })
        }
        Button(row ? '发布回复' : '发布评论', {type: ButtonType.Normal}).borderRadius(12)
          .backgroundColor('#007563').fontColor(Color.White)
          .enabled(!this.busy && !!(row ? this.replyDraft : this.draft).trim())
          .onClick(() => { this.load(row ? this.page : 0, row ? 'reply' : 'publish', thread, row); })
      }.width('100%')
    }.width('100%').transition(this.reducedMotion ? TransitionEffect.IDENTITY : TransitionEffect.opacity(0))
  }

  @Builder
  Comment(thread: Thread, row: CommentRow) {
    Column({space: 5}) {
      if (!row.parentId) {
        Text(row.author).fontColor(this.accent()).fontSize(15).fontWeight(FontWeight.Medium)
        if (row.isReply) { Text('原评论已删除').fontSize(13).fontColor(this.muted()) }
      } else {
        Text() {
          Span(row.author).fontColor(this.accent()).fontWeight(FontWeight.Medium)
          if (row.parentId !== thread.root.id) {
            Span(' 回复 ').fontColor(this.muted())
            Span('@' + row.replyAuthor).fontColor(this.accent())
          }
        }.fontSize(15).lineHeight(24).copyOption(CopyOptions.InApp)
      }
      ReviewText({content: row.content, dark: this.dark, textSize: row.parentId ? 15 : 16})
        .id('discussion-content-' + row.id)
      Row({space: 14}) {
        if (this.deleting === row.id && this.admin) {
          Blank()
          Button('取消', {type: ButtonType.Normal}).borderRadius(10).height(34)
            .backgroundColor(Color.Transparent).fontColor(this.muted()).onClick(() => { this.deleting = 0; })
          Button('确认删除', {type: ButtonType.Normal}).borderRadius(10).height(34).backgroundColor('#AB3828')
            .onClick(() => { this.load(this.page, 'delete', thread, row); })
        } else {
          Text(this.age(row.created)).fontSize(13).fontColor(this.muted()).maxLines(1).flexShrink(1)
          Button((row.liked ? '已赞 ' : '点赞 ') + row.likes).fontSize(14).height(32).padding(0)
            .backgroundColor(Color.Transparent).fontColor(row.liked ? this.accent() : this.muted())
            .onClick(() => { this.load(this.page, 'like', thread, row); })
          Button('回复').fontSize(14).height(32).padding(0).backgroundColor(Color.Transparent)
            .fontColor(this.targetId === row.id ? this.accent() : this.muted()).id('reply-' + row.id)
            .onClick(() => { this.target(row.id); })
          if (this.admin) {
            Blank()
            Button('删除').height(32).fontSize(14).padding(0).backgroundColor(Color.Transparent)
              .fontColor(this.cancelColor()).onClick(() => { this.deleting = row.id; })
          }
        }
      }.width('100%').enabled(!this.busy)
      if (this.targetId === row.id) { this.Composer(thread, row) }
    }.width('100%').alignItems(HorizontalAlign.Start).clip(true)
  }

  build() {
    Column({space: 14}) {
      Column({space: 14}) {
        Row() {
          Text('题目评论').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.ink())
          Blank()
          Text('高赞优先').fontSize(13).fontColor(this.accent())
        }.width('100%')
        if (!this.targetId) { this.Composer() }
      }.width('100%').clip(true)
      if (this.error) { Text(this.error).fontColor(this.cancelColor()) }
      else if (!this.busy && !this.items.length) {
        Text('暂无评论，来分享第一条思路吧').fontSize(14).fontColor(this.accent())
      }
      ForEach(this.items, (thread: Thread) => {
        Column({space: 10}) {
          Divider().color(this.dark ? '#343A3B' : '#E5EAE9')
          this.Comment(thread, thread.root)
          if (thread.root.replyCount || thread.expanded) {
            Column({space: 10}) {
              if (thread.expanded) {
                ForEach(thread.replies, (reply: CommentRow) => {
                  this.Comment(thread, reply)
                }, (reply: CommentRow) => String(reply.id))
                if (thread.more) {
                  Button('查看更多回复').fontSize(14).height(32).padding(0).backgroundColor(Color.Transparent)
                    .fontColor(this.accent()).enabled(!this.busy).onClick(() => { this.load(this.page, 'more', thread); })
                }
              }
              Button(thread.expanded ? '收起回复' : '共' + thread.root.replyCount + '条回复，点击查看')
                .fontSize(14).height(32).padding(0).backgroundColor(Color.Transparent).fontColor(this.muted())
                .id('thread-' + thread.root.id).enabled(!this.busy)
                .onClick(() => { this.load(this.page, 'expand', thread); })
            }.width('100%').padding({left: 24}).alignItems(HorizontalAlign.Start)
          }
        }.alignItems(HorizontalAlign.Start).width('100%')
      }, (thread: Thread) => thread.root.id + '-' + thread.revision + '-' + thread.root.likes + '-' +
        thread.root.liked + '-' + thread.root.replyCount + '-' + thread.root.isReply)
      if (this.page || this.more) {
        Row({space: 12}) {
          Button('上一页').enabled(this.page > 0 && !this.busy).onClick(() => { this.load(this.page - 1); })
          Text(String(this.page + 1)).fontColor(this.ink())
          Button('下一页').enabled(this.more && !this.busy).onClick(() => { this.load(this.page + 1); })
        }
      }
    }.width('100%').padding(16).borderRadius(18).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.dark ? '#1C2121' : '#FFFFFF')
  }
}

