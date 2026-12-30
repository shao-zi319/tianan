// Synthetic local-only QA data. No books, user files or external links are read.
import { mkdirSync, writeFileSync } from 'node:fs'
import { crc32, deflateRawSync, deflateSync } from 'node:zlib'
const out=new URL('../.local/samples/',import.meta.url)
const write=(name,bytes)=>writeFileSync(new URL('Tianan-QA-'+name,out),bytes)
export function pdf(){
  const stream='BT /F1 18 Tf 40 680 Td (The range equals the maximum minus the minimum.) Tj ET'
  const objects=[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 6 0 R >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length '+stream.length+' >>\nstream\n'+stream+'\nendstream'
  ]
  let document='%PDF-1.4\n'
  let xref='xref\n0 '+(objects.length+1)+'\n0000000000 65535 f \n'
  objects.forEach((body,i)=>{
    xref+=String(document.length).padStart(10,'0')+' 00000 n \n'
    document+=(i+1)+' 0 obj\n'+body+'\nendobj\n'
  })
  return document+xref+'trailer\n<< /Root 1 0 R /Size '+(objects.length+1)+' >>\nstartxref\n'+document.length+'\n%%EOF\n'
}
// Two bars of unequal heights, for the photo/file stem import and backup checks.
function bars(){
  const width=400, height=160
  function section(tag,data){
    const chunk=Buffer.alloc(data.length+12)
    chunk.writeUInt32BE(data.length)
    chunk.write(tag,4,'ascii')
    data.copy(chunk,8)
    chunk.writeUInt32BE(crc32(chunk.subarray(4,-4)),8+data.length)
    return chunk
  }
  const header=Buffer.alloc(13)
  header.writeUInt32BE(width);header.writeUInt32BE(height,4)
  header[8]=8;header[9]=2
  const pixels=Buffer.alloc(height*(1+3*width))
  for(let y=0;y<height;y++)for(let x=0;x<width;x++){
    const bar=(x>72&&x<158&&y>82)||(x>242&&x<328&&y>21)
    const rgb=bar&&y<142 ? [0,117,108] : y===142&&x>30&&x<370 ? [25,42,39]:[241,247,246]
    pixels.set(rgb,y*(1+3*width)+3*x+1)
  }
  return Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),section('IHDR',header),
    section('IDAT',deflateSync(pixels)),section('IEND',Buffer.alloc(0))])
}
function docx(name='word/document.xml'){
  const text=Buffer.from('<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>样本平均值是数据之和与样本量的比值。</w:t></w:r></w:p></w:body></w:document>')
  const bytes=deflateRawSync(text), file=Buffer.from(name)
  const local=Buffer.alloc(30), center=Buffer.alloc(46), end=Buffer.alloc(22)
  local.writeUInt32LE(0x04034b50);local.writeUInt16LE(20,4);local.writeUInt16LE(8,8)
  local.writeUInt32LE(crc32(text),14);local.writeUInt32LE(bytes.length,18)
  local.writeUInt32LE(text.length,22);local.writeUInt16LE(file.length,26)
  center.writeUInt32LE(0x02014b50);center.writeUInt16LE(20,4);local.copy(center,6,4,30)
  end.writeUInt32LE(0x06054b50);end.writeUInt16LE(1,8);end.writeUInt16LE(1,10)
  end.writeUInt32LE(center.length+file.length,12);end.writeUInt32LE(local.length+file.length+bytes.length,16)
  return Buffer.concat([local,file,bytes,center,file,end])
}
if (import.meta.main) {
  mkdirSync(out,{recursive:true})
  write('bars.png',bars())
  write('readable.pdf',pdf())
  write('broken.pdf','%PDF-1.0\nbroken\n')
  write('sample.docx',docx())
  write('ignored.docx',docx('../word/document.xml'))
  write('bad-utf8.txt',Buffer.from([255,0,253,144]))
  write('plain.md','# 极差\n\n一组数据中的最大值与最小值之差称为极差。\n\n# 平均值\n\n把所有数据相加，再除以数据个数。')
  write('one.csv','type,stem,A,B,C,D,answer,reference,analysis\nsingle,1+1 等于多少？,1,2,3,4,B,,1 和 1 相加为 2。\n')
  const questions=Array.from({length:500},(_,i)=>({id:'case_'+i,type:'single',stem:'样本 '+(i+2)+'、'+(i+3)+'、'+(i+5)+' 的极差为？',
    options:['1','2','3','4'],answer:['C'],analysis:'最大值减最小值，结果为 3。'}))
  write('500.json',JSON.stringify({title:'数据处理 · 500 题测试',questions}))
  write('invalid-backup.json','{"format":"tianan.offline","schema":1,"sha256":"x","payload":"{}"}')
  if (process.argv.includes('--large')) write('large.txt',Buffer.alloc(16777217,65))
}
