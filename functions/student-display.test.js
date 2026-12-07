import {test} from 'node:test';
import assert from 'node:assert/strict';
import {displayFor, syncStudentDisplay} from './student-display.js';
const user = {id:'s',displayName:' Test Student ',status:'active',roles:['student'],email:'private@example.test'};
test('projection includes only displayName for current assigned active student', () => {
  assert.deepEqual(displayFor({studentIDs:['s']},'s',user), {displayName:'Test Student'});
  for (const patch of [{id:'other'},{status:'suspended'},{roles:['supervisor']},{displayName:' '}]) {
    assert.equal(displayFor({studentIDs:['s']},'s',{...user,...patch}),null);
  }
  assert.equal(displayFor({studentIDs:[]},'s',user),null);
  assert.equal(displayFor(null,'s',user),null);
  assert.equal(displayFor({studentIDs:['s']},'s',undefined),null);
});
test('transaction rechecks current assignment and deletes stale projection', async () => {
  const writes=[];
  const reference=path=>({path,collection:name=>({doc:id=>reference(`${path}/${name}/${id}`)})});
  const db={doc:reference, runTransaction:async fn=>fn({
    get:async ref=>({data:()=>ref.path==='projects/p'?{studentIDs:[]}:user}),
    set:(ref,data)=>writes.push(['set',ref.path,data]), delete:ref=>writes.push(['delete',ref.path])
  })};
  await syncStudentDisplay(db,'p','s');
  assert.deepEqual(writes,[['delete','projects/p/studentDisplay/s']]);
});
