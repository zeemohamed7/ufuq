import {initializeTestEnvironment,assertSucceeds as ok,assertFails as no} from '@firebase/rules-unit-testing';
import {doc,setDoc,getDoc,writeBatch,serverTimestamp as now,Timestamp} from 'firebase/firestore';
import {readFileSync} from 'node:fs';
for(const v of ['full']){
const env=await initializeTestEnvironment({projectId:'demo-ufuq',firestore:{host:'127.0.0.1',port:18080,rules:readFileSync('../../firestore.rules','utf8')}})
try{
await env.clearFirestore()
const seed=entries=>env.withSecurityRulesDisabled(async c=>{const db=c.firestore();for(const [path,d] of Object.entries(entries))await setDoc(doc(db,path),d)})
const m={id:'a',stage:'launch',projectID:'p',studentID:'s',status:'inProgress'}
await seed({'users/t':{status:'active',roles:['supervisor']},'users/s':{status:'active',roles:['student']},'users/x':{status:'active',roles:['supervisor']},'supervisorParticipations/t_c':{cohortID:'c',supervisorID:'t',status:'active'},'supervisorParticipations/x_c':{cohortID:'c',supervisorID:'x',status:'active'},'studentEnrollments/s_c':{cohortID:'c',studentID:'s',status:'active'},'projects/p':{id:'p',title:'Test',status:'active',cohortID:'c',studentIDs:['s'],supervisorIDs:['t']},'milestones/a':m})
const db=u=>env.authenticatedContext(u).firestore(),t=db('t'),s=db('s'),x=db('x'),path='projects/p/progressUpdateRequests/a',old=Timestamp.fromMillis(100000)
const tracker=(n,u)=>({id:'a',projectID:'p',milestoneID:'a',studentID:'s',requestedBy:u,requestCount:n,lastRequestedAt:now(),lastNotificationID:'a_reminder_'+n,createdAt:n===1?now():old})
function remind(d,u,n=1,mode='both'){
 const b=writeBatch(d), id='a_reminder_'+n
 if(mode!=='note')b.set(doc(d,path),tracker(n,u))
 if(mode!=='tracker')b.set(doc(d,'users/s/notifications/'+id),{id,recipientID:'s',title:'Progress update requested',message:'Your supervisor requested a progress update on Project Proposal for Test.',destination:'milestone',recordID:'a',createdAt:now(),readAt:null})
 return b.commit()
}
await no(remind(x,'x'));await no(remind(t,'t',1,'note'));await no(remind(t,'t',1,'tracker'));await ok(remind(t,'t'));await ok(getDoc(doc(t,path)));await no(getDoc(doc(s,path)))
const backdate=async(n,last)=>seed({[path]:{...tracker(n,'t'),createdAt:old,lastRequestedAt:last}})
await backdate(1,now());await no(remind(t,'t',2));await backdate(1,old);await ok(remind(t,'t',2));await backdate(5,old);await no(remind(t,'t',6))
console.log(v,'9 reminder checks passed')
const report=(d,u,id,opts={})=>setDoc(doc(d,'projects/p/blockers/'+id),{id,studentID:'s',reportedBy:u,text:'Help',createdAt:now(),status:'open',category:'other',urgency:'high',escalated:true,escalatedBy:u,escalatedAt:now(),...opts})
await no(report(x,'x','sup_s'));await no(report(t,'t','sup_s',{studentID:'other'}));await no(report(t,'t','sup_b',{milestoneID:'b'}));await ok(report(t,'t','sup_s'));await ok(report(t,'t','sup_a',{milestoneID:'a'}));await ok(setDoc(doc(s,'projects/p/blockers/student'),{id:'student',studentID:'s',text:'Help',status:'open',createdAt:now()}))
console.log(v,'6 blocker checks passed')
if(v==='full'){
async function review(id,skills,changes){
 const decision=changes.length?'changesRequested':'approved'
 await seed({['milestones/'+id]:{...m,id,currentSubmissionID:id,status:'pendingReview'},['progressSubmissions/'+id]:{id,milestoneID:id,projectID:'p',studentID:'s'}})
 const b=writeBatch(t);b.update(doc(t,'milestones/'+id),{status:decision,...(changes.length?{}:{approvedAt:now()})});b.set(doc(t,'submissionReviews/'+id),{id,submissionID:id,decision,reviewerID:'t',feedback:'Feedback',verifiedSkills:skills,requestedChanges:changes,createdAt:now()});return b.commit()
}
await ok(review('b',['technology'],[]));await ok(review('c',[],['Check scope']));await no(review('d',['technology','technology'],[]));await no(review('e',[],['  ']));console.log('4 review checks passed')
}
}finally{await env.cleanup()}
}
