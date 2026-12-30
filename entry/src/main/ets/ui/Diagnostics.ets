import { Workspace } from '../services/Workspace';
import { blobPath, encode, loadBytes, saveText, sha256 } from '../services/Files';
import { checkLocal, LocalCheck, LocalReader, localReport } from '../domain/Diagnostics';
import { Space, Chunk } from '../domain/Types';
import { Action, Hint, SectionTitle, LineText, accent, panel, pale } from './Controls';

@Component
export struct Diagnostics {
  @ObjectLink ws: Workspace;
  @Prop dark: boolean = false;
  @State private report: string = '';
  @State private scanning: boolean = false;
  @State private total: number = 0;
  @State private vectors: boolean = false;
  @State private finished: number = 0;
  @State private notice: string = '';
  private alive: boolean = true;
  private stopped: boolean = false;
  private snapshot: Space | undefined = undefined;

  aboutToAppear(): void { this.refreshReport(); }

  aboutToDisappear(): void {
    this.alive = false;
    this.stopped = true;
  }

  private refreshReport(check?: LocalCheck): void {
    this.snapshot = this.ws.hasSpace() ? this.ws.space : undefined;
    this.report = localReport(this.snapshot, check);
  }

  private async inspect(): Promise<void> {
    if (this.scanning || !this.ws.hasSpace()) return;
    this.scanning = true;
    this.stopped = false;
    this.vectors = false;
    this.total = 0;
    this.finished = 0;
    this.notice = '';
    this.refreshReport();
    const source = this.ws.space;
    const reader: LocalReader = {
      file: async (digest: string, length: number): Promise<boolean> => {
        const bytes = await loadBytes(blobPath(digest), 16777216);
        return bytes.byteLength === length && await sha256(bytes) === digest;
      },
      piece: async (row: Chunk): Promise<boolean> => {
        return await sha256(encode(row.text).buffer as ArrayBuffer) === row.hash;
      },
      proceed: () => this.alive && !this.stopped && this.ws.space === source,
      progress: (done: number, total: number) => {
        if (this.alive) { this.finished = done; this.total = total; }
      }
    };
    try {
      const check = await checkLocal(source, reader);
      if (!check.interrupted && reader.proceed()) {
        this.vectors = true;
        this.finished = 0;
        check.index = await this.ws.inspectVectors(reader.proceed, reader.progress);
      }
      if (!this.alive) return;
      if (source !== this.ws.space) {
        this.refreshReport();
        this.notice = '学习记录已变化，请重新校验。';
        return;
      }
      this.refreshReport(check);
      if (check.interrupted || check.index?.interrupted) this.notice = '已停止。报告仅包含本次已经检查的部分。';
      else if (check.unavailable || check.inconsistent || check.changed || check.unsupported) {
        this.notice = '有文件或片段未能通过校验。请保留原件与已有备份，检查设备存储后再试。';
      } else if (check.index?.unavailable || check.index?.invalid || check.index?.mixed) {
        this.notice = '请先确认设备存储正常。若索引异常持续，请在「资料与笔记 → 向量检索」中清理并重新建立。';
      } else this.notice = '检查已结束。未保存指纹的旧片段只检查引用关系。';
    } catch (_) {
      if (this.alive) this.notice = '无法完成检查。请核对资料与可用空间。';
    } finally {
      if (this.alive) this.scanning = false;
    }
  }

  private async exportReport(): Promise<void> {
    if (this.scanning || !this.report) return;
    if (this.snapshot !== (this.ws.hasSpace() ? this.ws.space : undefined)) {
      this.refreshReport();
      this.notice = '学习记录已更新，请重新查看导出预览。';
      return;
    }
    const preview = this.report;
    await this.ws.run('正在导出诊断报告', async () => {
      try {
        if (await saveText('题岸本地诊断.txt', preview)) this.ws.toast('已导出诊断报告');
      } catch (_) { this.ws.toast('导出未完成，请检查保存位置和可用空间。'); }
    });
  }

  build() {
    Column({space: 13}) {
      LineText({text: '仅在本机统计数量，不收集学习内容、文件名、路径、连接信息或原始错误。导出前请查看下方全文。', dark: this.dark})
      if (this.ws.hasSpace()) {
        if (this.scanning) {
          if (this.vectors) {
            LineText({text: '正在校验向量索引 · 已查 ' + this.finished + ' 条', dark: this.dark})
          } else {
            LineText({text: '正在校验 · ' + this.finished + ' / ' + this.total, dark: this.dark})
            Progress({value: this.finished, total: Math.max(1, this.total), type: ProgressType.Linear})
              .width('100%').color(accent(this.dark)).backgroundColor(pale(this.dark))
          }
          Action({label: '停止校验', dark: this.dark, kind: 'neutral', onTap: () => { this.stopped = true; }})
        } else {
          Action({label: '校验附件、正文与索引', tag: 'diagnostics-check', dark: this.dark, kind: 'soft', onTap: () => { this.inspect(); }})
          LineText({text: '核对资料、题图和正文指纹，检查已建向量的位置、编码和维度。仅在本机读取。', dark: this.dark, scaleVp: 13})
        }
      }
      if (this.notice) { Hint({text: this.notice, dark: this.dark}) }
      SectionTitle({title: '导出预览', dark: this.dark})
      Column() {
        LineText({text: this.report, dark: this.dark, tone: 'ink', scaleVp: 15})
      }.width('100%').padding(17).borderRadius(18).backgroundColor(panel(this.dark))
      Action({label: '保存为文本文件', tag: 'diagnostics-save', dark: this.dark, disabled: this.scanning,
        onTap: () => { this.exportReport(); }})
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
