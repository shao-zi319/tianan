// Run from the offline client checkout with Node 24. No network, private keys or credentials.
import '../tests/ark-loader.mjs'
import {X509Certificate, createHash} from 'node:crypto'
import {isIP} from 'node:net'
import {readFileSync, writeFileSync, statSync} from 'node:fs'
import {parseArgs} from 'node:util'
const {bankOrigin,bankServer,readServerFile}=await import('../entry/src/main/ets/domain/BankServer.ets')

function certificate(path) {
  if(!/\.pem$/i.test(path)||statSync(path).size>16384) throw Error('需要单份 .pem 公共证书。')
  const pem=readFileSync(path,'utf8').trim().replace(/\r\n/g,'\n')
  if(!/^-----BEGIN CERTIFICATE-----\n[A-Za-z0-9+/\n=]{128,}\n-----END CERTIFICATE-----$/.test(pem)){
    throw Error('请只使用公开的 issuer.pem 和 server.pem。禁止输入密钥或证书包。')
  }
  const cert=new X509Certificate(pem)
  if(Date.now()<cert.validFromDate.getTime()||Date.now()>cert.validToDate.getTime()) throw Error('证书未生效或已过期。')
  return cert
}

try {
  const {positionals:args}=parseArgs({allowPositionals:true})
  if(args.length!==4 || !/\.json$/i.test(args[3])) {
    throw Error('用法  node tools/remote-server-config.mjs 服务器地址 issuer.pem server.pem gateway.json')
  }
  const [address,authority,publicCert,output]=args
  const origin=bankOrigin(address)
  const host=new URL(origin).hostname.replace(/^\[|\]$/g,'')
  const issuer=certificate(authority)
  const leaf=certificate(publicCert)
  if(!issuer.ca||leaf.ca||!leaf.checkIssued(issuer)||!leaf.verify(issuer.publicKey)) {
    throw Error('服务器证书与签发证书不匹配。')
  }
  if(!(isIP(host)?leaf.checkIP(host):leaf.checkHost(host,{subject:'never'}))) {
    throw Error('服务器地址与证书中的 IP 或域名不一致。')
  }
  const key=leaf.publicKey.export({type:'spki',format:'der'})
  const pin=createHash('sha256').update(key).digest('base64')
  const body=JSON.stringify(bankServer(origin,false,issuer.toString(),pin),null,2)+'\n'
  readServerFile(body)
  writeFileSync(output,body,{encoding:'utf8',flag:'wx',mode:0o600})
  console.log('已生成',output,'\n地址',origin,'\n公钥指纹',pin,'\n请通过可信渠道核对地址和指纹。')
} catch(error) {
  console.error(error.code==='EEXIST'?'输出文件已存在，请另选新文件。':error.message)
  process.exitCode=1
}
