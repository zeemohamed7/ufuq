import {test} from 'node:test';
import assert from 'node:assert/strict';
import {maxBytes, requireStudent, validateInput, ownedAsset} from './cv-policy.js';
test('only active students can use private CV endpoints', () => {
  requireStudent({status:'active',roles:['student']});
  for (const account of [null, {status:'suspended',roles:['student']}, {status:'active',roles:['supervisor']}]) {
    assert.throws(() => requireStudent(account));
  }
});
test('reject oversized, empty, incorrectly typed files and invalid filenames', () => {
  validateInput(Buffer.from('pdf'), 'cv.pdf', 'application/pdf');
  for (const args of [[Buffer.alloc(0),'cv.pdf','application/pdf'],
    [Buffer.alloc(maxBytes+1),'cv.pdf','application/pdf'],
    [Buffer.from('x'),'cv.pdf','text/plain'], [Buffer.from('x'),'../cv.pdf','application/pdf']]) {
    assert.throws(() => validateInput(...args));
  }
});
test('asset access requires matching owner, ID and logical path', () => {
  const asset = {metadata:{uploadedBy:'s',id:'v',storagePath:'cvs/s/v'}};
  assert.equal(ownedAsset(asset,'s','v'),true);
  assert.equal(ownedAsset(asset,'other','v'),false);
  assert.equal(ownedAsset(asset,'s','other'),false);
  assert.equal(ownedAsset({metadata:{...asset.metadata,storagePath:'cvs/other/v'}},'s','v'),false);
});
