import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,collection,getDoc,getDocs,setDoc,updateDoc,deleteDoc} from 'firebase/firestore';
let env;
const read=(uid,path)=>getDoc(doc(env.authenticatedContext(uid).firestore(),path));
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-display',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules', 'utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  const records={
   'users/t':{status:'active',roles:['supervisor']},'users/other':{status:'active',roles:['supervisor']},
   'users/s':{status:'active',roles:['student'],displayName:'Test Student'},
   'users/s2':{status:'active',roles:['student'],displayName:'Another Student'},
   'users/outsider':{status:'active',roles:['student']},
   'users/blocked':{status:'suspended',roles:['supervisor']},'users/partner':{status:'active',roles:['industryPartner']},
   'users/coordinator':{status:'active',roles:['coordinator']},
   'users/outsideCoordinator':{status:'active',roles:['coordinator']},
   'coordinatorAccess/coordinator':{cohortIDs:['c']},
   'coordinatorAccess/outsideCoordinator':{cohortIDs:[]},
   'supervisorParticipations/t_c':{supervisorID:'t',cohortID:'c',status:'active'},
   'studentEnrollments/s_c':{studentID:'s',cohortID:'c',status:'active'},
   'studentEnrollments/s2_c':{studentID:'s2',cohortID:'c',status:'active'},
   'studentEnrollments/outsider_c':{studentID:'outsider',cohortID:'c',status:'active'},
   'projects/p':{cohortID:'c',studentIDs:['s','s2'],supervisorIDs:['t','blocked','partner'],industryPartnerIDs:['partner']},
   'projects/q':{cohortID:'c',studentIDs:['s'],supervisorIDs:['other'],industryPartnerIDs:[]},
   'projects/p/studentDisplay/s':{displayName:'Test Student'},
   'projects/p/studentDisplay/s2':{displayName:'Another Student'},
   'projects/p/studentDisplay/unassigned':{displayName:'Stale Student'},
   'projects/q/studentDisplay/s':{displayName:'Test Student'},
   'studentProfiles/s':{cohortID:'c',contactEmail:'private@example.test'}
  };
  for(const [path,data] of Object.entries(records)) await setDoc(doc(ctx.firestore(),path),data);
 });
});
after(async()=>{await env?.cleanup()});
test('active assigned participants can get only assigned project names',async()=>{
 await ok(read('t','projects/p/studentDisplay/s'));
 await ok(read('s','projects/p/studentDisplay/s2'));
 await ok(read('s2','projects/p/studentDisplay/s'));
 await ok(read('partner','projects/p/studentDisplay/s'));
 await ok(read('coordinator','projects/p/studentDisplay/s'));
 await no(read('outsideCoordinator','projects/p/studentDisplay/s'));
 await no(read('coordinator','projects/p/studentDisplay/unassigned'));
 for(const uid of ['other','outsider','blocked','missing']) await no(read(uid,'projects/p/studentDisplay/s'));
 await no(getDoc(doc(env.unauthenticatedContext().firestore(),'projects/p/studentDisplay/s')));
 await no(read('t','projects/q/studentDisplay/s'));
 await no(read('t','projects/p/studentDisplay/unassigned'));
 await no(read('s','projects/p/studentDisplay/unassigned'));
 await no(read('partner','projects/p/studentDisplay/unassigned'));
 await no(read('partner','projects/q/studentDisplay/s'));
 await no(read('partner','users/s'));await no(read('partner','studentProfiles/s'));
 await no(read('t','users/s'));await no(read('s2','studentProfiles/s'));
 await no(read('outsider','projects/q/studentDisplay/s'));
 await no(getDocs(collection(env.authenticatedContext('t').firestore(),'projects/p/studentDisplay')));
 await no(getDocs(collection(env.authenticatedContext('s').firestore(),'projects/p/studentDisplay')));
 await no(getDocs(collection(env.authenticatedContext('partner').firestore(),'projects/p/studentDisplay')));
 await no(getDocs(collection(env.authenticatedContext('coordinator').firestore(),'projects/p/studentDisplay')));
});
test('clients cannot forge, change or delete display names',async()=>{
 for(const uid of ['t','s']) {
  const ref=doc(env.authenticatedContext(uid).firestore(),'projects/p/studentDisplay/s');
  await no(setDoc(ref,{displayName:'Forged'}));await no(updateDoc(ref,{displayName:'Forged'}));await no(deleteDoc(ref));
 }
});
test('revoking supervisor or student assignment immediately blocks stale display reads',async()=>{
 await env.withSecurityRulesDisabled(async ctx=>{await updateDoc(doc(ctx.firestore(),'projects/p'),{industryPartnerIDs:[]})});
 await no(read('partner','projects/p/studentDisplay/s'));
 await env.withSecurityRulesDisabled(async ctx=>{await updateDoc(doc(ctx.firestore(),'projects/p'),{supervisorIDs:[]})});
 await no(read('t','projects/p/studentDisplay/s'));
 await env.withSecurityRulesDisabled(async ctx=>{await updateDoc(doc(ctx.firestore(),'projects/p'),{supervisorIDs:['t'],studentIDs:['s2']})});
 await no(read('s2','projects/p/studentDisplay/s'));
 await env.withSecurityRulesDisabled(async ctx=>{await updateDoc(doc(ctx.firestore(),'projects/p'),{supervisorIDs:['t'],studentIDs:['s','s2']});await updateDoc(doc(ctx.firestore(),'studentEnrollments/s_c'),{status:'inactive'})});
 await no(read('s','projects/p/studentDisplay/s2'));
});
