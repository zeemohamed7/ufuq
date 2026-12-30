// Only a coordinator can link approved accounts. Never infer membership from
// editable profile names or the organisation text displayed on a listing.
const validID = id => typeof id === 'string' && id.length > 0 && id.length <= 256 && !id.includes('/') && !['.', '..'].includes(id);
const partner = user => user?.roles?.length === 1 && user.roles[0] === 'industryPartner';
const unique = ids => [...new Set(ids)];

export async function processPartnerRequest(db, ref, timestamp) {
  return db.runTransaction(async tx => {
    const snapshot = await tx.get(ref);
    const request = snapshot.data();
    if (request?.status !== 'pending') return;
    const {actorID, sourceID, targetID, action} = request;
    const finish = result => tx.update(ref, {finishedAt: timestamp(), status:'done', ...result});
    const reject = message => finish({status:'failed', message});
    if (![actorID,sourceID].every(validID) || !['inventory','add','remove','transfer'].includes(action) ||
        'postingIDs' in request || 'projectIDs' in request)
      return reject('Reload contacts before changing organisation access.');
    if (snapshot.readTime.toMillis() - snapshot.createTime.toMillis() > 60000)
      return reject('Request expired. Reload contacts and try again.');
    const user = id => db.collection('users').doc(id);
    const membership = id => db.collection('partnerMemberships').doc(id);
    const registrations = db.collection('industryPartnerRegistrations');
    const [actor, source, registration, group] = await tx.getAll(
      user(actorID), user(sourceID), registrations.doc(sourceID), membership(sourceID));
    if (actor.get('status') !== 'active' || !actor.get('roles')?.includes('coordinator') || actorID === sourceID)
      return reject('Coordinator access required.');
    const org = registration.get('organizationName');
    if (!partner(source.data()) || !['active','suspended'].includes(source.get('status')) ||
        registration.get('status') !== 'approved' || typeof org !== 'string' || !org.trim())
      return reject('An approved partner registration is required.');
    const ownerID = group.get('ownerID') ?? sourceID;
    if (ownerID !== sourceID) {
      const owner = await tx.get(user(ownerID));
      return reject('Manage this organisation through its primary contact, ' + owner.get('displayName') + '.');
    }
    const current = group.get('contactIDs') ?? [];
    if (action === 'inventory') {
      const peers = (await tx.get(registrations.where('organizationName','==',org))).docs
        .filter(d=>d.id !== sourceID && d.get('status') === 'approved');
      const candidates = peers.length ? await tx.getAll(...peers.map(d=>user(d.id))) : [];
      const groups = peers.length ? await tx.getAll(...peers.map(d=>membership(d.id))) : [];
      const contacts = candidates.filter((d,i)=>partner(d.data()) &&
        (current.includes(d.id) || (!groups[i].exists && d.get('status') === 'active')))
        .map(d=>({id:d.id, name:d.get('displayName'), email:d.get('email'),
          member:current.includes(d.id), active:d.get('status') === 'active'}));
      return finish({organization:org, contacts});
    }
    if (!validID(targetID) || sourceID === targetID || actorID === targetID)
      return reject('Choose another approved partner.');
    const [target, approval, targetGroup] = await tx.getAll(user(targetID), registrations.doc(targetID), membership(targetID));
    const member = current.includes(targetID);
    if (!partner(target.data()) || (action !== 'remove' && target.get('status') !== 'active') ||
        approval.get('status') !== 'approved' || approval.get('organizationName') !== org)
      return reject('Choose an approved contact from the same organisation.');
    if ((member ? targetGroup.get('ownerID') !== sourceID : targetGroup.exists) ||
        (action === 'add' && member) || (action === 'remove' && !member))
      return reject('Organisation membership changed. Reload contacts.');

    const transfer = action === 'transfer';
    const primary = transfer ? targetID : sourceID;
    const contacts = action === 'add' ? [...current,targetID] : current.filter(id=>id !== targetID);
    const team = [primary,...contacts];
    // A new contact can already have their own postings. Consolidate those
    // with the primary account so removing a contact leaves the work intact.
    const owners = action === 'remove' || member ? [sourceID] : [sourceID,targetID];
    const postings = (await tx.get(db.collection('opportunities').where('publisherID','in',owners))).docs;
    const ids = postings.map(d=>d.id);
    const projects = new Map();
    for (let i=0; i<ids.length; i+=30) {
      const linked = await tx.get(db.collection('projects').where('opportunityID','in',ids.slice(i,i+30)));
      for (const d of linked.docs) projects.set(d.id,d);
    }
    const assigned = await tx.get(db.collection('projects').where('industryPartnerIDs','array-contains-any',owners));
    for (const d of assigned.docs) if (!d.get('opportunityID')) projects.set(d.id,d);

    // Clients can only read their own membership. New postings must copy it exactly.
    for (const id of unique([sourceID,...current,targetID])) {
      if (contacts.length && team.includes(id)) tx.set(membership(id), {ownerID:primary,contactIDs:contacts});
      else tx.delete(membership(id));
    }
    for (const d of postings) tx.update(d.ref,{publisherID:primary,contactIDs:contacts});
    for (const d of projects.values()) tx.update(d.ref,{industryPartnerIDs:team});
    if (transfer && source.get('status') === 'active') {
      tx.update(source.ref, {status:'suspended', updatedAt:timestamp(), partnerAccessOperationID:ref.id});
      tx.create(db.collection('partnerAccountAccessOperations').doc(ref.id), {
        id:ref.id, actorID, targetUID:sourceID, fromStatus:'active', toStatus:'suspended', createdAt:timestamp()
      });
    }
    finish({ownerID:primary, contactIDs:contacts, postingCount:postings.length, projectCount:projects.size});
  });
}
