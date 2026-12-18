import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc} from 'firebase/firestore';
let env;
const read=(uid,path)=>getDoc(doc(env.authenticatedContext(uid).firestore(),path));
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-display',firestore:{host,port:Number(port),rules:await readFile('../../firestore.rules','utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  const records={
   'users/t':{status:'active',roles:['supervisor']},'users/other':{status:'active',roles:['supervisor']},
   'users/s':{status:'active',roles:['student'],displayName:'Test Student'},
   'users/blocked':{status:'suspended',roles:['supervisor']},'users/partner':{status:'active',roles:['industryPartner']},
   'supervisorParticipations/t_c':{supervisorID:'t',cohortID:'c',status:'active'},
   'projects/p':{cohortID:'c',studentIDs:['s'],supervisorIDs:['t','blocked','partner']},
   'projects/q':{cohortID:'c',studentIDs:['s'],supervisorIDs:['other']},
   'projects/p/studentDisplay/s':{displayName:'Test Student'},
   'projects/p/studentDisplay/unassigned':{displayName:'Stale Student'},
   'projects/q/studentDisplay/s':{displayName:'Test Student'},
   'studentProfiles/s':{cohortID:'c',contactEmail:'private@example.test'}
  };
  for(const [path,data] of Object.entries(records)) await setDoc(doc(ctx.firestore(),path),data);
 });
});
after(async()=>{await env?.cleanup()});
test('only active assigned supervisor can get name; no private account/profile access',async()=>{
 await ok(read('t','projects/p/studentDisplay/s'));
 for(const uid of ['other','s','blocked','partner','missing']) await no(read(uid,'projects/p/studentDisplay/s'));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'projects/p/studentDisplay/s')));
 await no(read('t','projects/q/studentDisplay/s'));
 await no(read('t','projects/p/studentDisplay/unassigned'));
 await no(read('t','users/s'));await no(read('t','studentProfiles/s'));
 await no(getDocs(collection(env.authenticatedContext('t').firestore(),'projects/p/studentDisplay')));
});
test('clients cannot forge, change or delete display names',async()=>{
 for(const uid of ['t','s']) {
  const ref=doc(env.authenticatedContext(uid).firestore(),'projects/p/studentDisplay/s');
  await no(setDoc(ref,{displayName:'Forged'}));await no(updateDoc(ref,{displayName:'Forged'}));await no(deleteDoc(ref));
 }
});
test('revoking supervisor or student assignment immediately blocks stale display reads',async()=>{
 await env.withSecurityRulesDisabled(async ctx=>{await updateDoc(doc(ctx.firestore(),'projects/p'),{supervisorIDs:[]})});
 await no(read('t','projects/p/studentDisplay/s'));
 await env.withSecurityRulesDisabled(async ctx=>{await updateDoc(doc(ctx.firestore(),'projects/p'),{supervisorIDs:['t'],studentIDs:[]})});
 await no(read('t','projects/p/studentDisplay/s'));
});
