// Requests are immutable to clients. One transaction records the result with all access changes.
const validID = id => typeof id === 'string' && id.length > 0 && id.length <= 256 && !id.includes('/') && !['.', '..'].includes(id);
const partner = user => user?.roles?.length === 1 && user.roles[0] === 'industryPartner';
const unique = ids => [...new Set(ids)];

export async function processPartnerRequest(db, ref, timestamp) {
  return db.runTransaction(async tx => {
    const snapshot = await tx.get(ref);
    const request = snapshot.data();
    if (request?.status !== 'pending') return;
    const {actorID, sourceID, targetID, action, postingIDs, projectIDs} = request;
    const finish = result => tx.update(ref, {finishedAt: timestamp(), status:'done', ...result});
    const reject = message => finish({status:'failed', message});
    if (![actorID,sourceID].every(validID) || !['inventory','add','remove','transfer'].includes(action))
      return reject('Invalid request.');
    if (snapshot.readTime.toMillis() - snapshot.createTime.toMillis() > 60000)
      return reject('Request expired. Reload contacts and try again.');
    const user = id => db.collection('users').doc(id);
    const registrations = db.collection('industryPartnerRegistrations');
    const [actor, source, registration] = await tx.getAll(user(actorID), user(sourceID), registrations.doc(sourceID));
    if (actor.get('status') !== 'active' || !actor.get('roles')?.includes('coordinator') || actorID === sourceID)
      return reject('Coordinator access required.');
    const org = registration.get('organizationName');
    if (!partner(source.data()) || !['active','suspended'].includes(source.get('status')) ||
        registration.get('status') !== 'approved' || typeof org !== 'string' || !org.trim())
      return reject('An approved partner registration is required.');
    const postings = db.collection('opportunities');
    const projects = db.collection('projects');
    const owned = (await tx.get(postings.where('publisherID','==',sourceID))).docs;
    const assigned = (await tx.get(projects.where('industryPartnerIDs','array-contains',sourceID))).docs;
    const ownedIDs = new Set(owned.map(d=>d.id));
    const managed = assigned.filter(d=>ownedIDs.has(d.get('opportunityID')));
    if (action === 'inventory') {
      const peers = (await tx.get(registrations.where('organizationName','==',org))).docs
        .filter(d=>d.id !== sourceID && d.get('status') === 'approved');
      const candidates = peers.length ? await tx.getAll(...peers.map(d=>user(d.id))) : [];
      const contacts = candidates.filter(d=>partner(d.data()) && d.get('status') === 'active')
        .map(d=>({id:d.id, name:d.get('displayName'), email:d.get('email')}));
      const row = (d,key) => ({id:d.id, title:d.get('title'), contacts:d.get(key) ?? []});
      return finish({organization:org, contacts, postings:owned.map(d=>row(d,'contactIDs')),
        projects:managed.map(d=>row(d,'industryPartnerIDs'))});
    }
    if (!validID(targetID) || sourceID === targetID || actorID === targetID)
      return reject('Choose another approved partner.');
    const [target, approval] = await tx.getAll(user(targetID), registrations.doc(targetID));
    if (!partner(target.data()) || target.get('status') !== 'active' ||
        approval.get('status') !== 'approved' || approval.get('organizationName') !== org)
      return reject('Choose an active, approved contact from the same organisation.');
    if (action === 'transfer') {
      const shared = (await tx.get(postings.where('contactIDs','array-contains',sourceID))).docs;
      const replace = ids => unique(ids.map(id=>id === sourceID ? targetID : id));
      for (const d of owned) tx.update(d.ref, {publisherID:targetID,
        contactIDs:(d.get('contactIDs') ?? []).filter(id=>id !== targetID && id !== sourceID)});
      for (const d of shared) {
        if (!ownedIDs.has(d.id)) tx.update(d.ref, {contactIDs:replace(d.get('contactIDs')).filter(id=>id !== d.get('publisherID'))});
      }
      for (const d of assigned) tx.update(d.ref, {industryPartnerIDs:replace(d.get('industryPartnerIDs'))});
      if (source.get('status') === 'active') {
        tx.update(source.ref, {status:'suspended', updatedAt:timestamp(), partnerAccessOperationID:ref.id});
        tx.create(db.collection('partnerAccountAccessOperations').doc(ref.id), {
          id:ref.id, actorID, targetUID:sourceID, fromStatus:'active', toStatus:'suspended', createdAt:timestamp()
        });
      }
      return finish({postingIDs:unique([...owned,...shared].map(d=>d.id)),projectIDs:assigned.map(d=>d.id)});
    }
    if (![postingIDs,projectIDs].every(ids=>Array.isArray(ids) && ids.every(validID)) ||
        !postingIDs.length && !projectIDs.length || postingIDs.some(id=>!ownedIDs.has(id)) ||
        projectIDs.some(id=>!managed.some(d=>d.id===id)))
      return reject('The selection changed. Reopen Manage contacts.');
    const update = (d,key) => {
      const ids = d.get(key) ?? [];
      tx.update(d.ref, {[key]:action === 'add' ? unique([...ids,targetID]) : ids.filter(id=>id!==targetID)});
    };
    for (const d of owned) if (postingIDs.includes(d.id)) update(d,'contactIDs');
    for (const d of managed) if (projectIDs.includes(d.id)) update(d,'industryPartnerIDs');
    finish({});
  });
}
