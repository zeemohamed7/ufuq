import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

export const coverGroups = {
  software:['campus','portal','library','maps','mobile','api'],
  data:['network','sensors','archive','data','draft'],
  design:['audit','design','brand','summer'],
  engineering:['solar','factory','cad'],
  business:['market','finance','sales'],
  logistics:['warehouse','fleet','freight'],
  media:['film']
};
export const coverGroupFor = Object.fromEntries(Object.entries(coverGroups)
  .flatMap(([group,ids]) => ids.map(id => [id,group])));
export const metadataURL = new URL('../seed-assets/opportunity-covers/covers.json',import.meta.url);

export function validateCover(image) {
  assert(/^opportunity-covers\/[A-Za-z0-9_-]{1,128}$/.test(image.publicID),'Unexpected cover folder');
  assert(Number.isSafeInteger(image.version) && image.version > 0);
  assert(Number.isSafeInteger(image.width) && image.width > 0 && image.width <= 1600);
  assert(Number.isSafeInteger(image.height) && image.height > 0 && image.height <= 1600);
  assert.equal(image.secureURL,`https://res.cloudinary.com/hkzrvbvf/image/upload/v${image.version}/${image.publicID}.jpg`);
  return image;
}

export function readOpportunityCovers() {
  const covers = JSON.parse(readFileSync(metadataURL,'utf8'));
  for (const group of Object.keys(coverGroups)) validateCover(covers[group]);
  return covers;
}
