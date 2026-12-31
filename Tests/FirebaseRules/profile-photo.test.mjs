import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,setDoc,updateDoc,serverTimestamp,deleteField,getDoc,getDocs,collection,writeBatch,deleteDoc} from 'firebase/firestore';
let env;
const photo=uid=>({publicID:`avatars/${uid}/photo-1`,secureURL:`https://res.cloudinary.com/hkzrvbvf/image/upload/v1/avatars/${uid}/photo-1.jpg`,version:1,width:512,height:512});
const save=(uid,target,avatar,extra={})=>updateDoc(doc(env.authenticatedContext(uid).firestore(),'users',target),{avatar,updatedAt:serverTimestamp(),...extra});
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-avatar',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules','utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const [uid,role,status] of [['student','student','active'],['coordinator','coordinator','active'],['other','student','active'],['supervisor','supervisor','active'],['partner','industryPartner','active'],['blocked','student','suspended']]) {
   await setDoc(doc(ctx.firestore(),'users',uid),{id:uid,roles:[role],status,displayName:'Original name',email:`${uid}@example.test`});
  }
  await setDoc(doc(ctx.firestore(),'industryPartnerProfiles/partner'),{id:'partner'});
 });
});
after(async()=>{await env?.cleanup()});
test('all four active roles can save only their own valid photo metadata',async()=>{
 await ok(save('student','student',photo('student')));
 await ok(save('coordinator','coordinator',photo('coordinator')));
 await no(save('student','other',photo('other')));
 await no(save('coordinator','student',photo('student')));
 for(const uid of ['supervisor','partner']) {
  await ok(save(uid,uid,photo(uid)));
  await no(save(uid,'other',photo('other')));
  await no(save('other',uid,photo(uid)));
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
test('only coordinators can update a bounded description without changing identity',async()=>{
 const update=(actor,target,fields)=>updateDoc(doc(env.authenticatedContext(actor).firestore(),'users',target),{introduction:'About me',updatedAt:serverTimestamp(),...fields});
 await ok(update('coordinator','coordinator',{}));
 await ok(update('coordinator','coordinator',{introduction:''}));
 await no(update('student','student',{}));
 await no(update('coordinator','other',{}));
 await no(update('coordinator','coordinator',{introduction:'a'.repeat(1001)}));
 await no(update('coordinator','coordinator',{roles:['student']}));
});

test('every role is denied self-service name and email changes',async()=>{
 for(const uid of ['student','coordinator','supervisor','partner']) {
  for(const fields of [{displayName:'Changed name'},{email:'changed@example.test'},{introduction:'About me',displayName:'Changed name'}]) {
   await no(updateDoc(doc(env.authenticatedContext(uid).firestore(),'users',uid),{...fields,updatedAt:serverTimestamp()}));
  }
 }
});

test('photo-only projections are direct-get for active users and never expose account fields',async()=>{
 const db=env.authenticatedContext('student').firestore();
 const ref=doc(db,'profilePhotos/student');
 await ok(save('student','student',photo('student')));
 await ok(setDoc(ref,{avatar:photo('student')}));
 for(const uid of ['student','coordinator','supervisor','partner'])
  await ok(getDoc(doc(env.authenticatedContext(uid).firestore(),'profilePhotos/student')));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'profilePhotos/student')));
 await no(getDoc(doc(env.authenticatedContext('blocked').firestore(),'profilePhotos/student')));
 await no(getDocs(collection(db,'profilePhotos')));
 await no(getDoc(doc(env.authenticatedContext('other').firestore(),'users/student')));
 await no(setDoc(ref,{avatar:{...photo('student'),secureURL:'https://example.test/forged.jpg'}}));
 await no(setDoc(ref,{avatar:photo('student'),email:'private@example.test'}));
 await no(setDoc(doc(db,'profilePhotos/other'),{avatar:photo('student')}));
 await no(setDoc(ref,{avatar:photo('other')}));
});

test('photo replacement and removal can update the projection atomically',async()=>{
 const db=env.authenticatedContext('student').firestore();
 const replacement={...photo('student'),publicID:'avatars/student/photo-2',secureURL:'https://res.cloudinary.com/hkzrvbvf/image/upload/v1/avatars/student/photo-2.jpg'};
 await no(setDoc(doc(db,'profilePhotos/student'),{avatar:replacement}));
 let batch=writeBatch(db);
 batch.update(doc(db,'users/student'),{avatar:replacement,updatedAt:serverTimestamp()});
 batch.set(doc(db,'profilePhotos/student'),{avatar:replacement});
 await ok(batch.commit());
 batch=writeBatch(db);
 batch.update(doc(db,'users/student'),{avatar:deleteField(),updatedAt:serverTimestamp()});
 batch.set(doc(db,'profilePhotos/student'),{avatar:null});
 await ok(batch.commit());
 await no(deleteDoc(doc(db,'profilePhotos/student')));
 await no(setDoc(doc(db,'profilePhotos/student'),{avatar:photo('student')}));
});


