import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createApp} from './app.js';

test('portable HTTP adapter exposes health and forwards raw PDF bytes',async()=>{
  const server=createApp(async(req,res)=>{
    assert.equal(req.method,'POST');assert.deepEqual(req.rawBody,Buffer.from('pdf'));
    res.json({forwarded:true});
  }).listen(0,'127.0.0.1');
  await new Promise(resolve=>server.once('listening',resolve));
  try {
    const base='http://127.0.0.1:'+server.address().port;
    assert.deepEqual(await (await fetch(base+'/health')).json(),{status:'ok'});
    const upload=await fetch(base+'/cvFiles',{method:'POST',headers:{'Content-Type':'application/pdf'},body:'pdf'});
    assert.deepEqual(await upload.json(),{forwarded:true});
    assert.equal((await fetch(base+'/missing')).status,404);
  } finally {await new Promise(resolve=>server.close(resolve));}
});
