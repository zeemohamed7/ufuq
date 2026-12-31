import assert from 'node:assert/strict';
import {readFile,writeFile} from 'node:fs/promises';
import {initializeApp,deleteApp} from 'firebase-admin/app';
import {demoCredential,demoFirestore} from './demo-credential.mjs';
import {listings} from './demo-catalogue.mjs';
import {coverGroups,coverGroupFor,metadataURL,validateCover} from './opportunity-covers.mjs';

const args=process.argv.slice(2), projectId='ufuq-afa76';
const apply=args.includes('--apply'), useFirebaseCLI=args.includes('--firebase-cli');
assert(args.every(arg=>['--apply','--firebase-cli','--confirm='+projectId].includes(arg)),'Unknown argument');
assert(!apply || args.includes('--confirm='+projectId),'Apply requires --confirm='+projectId);
assert(!Object.keys(process.env).some(key=>key.endsWith('_EMULATOR_HOST')),'Hosted covers only; leave emulator variables unset');
assert.deepEqual(Object.keys(coverGroupFor).sort(),Object.keys(listings).sort());
const app=initializeApp({projectId,credential:demoCredential(useFirebaseCLI)});
const db=demoFirestore(app,useFirebaseCLI);
const refs=Object.keys(listings).map(id=>db.doc('opportunities/'+id));
try {
  const previous=await db.getAll(...refs);
  for(const doc of previous) {
    assert(doc.exists && doc.get('title')===listings[doc.id].title && doc.get('publisherID')===listings[doc.id].publisherID,
      'Hosted listing does not match seed: '+doc.id);
  }
  console.log(projectId,apply?'Apply covers only':'Read-only preview',refs.length,'listings,',Object.keys(coverGroups).length,'original photographs');
  if(apply) {
    const covers={};
    for(const group of Object.keys(coverGroups)) {
      const bytes=await readFile(new URL('../seed-assets/opportunity-covers/'+group+'.jpg',import.meta.url));
      assert(bytes.length<=3*1024*1024 && bytes[0]===255 && bytes[1]===216,'Expected a JPEG smaller than 3 MiB');
      const form=new FormData();form.set('upload_preset','ufuq_opportunity_covers');
      form.set('file',new Blob([bytes],{type:'image/jpeg'}),group+'.jpg');
      const response=await fetch('https://api.cloudinary.com/v1_1/hkzrvbvf/image/upload',{
        method:'POST',body:form,redirect:'error',signal:AbortSignal.timeout(60000)});
      const result=await response.json();
      assert(response.ok,result.error?.message ?? 'Cover upload failed');
      const image=validateCover({publicID:result.public_id,secureURL:result.secure_url,version:result.version,width:result.width,height:result.height});
      const download=await fetch(image.secureURL,{redirect:'error',signal:AbortSignal.timeout(30000)});
      assert(download.ok,'Cover download failed');
      const downloaded=new Uint8Array(await download.arrayBuffer());
      assert(downloaded[0]===255 && downloaded[1]===216,'Cover download is not a JPEG');
      covers[group]=image;console.log('Uploaded and verified:',group);
      // Preserve successful metadata even if a subsequent upload fails; no database writes yet.
      await writeFile(metadataURL,JSON.stringify(covers,null,2)+'\n');
    }
    await db.runTransaction(async transaction=>{
      const current=await transaction.getAll(...refs);
      for(const [index,doc] of current.entries()) {
        assert.equal(doc.updateTime.toMillis(),previous[index].updateTime.toMillis(),'Listing changed during upload: '+doc.id);
      }
      for(const doc of current) transaction.update(doc.ref,{coverImage:covers[coverGroupFor[doc.id]]});
    });
    for(const doc of await db.getAll(...refs)) assert.deepEqual(doc.get('coverImage'),covers[coverGroupFor[doc.id]]);
    console.log('Verified cover images on all',refs.length,'hosted listings. Other fields unchanged.');
  }
} finally {await db.terminate();await deleteApp(app);}
