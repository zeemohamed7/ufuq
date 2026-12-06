import {test} from 'node:test';
import assert from 'node:assert/strict';
import {PDFDocument} from 'pdf-lib';
import {createCVHandler} from './cv-handler.js';

const pdf = await PDFDocument.create();
pdf.addPage();
const bytes = Buffer.from(await pdf.save());
function fixture({uploadFailure = false, registryFailure = false} = {}) {
  const records = new Map([
    ['users/student', {status:'active', roles:['student']}],
    ['users/other', {status:'active', roles:['student']}],
    ['studentProfiles/student', {id:'student',cv:null}]
  ]);
  const events = [];
  const db = {doc(path) { return {
    async get() { const data = records.get(path); return {exists: data !== undefined, data:()=>data}; },
    async create(value) {
      if (registryFailure) throw new Error('registry failed');
      events.push('registered'); records.set(path,value);
    }
  }; }};
  const handler = createCVHandler({
    getAuth:()=>({async verifyIdToken(token) { if (token === 'bad') throw new Error(); return {uid:token}; }}),
    getFirestore:()=>db,
    getStorage:()=>{throw new Error('Legacy storage must not be used for registered assets');},
    Timestamp:{fromDate:date=>({toDate:()=>date})},
    cloudinary:{config(){},uploader:{upload_stream(options, callback) {return {end(data) {
      assert.equal(options.type,'private'); assert.equal(options.resource_type,'raw');
      assert.equal(options.overwrite,false); assert.match(options.public_id,/^cvs\/student\/.+\.pdf$/);
      events.push('uploaded');
      if(uploadFailure) callback(new Error('upload failed'));
      else callback(null,{type:'private',resource_type:'raw',bytes:data.length,
        created_at:new Date().toISOString(),public_id:options.public_id,asset_id:'asset',version:1});
    }};}},utils:{private_download_url(){return 'https://private.invalid/signed';}}},
    config:{cloudName:'test',apiKey:'test',apiSecret:'test'},
    fetchAsset:async()=>({ok:true,body:(async function*(){yield bytes;})()})
  });
  return {records,events,async request({method='POST',token='student',body=bytes,id}={}) {
    const req={method,rawBody:body,query:{id},get(name) {return {
      Authorization:token ? 'Bearer '+token : undefined,
      'X-CV-Filename':'CV.pdf','Content-Type':'application/pdf'
    }[name];}};
    const res={statusCode:200,headers:{},set(k,v){this.headers[k]=v;return this;},
      status(code){this.statusCode=code;return this;},json(body){this.body=body;return this;},
      type(type){this.headers.type=type;return this;},send(body){this.body=body;return this;}};
    await handler(req,res); return res;
  }};
}
test('missing or invalid authentication never reaches upload',async()=>{
  for (const token of [null,'bad']) {
    const f=fixture(); assert.equal((await f.request({token})).statusCode,401);
    assert.deepEqual(f.events,[]);
  }
});
test('invalid PDF never reaches Cloudinary',async()=>{
  const f=fixture(); assert.equal((await f.request({body:Buffer.from('not a PDF')})).statusCode,400);
  assert.deepEqual(f.events,[]);
});
test('returns the exact shared metadata only after private upload and registry acknowledgement',async()=>{
  const f=fixture();const res=await f.request();
  assert.equal(res.statusCode,200);assert.deepEqual(f.events,['uploaded','registered']);
  assert.deepEqual(Object.keys(res.body).sort(),['id','storagePath','fileName','contentType','byteCount','uploadedBy','uploadedAt'].sort());
  assert.equal(res.body.storagePath,'cvs/student/'+res.body.id);
  assert.equal(res.body.byteCount,bytes.length);
  assert.equal(f.records.get('studentProfiles/student').cv,null);
  assert.ok(f.records.has('cvAssets/'+res.body.id));
});
test('upload or registry failure returns no usable metadata',async()=>{
  for (const options of [{uploadFailure:true},{registryFailure:true}]) {
    const f=fixture(options);const res=await f.request();
    assert.equal(res.statusCode,500);assert.equal(res.body.storagePath,undefined);
    assert.equal(f.records.get('studentProfiles/student').cv,null);
    assert.equal([...f.records.keys()].some(k=>k.startsWith('cvAssets/')),false);
  }
});
test('owner can download a registered CV but another student cannot',async()=>{
  const f=fixture();const upload=await f.request();
  const owner=await f.request({method:'GET',id:upload.body.id});
  assert.deepEqual(owner.body,bytes);assert.equal(owner.headers['Cache-Control'],'no-store');
  assert.equal((await f.request({method:'GET',id:upload.body.id,token:'other'})).statusCode,403);
});
