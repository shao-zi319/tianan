// This page has no JS bridge, outbound access, external fonts, viewer or script execution.
// The app sends only bounded base64 chunks via runJavaScript and polls the text result.
'use strict';
let input = null;
let offset = 0;
let state = 'idle';
let result = '';
let job = null;
function beginPdf(size) {
  if (!globalThis.pdfjsLib || !globalThis.pdfjsWorker) return 'missing';
  if (state === 'busy' || !(size > 0 && size <= 16 * 1024 * 1024)) return 'invalid';
  offset = 0;
  input = new Uint8Array(size);
  result = '';
  state = 'receiving';
  return 'ok';
}
function feedPdf(chunk) {
  if (!input || state !== 'receiving') return 'invalid';
  const bytes = atob(chunk);
  if (offset + bytes.length > input.length) return 'invalid';
  for (let i = 0; i < bytes.length; i++) input[offset++] = bytes.charCodeAt(i);
  return 'ok';
}
async function extractText(data) {
  let outcome = 'invalid';
  try {
    job = pdfjsLib.getDocument({
      data, verbosity: 0, useWorkerFetch: false, useSystemFonts: false,
      isEvalSupported: false, enableXfa: false, useWasm: false,
      disableFontFace: true, disableRange: true, disableStream: true, disableAutoFetch: true,
      isOffscreenCanvasSupported: false, isImageDecoderSupported: false, stopAtErrors: true
    });
    const doc = await job.promise;
    if (doc.numPages < 1 || doc.numPages > 500) {
      outcome = 'pages';
      return;
    }
    const pages = [];
    let length = 0;
    for (let n = 1; n <= doc.numPages; n++) {
      let page;
      let text = '';
      try {
        page = await doc.getPage(n);
        const reader = page.streamTextContent().getReader();
        while (true) {
          const part = await reader.read();
          if (part.done) break;
          for (const item of part.value.items) {
            if (typeof item.str !== 'string') continue;
            length += item.str.length + (item.hasEOL ? 1 : 0);
            if (length > 1500000) {
              outcome = 'long';
              await reader.cancel();
              return;
            }
            text += item.str + (item.hasEOL ? '\n' : '');
          }
        }
      } catch (_) {
        text = '\uFFFD'; // The import preview treats unreadable pages separately from blank pages.
      } finally {
        page?.cleanup();
      }
      pages.push(text);
    }
    result = JSON.stringify(pages);
    outcome = 'ready';
  } catch (e) {
    if (e?.name === 'PasswordException') outcome = 'locked';
  } finally {
    try { await job?.destroy(); } catch (_) {}
    job = null;
    state = outcome;
  }
}
function submitPdf() {
  if (!input || state !== 'receiving' || offset !== input.length) return 'invalid';
  state = 'busy';
  const data = input;
  input = null;
  extractText(data);
  return 'ok';
}
function pdfStatus() { return state === 'ready' ? '' + result.length : state; }
function pdfText(start) {
  let end = start + 32768;
  if (end < result.length && /[\uD800-\uDBFF]/.test(result[end - 1])) end--;
  return result.slice(start, end);
}
function clearPdf() {
  input = null;
  result = '';
  if (job) job.destroy().catch(() => {});
  if (state !== 'busy') state = 'idle';
}