test('supervisors may edit only their own bounded introduction while account identity stays locked',async()=>{
 const ref=doc(env.authenticatedContext('supervisor').firestore(),'users/supervisor');
 await ok(updateDoc(ref,{introduction:'About my supervision',updatedAt:serverTimestamp()}));
 await no(updateDoc(ref,{introduction:'a'.repeat(1001),updatedAt:serverTimestamp()}));
 await no(updateDoc(ref,{introduction:'Changed',displayName:'Changed identity',updatedAt:serverTimestamp()}));
 await no(updateDoc(doc(env.authenticatedContext('other').firestore(),'users/supervisor'),
  {introduction:'Changed by another user',updatedAt:serverTimestamp()}));
});


test('supervisor and partner replacements and removals keep photo projections in sync without changing identity',async()=>{
 for(const uid of ['supervisor','partner']) {
  const client=env.authenticatedContext(uid).firestore();
  const user=doc(client,'users/'+uid), projection=doc(client,'profilePhotos/'+uid);
  const replacement={...photo(uid),publicID:`avatars/${uid}/replacement`,
   secureURL:`https://res.cloudinary.com/hkzrvbvf/image/upload/v1/avatars/${uid}/replacement.jpg`};
  let batch=writeBatch(client);
  batch.update(user,{avatar:replacement,updatedAt:serverTimestamp()});
  batch.set(projection,{avatar:replacement});
  await ok(batch.commit());
  await ok(getDoc(doc(env.authenticatedContext('student').firestore(),'profilePhotos/'+uid)));
  await no(save(uid,uid,photo('other')));
  await no(save(uid,uid,replacement,{displayName:'Changed identity'}));
  await no(save(uid,uid,replacement,{email:'changed@example.test'}));
  await no(save(uid,uid,replacement,{roles:['coordinator']}));
  batch=writeBatch(client);
  batch.update(user,{avatar:deleteField(),updatedAt:serverTimestamp()});
  batch.set(projection,{avatar:null});
  await ok(batch.commit());
  await no(setDoc(projection,{avatar:replacement}));
 }
});

test('partner can edit organisation details while account identity stays locked',async()=>{
 const db=env.authenticatedContext('partner').firestore();
 const profile=doc(db,'industryPartnerProfiles/partner');
 const fields={organizationName:'Pearl',jobTitle:'Engineer',phone:'',website:'https://example.com',
  organizationDescription:'Industry placement provider',updatedAt:serverTimestamp()};
 const batch=writeBatch(db);
 batch.update(doc(db,'users/partner'),{displayName:'Contact',updatedAt:serverTimestamp()});
 batch.update(profile,fields);
 await no(batch.commit());
 await ok(updateDoc(profile,fields));
 await ok(updateDoc(profile,{...fields,website:''}));
 for(const change of [{id:'other'},{status:'approved'},{organizationName:' '},{jobTitle:''},
  {website:'http://example.com'},{phone:'1'.repeat(41)},{organizationDescription:'a'.repeat(2001)},{updatedAt:null}])
  await no(updateDoc(profile,{...fields,...change}));
 for(const uid of ['coordinator','supervisor','student','other-partner'])
  await no(updateDoc(doc(env.authenticatedContext(uid).firestore(),'industryPartnerProfiles/partner'),fields));
});

test('participant names expose only trusted names through direct gets',async()=>{
 const db=env.authenticatedContext('partner').firestore();
 const ref=doc(db,'participantNames/partner');
 await ok(setDoc(ref,{displayName:'Original name'}));
 await ok(getDoc(doc(env.authenticatedContext('student').firestore(),'participantNames/partner')));
 await no(getDocs(collection(db,'participantNames')));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'participantNames/partner')));
 await no(getDoc(doc(env.authenticatedContext('blocked').firestore(),'participantNames/partner')));
 await no(setDoc(ref,{displayName:'Impersonated name'}));
 await no(setDoc(ref,{displayName:'Original name',email:'private@example.test'}));
 await no(setDoc(doc(db,'participantNames/student'),{displayName:'Original name'}));
 await no(deleteDoc(ref));
});
