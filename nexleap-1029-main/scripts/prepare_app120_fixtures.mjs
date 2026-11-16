// Package approved historical fixtures, without modifying source media.
// Usage: node scripts/prepare_app120_fixtures.mjs DESIGN_HANDOFF_ROOT OUTPUT_BUNDLE
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
const [base, dest] = process.argv.slice(2);
if (!base || !dest) throw Error('Explicit source and destination required');
const manifest = JSON.parse(fs.readFileSync(path.join(dest, 'manifest.json')));
if (manifest.assets.length !== 20 || manifest.assets.some(a => a.group !== '1')) throw Error('Folder 1 scope mismatch');
const sources = new Set(manifest.assets.map(a => path.basename(a.source)));
const old = path.join(base, 'UI-DEV-031_2026-10-22/demo/assets');
const derived = JSON.parse(fs.readFileSync(path.join(old, 'media-manifest.json')));
const receipts = [];
function copy(source, name, provenance) {
  const data = fs.readFileSync(source), output = path.join(dest, name);
  if (fs.existsSync(output) && !fs.readFileSync(output).equals(data)) throw Error('Changed destination: ' + name);
  fs.copyFileSync(source, output);
  receipts.push({file:name,bytes:data.length,sha256:crypto.createHash('sha256').update(data).digest('hex'),...provenance});
}
// Old names are historical IDs, not claims about the pictured content.
for (const prefix of ['fishing','city','studio']) for (const suffix of ['Hero','Live1','Live2']) {
  const name=prefix+suffix, item=derived[name];
  if (!item || item.provenance.some(p => !sources.has(p.sourceFile))) throw Error('Derivative outside folder 1: '+name);
  for (const ext of ['mp4','jpg']) copy(path.join(old,'media',name+'.'+ext),name+'.'+ext,{kind:'folder1-derivative',duration:item.duration,provenance:item.provenance});
}
const images = {
  'fish-01.png':path.join(old,'figma/bd77d5d7-d285-4a3c-9c1e-0cbedcec286d.png'),
  'fish-02.png':path.join(old,'figma/d23b0560-40fe-4934-beb8-00330fbb1618.png'),
  'fish-03.png':path.join(old,'figma/8038ae96-8894-4bcc-b3e0-9548de855118.png'),
  'coffee-01.png':path.join(base,'UI-DEV-014_2026-10-21/assets/studio-demo.png'),
  'coffee-02.png':path.join(base,'UI-DEV-015_2026-10-21/assets/studio-02.png'),
  'coffee-03.png':path.join(base,'UI-DEV-015_2026-10-21/assets/studio-03.png'),
  'city-01.png':path.join(old,'figma/3fc75080-0d84-40bb-9c3e-0920d44aeee6.png'),
  'city-02.png':path.join(base,'UI-DEV-015_2026-10-21/assets/city-02.png'),
  'city-03.png':path.join(base,'UI-DEV-015_2026-10-21/assets/city-03.png')
};
for (const [name,source] of Object.entries(images)) copy(source,name,{kind:'historical-generated-still',presentation:'portrait crop, never LIVE'});
fs.writeFileSync(path.join(dest,'fixture-provenance.json'),JSON.stringify({scope:'folder1 plus generated fishing coffee citywalk only',files:receipts},null,2));
console.log(JSON.stringify({originalVideos:20,generatedStills:9,derivedLoops:9,packagedBytes:fs.readdirSync(dest).reduce((s,n)=>s+fs.statSync(path.join(dest,n)).size,0)}));
