import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,setDoc,writeBatch,updateDoc,serverTimestamp,deleteField} from 'firebase/firestore';
let env;
const photo=uid=>({publicID:`avatars/${uid}/photo-1`,secureURL:`https://res.cloudinary.com/hkzrvbvf/image/upload/v1/avatars/${uid}/photo-1.jpg`,version:1,width:512,height:512});
const save=(uid,target,avatar,extra={})=>updateDoc(doc(env.authenticatedContext(uid).firestore(),'users',target),{avatar,updatedAt:serverTimestamp(),...extra});
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-avatar',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const [uid,role,status] of [['student','student','active'],['coordinator','coordinator','active'],['other','student','active'],['supervisor','supervisor','active'],['partner','industryPartner','active'],['other-partner','industryPartner','active'],['blocked','student','suspended']]) {
   await setDoc(doc(ctx.firestore(),'users',uid),{id:uid,displayName:uid,roles:[role],status});
  }
  await setDoc(doc(ctx.firestore(),'industryPartnerProfiles/partner'),{id:'partner'});
 });
});
after(async()=>{await env?.cleanup()});
test('all active roles can save only their own valid photo metadata',async()=>{
 await ok(save('student','student',photo('student')));
 await ok(save('coordinator','coordinator',photo('coordinator')));
 await no(save('student','other',photo('other')));
 await no(save('coordinator','student',photo('student')));
 for(const uid of ['supervisor','partner']) {
  await ok(save(uid,uid,photo(uid)));
  await no(save(uid,'student',photo('student')));
  await ok(save(uid,uid,deleteField()));
 }
 await no(save('blocked','blocked',photo('blocked')));
});
test('avatar edits cannot alter protected account fields or claim another owner',async()=>{
 await no(save('student','student',photo('other')));
 await no(save('student','student',photo('student'),{roles:['coordinator']}));
 await no(save('student','student',photo('student'),{status:'suspended'}));
 await no(save('student','student',photo('student'),{email:'changed@example.test'}));
});
test('avatar metadata rejects unsafe URLs, extra fields and invalid dimensions',async()=>{
 for(const invalid of [123, [], {...photo('student'),secureURL:123}, {...photo('student'),publicID:123}, {...photo('student'),width:1.5}, {...photo('student'),secureURL:'https://example.com/photo.jpg'},
  {...photo('student'),width:513},{...photo('student'),height:0},
  {...photo('student'),version:0},{...photo('student'),extra:'field'},
  {...photo('student'),publicID:'avatars/student/../other'}]) await no(save('student','student',invalid));
 await no(updateDoc(doc(env.unauthenticatedContext().firestore(),'users','student'),{avatar:photo('student'),updatedAt:serverTimestamp()}));
});

test('supported owners can remove photos without changing other account fields',async()=>{
 await ok(save('student','student',photo('student')));
 await ok(save('student','student',deleteField()));
 await ok(save('coordinator','coordinator',null));
 await no(save('student','coordinator',deleteField()));
 await no(save('blocked','blocked',deleteField()));
});
test('coordinators can update a bounded description alongside their own name',async()=>{
 const update=(actor,target,fields)=>updateDoc(doc(env.authenticatedContext(actor).firestore(),'users',target),{displayName:'Updated name',introduction:'About me',updatedAt:serverTimestamp(),...fields});
 await ok(update('coordinator','coordinator',{}));
 await ok(update('coordinator','coordinator',{introduction:''}));
 await no(update('student','student',{}));
 await no(update('coordinator','other',{}));
 await no(update('coordinator','coordinator',{introduction:'a'.repeat(1001)}));
 await no(update('coordinator','coordinator',{roles:['student']}));
});

test('supervisors can edit their introduction without bypassing academic name sync',async()=>{
 const edit=(uid,introduction,extra={})=>updateDoc(doc(env.authenticatedContext(uid).firestore(),'users',uid),
  {introduction,updatedAt:serverTimestamp(),...extra});
 await ok(edit('supervisor','a'.repeat(1000)));
 await ok(edit('supervisor',''));
 await no(edit('supervisor','a'.repeat(1001)));
 await no(edit('supervisor','About me',{displayName:'Unsynced'}));
 await no(edit('partner','About me'));
 await no(edit('student','About me'));
});

test('partner can save contact name and organisation together, with protected identity and role',async()=>{
 const db=env.authenticatedContext('partner').firestore();
 const profile=doc(db,'industryPartnerProfiles/partner');
 const fields={organizationName:'Pearl',jobTitle:'Engineer',phone:'',website:'https://example.com',
  organizationDescription:'Industry placement provider',updatedAt:serverTimestamp()};
 const batch=writeBatch(db);
 batch.update(doc(db,'users/partner'),{displayName:'Contact',updatedAt:serverTimestamp()});
 batch.update(profile,fields);
 await ok(batch.commit());
 await ok(updateDoc(profile,{...fields,website:''}));
 for(const change of [{id:'other'},{status:'approved'},{organizationName:' '},{jobTitle:''},
  {website:'http://example.com'},{phone:'1'.repeat(41)},{organizationDescription:'a'.repeat(2001)},{updatedAt:null}])
  await no(updateDoc(profile,{...fields,...change}));
 for(const uid of ['coordinator','supervisor','student','other-partner'])
  await no(updateDoc(doc(env.authenticatedContext(uid).firestore(),'industryPartnerProfiles/partner'),fields));
});
