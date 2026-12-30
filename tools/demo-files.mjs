// Synthetic, in-memory documents for the local server and hosted uploader.
import {createServer} from 'node:http';
import {randomBytes, createCipheriv, createDecipheriv} from 'node:crypto';
import assert from 'node:assert/strict';

const files = new Map();
const port = process.argv[2]==='--check' ? 19376 : 9376;
export function demoFiles() { return files.entries(); }
const prefix = '/hkzrvbvf/raw/upload/v000000/';
function register(path, bytes) {
  assert(!files.has(prefix + path));
  files.set(prefix + path, bytes);
  return 'https://res.cloudinary.com' + prefix + path;
}

// One page with selectable text so PDFKit can extract CV evidence.
export function pdf(title, lines) {
  const rows = lines.flatMap(line => line.match(/.{1,78}(?:\s|$)/g) ?? ['']);
  const literal = text => '(' + text.replace(/[()\\]/g, '\\$&') + ') Tj';
  const stream = ['BT /F1 18 Tf 48 735 Td', literal(title), '/F1 11 Tf 18 TL T*',
    ...rows.map(line => 'T* ' + literal(line)), 'ET'].join('\n');
  const objects = ['<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    '<< /Length ' + Buffer.byteLength(stream) + ' >>\nstream\n' + stream + '\nendstream'];
  let body = '%PDF-1.4\n';
  const entries = ['0000000000 65535 f '];
  for (const [i,obj] of objects.entries()) {
    entries.push(String(Buffer.byteLength(body)).padStart(10,'0')+' 00000 n ');
    body += (i+1)+' 0 obj\n'+obj+'\nendobj\n';
  }
  const offset = Buffer.byteLength(body);
  body += 'xref\n0 6\n'+entries.join('\n')+'\ntrailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n'+offset+'\n%%EOF\n';
  return Buffer.from(body);
}

export function cvFor(uid, name, lines, uploadedAt, suffix = '') {
  const id = 'demo-'+uid+suffix;
  const storagePath = 'cvs/'+uid+'/'+id;
  const bytes = pdf(name+' - Curriculum Vitae', [uid+'@ufuq.test', ...lines]);
  return {id,storagePath,uploadedBy:uid,uploadedAt,contentType:'application/pdf',
    byteCount:bytes.length,fileName:name+' CV.pdf',downloadURL:register(storagePath+'.pdf',bytes)};
}

export function encryptedFile(folder,id,title,lines) {
  const bytes = pdf(title,lines);
  const key = randomBytes(32), nonce = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm',key,nonce);
  const sealed = Buffer.concat([nonce,cipher.update(bytes),cipher.final(),cipher.getAuthTag()]);
  const envelope = Buffer.from(JSON.stringify({ciphertext:sealed.toString('base64')}));
  return {key,byteCount:bytes.length,encryptedURL:register(folder+'/'+id+'.json',envelope)};
}

export async function serveFiles() {
  const server = createServer((req,res)=>{
    const data = files.get(req.url);
    if (!data || req.method !== 'GET') return res.writeHead(404).end();
    res.writeHead(200, {'Content-Type':req.url.endsWith('.pdf')?'application/pdf':'application/json',
      'Cache-Control':'no-store','Content-Length':data.length});
    res.end(data);
  });
  await new Promise((resolve,reject)=>server.once('error',reject).listen(port,'127.0.0.1',resolve));
  return server;
}

export async function verifyFile(url,byteCount,key) {
  const response = await fetch('http://127.0.0.1:'+port+new URL(url).pathname,{redirect:'error'});
  assert.equal(response.status,200);
  let data = Buffer.from(await response.arrayBuffer());
  if (key) {
    const sealed = Buffer.from(JSON.parse(data).ciphertext,'base64');
    const decipher = createDecipheriv('aes-256-gcm',key,sealed.subarray(0,12));
    decipher.setAuthTag(sealed.subarray(-16));
    data = Buffer.concat([decipher.update(sealed.subarray(12,-16)),decipher.final()]);
  }
  assert.equal(data.length,byteCount);
  assert(data.toString().startsWith('%PDF-'));
}
