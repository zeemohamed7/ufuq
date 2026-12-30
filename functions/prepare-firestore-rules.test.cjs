const test = require('node:test');
const assert = require('node:assert/strict');
const {prepareRules} = require('./prepare-firestore-rules.cjs');

test('renames declarations and calls but preserves strings, comments, and map methods', () => {
  const source = "function owner(uid) { return uid == 'owner(uid)' && data.owner(uid); } // owner(uid)\nallow read: if owner(id);";
  const result = prepareRules(source);
  assert.match(result.code, /function uf0\(uid\)/);
  assert.match(result.code, /if uf0\(id\)/);
  assert.ok(result.code.includes("'owner(uid)' && data.owner(uid)"));
  assert.ok(result.code.includes('// owner(uid)'));
  assert.equal(result.roundTripVerified, true);
});

test('avoids collisions and keeps nested same-named function scopes consistent', () => {
  const result = prepareRules('function check(uf0) { return true; } match /x { function check(v) { return v; } allow read: if check(true); }');
  assert.equal(result.aliases.uf1, 'check');
  assert.equal(Object.keys(result.aliases).length, 1);
  assert.equal((result.code.match(/function uf1\(/g) || []).length, 2);
  assert.match(result.code, /if uf1\(true\)/);
});

test('rejects malformed strings and comments instead of preparing partial rules', () => {
  assert.throws(() => prepareRules("function check() { return 'unterminated; }"), /Unclosed/);
  assert.throws(() => prepareRules('/* unfinished'), /Unclosed/);
});
