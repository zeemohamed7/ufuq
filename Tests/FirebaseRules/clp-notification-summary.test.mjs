import {readFile} from 'node:fs/promises';
import {before,after,test} from 'node:test';
import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,setDoc,writeBatch,serverTimestamp} from 'firebase/firestore';
let env;
before(async()=>{
 const [host,port]=process.env.FIRESTORE_EMULATOR_HOST.split(':');
 env=await initializeTestEnvironment({projectId:'demo-ufuq-clp-summary',firestore:{host,port:Number(port),rules:await readFile(process.env.UFUQ_FIRESTORE_RULES_PATH || '../../firestore.rules', 'utf8')}});
 await env.withSecurityRulesDisabled(async ctx=>{
  for(const [path,value] of Object.entries({
   'users/coordinator':{status:'active',roles:['coordinator']},
   'users/outsider':{status:'active',roles:['coordinator']},
   'users/student':{status:'active',roles:['student']},
   'users/supervisor':{status:'active',roles:['supervisor']},
   'coordinatorAccess/coordinator':{cohortIDs:['c']},'coordinatorAccess/outsider':{cohortIDs:[]},
   'cohorts/c':{name:' Cohort 2024 '},
   'studentEnrollments/student_c':{studentID:'student',cohortID:'c',status:'active'},
   'supervisorParticipations/supervisor_c':{supervisorID:'supervisor',cohortID:'c',status:'active'}
  })) await setDoc(doc(ctx.firestore(),path),value);
 });
});
after(async()=>{await env?.cleanup()});
function publish(id,recipient,message,summaries={},actor='coordinator') {
 const db=env.authenticatedContext(actor).firestore(); const batch=writeBatch(db);
 batch.set(doc(db,'journeyTemplates',id),{id,cohortID:'c',version:1,stages:[{stage:'launch'}],publishedAt:serverTimestamp(),...summaries});
 const noteID=`${id}_${recipient}`;
 batch.set(doc(db,'users',recipient,'notifications',noteID),{id:noteID,recipientID:recipient,title:'CLP structure updated',message,destination:'clpStructure',recordID:id,createdAt:serverTimestamp(),readAt:null});
 return batch.commit();
}
test('CLP publication preserves trimmed summaries and role-specific fallbacks',async()=>{
 await ok(publish('custom','supervisor','Supervisor summary',{changeSummary:' Supervisor summary ',studentChangeSummary:' Student summary '}));
 await ok(publish('custom-student','student','Student summary',{changeSummary:' Supervisor summary ',studentChangeSummary:' Student summary '}));
 await ok(publish('student-fallback','student','Supervisor summary',{changeSummary:'Supervisor summary'}));
 await ok(publish('default-supervisor','supervisor','CLP Structure Version 1 was published for Cohort 2024.'));
 await ok(publish('default-student','student','CLP Structure Version 1 is ready for upcoming journeys in Cohort 2024.'));
});
test('CLP summaries cannot bypass cohort scope or message validation',async()=>{
 await no(publish('wrong-message','student','Forged message'));
 await no(publish('wrong-scope','student','CLP Structure Version 1 is ready for upcoming journeys in Cohort 2024.',{},'outsider'));
});
