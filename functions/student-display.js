// Only this projection is shared with assigned supervisors; never copy account/profile objects.
export function displayFor(project, studentID, user) {
  if (!project?.studentIDs?.includes(studentID) || user?.id !== studentID ||
      user?.status !== 'active' || !user?.roles?.includes('student') ||
      typeof user?.displayName !== 'string' || !user.displayName.trim()) return null;
  return {displayName: user.displayName.trim()};
}

export async function syncStudentDisplay(db, projectID, studentID) {
  const projectRef = db.doc(`projects/${projectID}`);
  const displayRef = projectRef.collection('studentDisplay').doc(studentID);
  // Read current records, not event payloads: delayed/out-of-order events cannot restore an old assignment/name.
  await db.runTransaction(async tx => {
    const [project, user] = await Promise.all([
      tx.get(projectRef), tx.get(db.doc(`users/${studentID}`))
    ]);
    const display = displayFor(project.data(), studentID, user.data());
    if (display) tx.set(displayRef, display);
    else tx.delete(displayRef);
  });
}
