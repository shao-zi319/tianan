import { image } from '@kit.ImageKit';
import { Workspace } from '../services/Workspace';
import { sourcePreview, encode, sha256 } from '../services/Files';
import { localRecognitionAvailable, recognizePage } from '../services/PageRecognition';
import { sourceOf, reviseText } from '../domain/Library';
import { IMAGES, positionLabel } from '../domain/DocumentText';
import { messageOf } from '../domain/Common';
import { Source, Space, Chunk } from '../domain/Types';
import { Action, Field, Hint, LineText, SectionTitle, panel } from './Controls';

@Component
export struct SourceCorrection {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @Prop sourceId: string;
  @Prop page: number;
  @Prop piece: string;
  @Link body: string;
  @State preview: image.PixelMap | undefined = undefined;
  @State loading: boolean = false;
  @State warning: string = '';
  @State widthVp: number = 0;
  onClose: () => void = () => {};
  private hidden: boolean = false;

  aboutToAppear(): void {
    const f = sourceOf(this.ws.space, this.sourceId);
    if (f.kind === 'pdf' || IMAGES.includes(f.kind)) this.load(f);
  }

  aboutToDisappear(): void {
    this.hidden = true;
    if (this.preview) this.preview.release().catch(() => {});
  }

  private async load(f: Source): Promise<void> {
    this.loading = true;
    try {
      const pixels = await sourcePreview(f, this.page);
      if (this.hidden) await pixels.release();
      else this.preview = pixels;
    } catch (e) { if (!this.hidden) this.warning = messageOf(e as Error); }
    finally { if (!this.hidden) this.loading = false; }
  }

  private async recognize(): Promise<void> {
    const pixels = this.preview;
    if (!pixels || this.body.trim()) return;
    await this.ws.run('正在本机识别这一页', async () => {
      const text = await recognizePage(pixels);
      this.body = text;
      this.ws.toast('请对照原件检查识别结果，再保存。');
    });
  }

  private async save(): Promise<void> {
    const value = this.body.trim();
    let source = '';
    let chunk = '';
    await this.ws.run('正在保存校订版本', async () => {
      const hash = await sha256(encode(value).buffer as ArrayBuffer);
      const ok = this.ws.commit((s: Space) => {
        const next: Chunk = reviseText(s, this.sourceId, this.piece, this.page, value, hash);
        source = next.source;
        chunk = next.id;
      });
      if (!ok) source = '';
    });
    if (source) {
      this.ws.go('阅读资料', source, chunk, true);
      this.ws.toast('已保存新版本，原件和历史引用保留不变。');
    }
  }

  @Builder
  Picture() {
    if (this.preview) {
      Image(this.preview).width('100%').height(this.widthVp >= 620 ? 425 : 282).objectFit(ImageFit.Contain)
        .backgroundColor(panel(this.dark)).borderRadius(16).draggable(false).accessibilityText('原件预览')
    }
  }

  @Builder
  Editor(f: Source) {
    if (!f.archived) {
      if (this.preview && !this.piece && !this.body.trim()) {
        if (localRecognitionAvailable()) {
          Action({label: '本机识别此页文字', kind: 'soft', dark: this.dark, onTap: () => { this.recognize(); }})
        } else {
          LineText({text: '设备未提供本机文字识别，可手动录入。', dark: this.dark})
        }
      }
      Field({title: this.piece ? '校订这一段' : '补充本页正文', value: this.body, hint: '对照原件，录入或校订文字',
        max: 32000, lines: this.widthVp >= 620 ? 11 : 7, dark: this.dark,
        tag: 'source-correction', edit: (v: string) => { this.body = v; }})
      LineText({text: '校订文本将标明来源。保存会生成新的资料版本，旧引用仍可打开原文。', dark: this.dark})
      Action({label: '保存校订版本', disabled: !this.body.trim(), dark: this.dark, onTap: () => { this.save(); }})
    }
  }

  @Builder
  View(f: Source) {
    SectionTitle({title: positionLabel(f.kind, this.page), action: '返回阅读', dark: this.dark, onAction: this.onClose})
    if (this.loading) { LineText({text: '正在校验原件并生成预览…', dark: this.dark}) }
    if (this.warning) { Hint({text: this.warning, dark: this.dark, warning: true}) }
    if (this.preview && !f.archived && this.widthVp >= 620) {
      Row({space: 18}) {
        Column() { this.Picture() }.layoutWeight(1)
        Column({space: 12}) { this.Editor(f) }.layoutWeight(1)
      }.width('100%').alignItems(VerticalAlign.Top)
    } else {
      this.Picture()
      this.Editor(f)
    }
  }

  build() {
    Column({space: 14}) {
      this.View(sourceOf(this.ws.space, this.sourceId))
    }.width('100%').alignItems(HorizontalAlign.Start)
      .onAreaChange((old: Area, area: Area) => { this.widthVp = Number(area.width); })
  }
}
