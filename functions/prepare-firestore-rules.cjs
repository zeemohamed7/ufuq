// Prepare a smaller deployment source without changing rule expressions.
// The canonical, readable source remains ../firestore.rules.
const fs = require('node:fs');
const path = require('node:path');

function tokens(source) {
  const result = [];
  for (let i = 0; i < source.length;) {
    const start = i;
    if (source.startsWith('//', i)) {
      const end = source.indexOf('\n', i);
      i = end < 0 ? source.length : end + 1;
    } else if (source.startsWith('/*', i)) {
      const end = source.indexOf('*/', i + 2);
      if (end < 0) throw new Error('Unclosed rules comment');
      i = end + 2;
    } else if (source[i] === "'" || source[i] === '"') {
      const quote = source[i++];
      let closed = false;
      while (i < source.length) {
        if (source[i] === '\\') { i += 2; continue; }
        if (source[i++] === quote) { closed = true; break; }
      }
      if (!closed) throw new Error('Unclosed rules string');
    } else if (/[A-Za-z_]/.test(source[i])) {
      while (i < source.length && /[A-Za-z0-9_]/.test(source[i])) i++;
      result.push({start, end: i, value: source.slice(start, i), identifier: true});
    } else {
      if (!/\s/.test(source[i])) result.push({start, end: i + 1, value: source[i]});
      i++;
    }
  }
  return result;
}

function rewrite(source, names) {
  const list = tokens(source);
  let result = '', cursor = 0;
  for (let i = 0; i < list.length; i++) {
    const token = list[i];
    if (!token.identifier || !names.has(token.value) ||
        list[i + 1]?.value !== '(' || list[i - 1]?.value === '.') continue;
    result += source.slice(cursor, token.start) + names.get(token.value);
    cursor = token.end;
  }
  return result + source.slice(cursor);
}

function prepareRules(source) {
  const list = tokens(source);
  const identifiers = new Set(list.filter(t => t.identifier).map(t => t.value));
  const names = new Map();
  let next = 0;
  for (let i = 0; i < list.length; i++) {
    if (list[i - 1]?.value !== 'function' || list[i + 1]?.value !== '(') continue;
    const name = list[i].value;
    if (names.has(name)) continue;
    let alias;
    do { alias = 'uf' + next++; } while (identifiers.has(alias));
    names.set(name, alias);
  }
  const body = rewrite(source, names);
  const reverse = new Map([...names].map(([name, alias]) => [alias, name]));
  if (rewrite(body, reverse) !== source) throw new Error('Rule alias round-trip failed');
  const aliases = Object.fromEntries(reverse);
  return {
    code: '// Ufuq deployment function aliases: ' + JSON.stringify(aliases) + '\n' + body,
    aliases,
    roundTripVerified: true
  };
}

if (require.main === module) {
  const input = path.resolve(__dirname, '../firestore.rules');
  const output = process.argv[2] && path.resolve(process.argv[2]);
  if (!output || output === input) throw new Error('Provide a separate output path; the readable source is never overwritten');
  const prepared = prepareRules(fs.readFileSync(input, 'utf8'));
  fs.writeFileSync(output, prepared.code);
  const config = output + '.firebase.json';
  fs.writeFileSync(config, JSON.stringify({firestore: {rules: output}}, null, 2) + '\n');
  console.log(JSON.stringify({output, config, functions: Object.keys(prepared.aliases).length, roundTripVerified: true}));
}

module.exports = {prepareRules};
