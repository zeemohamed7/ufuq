export const maxBytes = 10 * 1024 * 1024;
export function requireStudent(account) {
  if (account?.status !== 'active' || !account.roles?.includes('student')) {
    throw Object.assign(new Error('An active student account is required.'), {status: 403});
  }
}
export function validateInput(bytes, name, contentType) {
  if (!Buffer.isBuffer(bytes) || !bytes.length || bytes.length > maxBytes ||
      contentType !== 'application/pdf' || typeof name !== 'string' ||
      !name.length || [...name].length > 255 || /[\r\n/\\]/.test(name)) {
    throw Object.assign(new Error('Choose a PDF up to 10 MiB with a valid filename.'), {status: 400});
  }
}
export function ownedAsset(asset, uid, id) {
  return asset?.metadata?.uploadedBy === uid && asset.metadata.id === id &&
    asset.metadata.storagePath === `cvs/${uid}/${id}`;
}
