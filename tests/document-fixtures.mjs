// Tiny synthetic files for the host parser tests and optional emulator QA.
import { deflateRawSync, inflateRawSync, crc32 } from 'node:zlib'
import { mkdirSync, writeFileSync } from 'node:fs'

// The same ArkTS parser runs under Node; only ZIP inflation and UTF-8 decoding
// are supplied by host SDK adapters.
export const util = { TextDecoder: {create: () => ({decodeToString: data => new TextDecoder().decode(data)})} }
export const zlib = {
  CompressFlushMode: {FINISH: 4},
  ReturnStatus: {STREAM_END: 1},
  createChecksumSync: () => ({crc32: async (seed, data) => crc32(new Uint8Array(data), seed)}),
  createZipSync: () => ({
    inflateInit2: async () => {},
    inflate: async stream => {
      const bytes = inflateRawSync(new Uint8Array(stream.nextIn), {maxOutputLength:stream.availableOut})
      new Uint8Array(stream.nextOut).set(bytes)
      return 1
    },
    inflateEnd: async () => {}
  })
}

export function zip(parts) {
  const bodies = [], entries = []
  let offset = 0
  for (const [name, body, method = 8] of parts) {
    const path = Buffer.from(name), data = Buffer.from(body)
    const packed = method ? deflateRawSync(data) : data
    const local = Buffer.alloc(30), index = Buffer.alloc(46)
    local.writeUInt32LE(0x04034b50)
    local.writeUInt16LE(20,4)
    local.writeUInt16LE(method,8)
    local.writeUInt32LE(crc32(data),14)
    local.writeUInt32LE(packed.length,18)
    local.writeUInt32LE(data.length,22)
    local.writeUInt16LE(path.length,26)
    index.writeUInt32LE(0x02014b50)
    index.writeUInt16LE(20,4)
    local.copy(index,6,4,30)
    index.writeUInt32LE(offset,42)
    bodies.push(local,path,packed)
    entries.push(index,path)
    offset += local.length + path.length + packed.length
  }
  const end = Buffer.alloc(22)
  const table = Buffer.concat(entries)
  end.writeUInt32LE(0x06054b50)
  end.writeUInt16LE(parts.length,8)
  end.writeUInt16LE(parts.length,10)
  end.writeUInt32LE(table.length,12)
  end.writeUInt32LE(offset,16)
  const result = Buffer.concat([...bodies, table, end])
  return result.buffer.slice(result.byteOffset,result.byteOffset + result.byteLength)
}

export const slides = [
  ['ppt/presentation.xml', '<p:presentation><p:sldIdLst><p:sldId r:id="r2"/><p:sldId r:id="r1"/><p:sldId r:id="empty"/></p:sldIdLst></p:presentation>'],
  ['ppt/_rels/presentation.xml.rels', '<Relationships><Relationship Id="r1" Target="slides/slide1.xml"/><Relationship Id="r2" Target="slides/slide2.xml"/><Relationship Id="empty" Target="slides/slide3.xml"/></Relationships>'],
  ['ppt/slides/slide1.xml', '<p:sld><a:p><a:t>方差 &amp; 标准差</a:t></a:p></p:sld>', 0],
  ['ppt/slides/slide2.xml', '<p:sld><a:p><a:t>第一讲</a:t><a:t> 平均值</a:t></a:p></p:sld>'],
  ['ppt/slides/slide3.xml', '<p:sld></p:sld>']
]
export const book = [
  ['mimetype','application/epub+zip',0],
  ['META-INF/container.xml','<container><rootfiles><rootfile full-path="OEBPS/data.opf"/></rootfiles></container>'],
  ['OEBPS/data.opf','<package><manifest><item id="two" href="part2.xhtml"/><item id="one" href="part1.xhtml"/></manifest><spine><itemref idref="one"/><itemref idref="two"/></spine></package>'],
  ['OEBPS/part1.xhtml','<!DOCTYPE html><html><head><title>目录</title></head><body><h1>第一节</h1><p>样本&#x5747;值</p><script>discard</script></body></html>'],
  ['OEBPS/part2.xhtml','<html><body><h1>第二节</h1><p>极差</p></body></html>']
]
export const captions = 'WEBVTT\n\n00:00.000 --> 00:08.300\n平均值是如何计算的？\n\n00:10.100 --> 00:15.200\n<i>求和，再除以样本量。</i>\n\n'

if (import.meta.main) {
  const dir = new URL('../.local/samples/', import.meta.url)
  mkdirSync(dir, {recursive:true})
  for (const [suffix,value] of [['pptx',new Uint8Array(zip(slides))],['epub',new Uint8Array(zip(book))],['vtt',captions]]) {
    writeFileSync(new URL('Tianan-QA-Guide.' + suffix, dir), value)
  }
}
