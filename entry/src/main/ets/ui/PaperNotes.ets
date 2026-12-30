import { Workspace } from '../services/Workspace';
import { Edition, Note, newNote } from '../domain/Types';
import { stamp } from '../domain/Common';
import { Action, ink, dim, layer, accent, panel, pressEffect } from './Controls';
import { ReviewText } from '../pages/ReviewText';

// Notes stay keyed to the exact edition. They are never posted to a discussion service.
@Component
export struct PaperNotes {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop q: Edition;
  @State private shown: number = 3;
  @State private expanded: string = '';
  beforeLeave: () => boolean = () => true;

  private rows(): Note[] {
    return this.ws.space.notes.filter((n: Note) => n.key === this.q.key)
      .sort((a: Note, b: Note) => b.changed - a.changed);
  }

  private createComment(): void {
    if (!this.beforeLeave()) return;
    const note = newNote(this.q.topics[0] || '', this.q.citation, this.q.key);
    if (this.q.sourceOffset) note.sourceOffset = this.q.sourceOffset;
    note.title = '题评 · ' + (this.q.stem.trim().slice(0, 32) || '图片题');
    this.ws.pendingNote = note;
    this.ws.go('编辑笔记');
  }

  build() {
    Column({space: 10}) {
      Row() {
        Text('本机题评' + (this.rows().length ? '  ' + this.rows().length : ''))
          .fontSize(17).fontWeight(FontWeight.Medium).fontColor(ink(this.dark)).layoutWeight(1)
        Action({label: '写题评', tag: 'question-comment', kind: 'soft', compact: true,
          dark: this.dark, onTap: () => this.createComment()})
      }.width('100%')
      if (!this.rows().length) {
        Text('写下解题心得，保存到本题笔记。').fontSize(14).fontColor(dim(this.dark))
      }
      ForEach(this.rows().slice(0, this.shown), (n: Note) => {
        Column({space: 6}) {
          Text(n.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(ink(this.dark))
            .maxLines(1).textOverflow({overflow: TextOverflow.Ellipsis})
          if (this.expanded === n.id) {
            ReviewText({content: n.body, dark: this.dark, textSize: 16})
            if (n.ink) {
              Image(n.ink).width('100%').height(210).objectFit(ImageFit.Contain).backgroundColor(Color.White)
                .borderRadius(14).draggable(false).accessibilityText('题评手写笔记')
            }
          } else {
            Text(n.body).fontSize(15).lineHeight(23).fontColor(ink(this.dark))
              .maxLines(4).textOverflow({overflow: TextOverflow.Ellipsis})
          }
          Row({space: 8}) {
            Text(stamp(n.changed) + (n.card ? ' · 复习卡片' : '')).fontSize(13)
              .fontColor(dim(this.dark)).layoutWeight(1).maxLines(2).textOverflow({overflow: TextOverflow.Ellipsis})
            Button(this.expanded === n.id ? '收起' : '展开').height(36).fontSize(14).padding({left: 6, right: 6})
              .backgroundColor(Color.Transparent).fontColor(accent(this.dark)).clickEffect(pressEffect(this.ws.prefs.motion))
              .onClick(() => { this.expanded = this.expanded === n.id ? '' : n.id; })
            Button('编辑').height(36).fontSize(14).padding({left: 6, right: 6})
              .backgroundColor(Color.Transparent).fontColor(accent(this.dark)).clickEffect(pressEffect(this.ws.prefs.motion))
              .onClick(() => { if (this.beforeLeave()) this.ws.go('编辑笔记', n.id); })
          }.width('100%')
        }.width('100%').padding(14).alignItems(HorizontalAlign.Start).backgroundColor(layer(this.dark)).borderRadius(14)
      }, (n: Note) => n.id + n.changed)
      if (this.shown < this.rows().length) {
        Action({label: '再看几条', kind: 'text', compact: true, dark: this.dark, onTap: () => { this.shown += 5; }})
      }
    }.padding(16).width('100%').alignItems(HorizontalAlign.Start)
      .backgroundColor(panel(this.dark)).borderRadius(18)
      .transition(this.ws.prefs.motion ? TransitionEffect.opacity(0).animation({duration: 160}) : TransitionEffect.IDENTITY)
  }
}
