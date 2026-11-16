"""Generate the web fixture index from the exact native bundle; no media duplication."""
from pathlib import Path
import json,hashlib
root=Path(__file__).resolve().parents[1]
pack_path=root/'DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle/chapter-manifest.json'
pack=json.loads(pack_path.read_text())
prefix='../DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle/'
for c in pack['chapters']:
 for m in [c['hero'],*c['materials']]:
  for key in ['src','poster']:
   if m.get(key):m[key]=prefix+m[key]
for r in pack.get('recaps',[]):r['src']=prefix+r['src']
pack['manifestSHA256']=hashlib.sha256(pack_path.read_bytes()).hexdigest()
(root/'WebDemo/assets/catalog.js').write_text('window.NEXLEAP_DEMO_PACK = '+json.dumps(pack,ensure_ascii=False,separators=(',',':'))+';\n')
print(pack['manifestSHA256'],len(pack['chapters']),'chapters')
