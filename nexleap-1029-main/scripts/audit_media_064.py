"""Audit curated fixture files and overlapping body-video selections, not algorithm quality."""
import json, hashlib, subprocess, sys
from pathlib import Path
sys.path.insert(0, 'artifacts/media-tools')
import imageio_ffmpeg
from PIL import Image, ImageDraw
root = Path.cwd(); pack = root/'DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle'
manifest = pack/'chapter-manifest.json'; data = json.loads(manifest.read_text())
ff = imageio_ffmpeg.get_ffmpeg_exe(); results=[]; collisions=[]
for c in data['chapters']:
    moving=[m for m in c['materials'] if m.get('duration')]
    for i,a in enumerate(moving):
        for b in moving[i+1:]:
            x,y=a['provenance'],b['provenance']
            if x['source_url']==y['source_url']:
                overlap=min(x['start_seconds']+a['duration'],y['start_seconds']+b['duration'])-max(x['start_seconds'],y['start_seconds'])
                if overlap>0.001:collisions.append([a['id'],b['id'],overlap])
    hashes=[m['sha256'] for m in c['materials']]
    assert len(hashes)==len(set(hashes)),c['id']+' exact duplicate body asset'
    for m in [c['hero'],*c['materials']]:
        path=pack/m['src']; h=hashlib.sha256(path.read_bytes()).hexdigest();assert h==m['sha256']
        actualDuration=None
        if m.get('duration'):
            r=imageio_ffmpeg.read_frames(str(path));meta=next(r);r.close()
            size=meta['size'];actualDuration=meta['duration']
            assert abs(actualDuration-m['duration'])<.12,(m['src'],actualDuration)
            q=subprocess.run([ff,'-v','error','-i',str(path),'-f','null','-'],capture_output=True,text=True)
            assert q.returncode==0 and not q.stderr.strip(),(m['src'],q.stderr)
        else:size=Image.open(path).size
        assert size==(m['width'],m['height']) and size[0]>=540
        assert abs(size[0]/size[1]-9/16)<.001
        assert (pack/m['poster']).is_file() and (pack/m['figmaPoster']).is_file()
        results.append(dict(chapter=c['id'],file=m['src'],sha256=h,size=size,duration=actualDuration,source=m.get('sourceUrl'),selection=m.get('provenance',{}).get('start_seconds'),scene=m.get('provenance',{}).get('sceneRole'),hasAudio=m.get('hasAudio')))
assert not collisions,collisions
receipt=dict(status='PASS',manifestSHA256=hashlib.sha256(manifest.read_bytes()).hexdigest(),assetCount=len(results),bodyVideoIntervalOverlaps=collisions,assets=results,limits='Temporal non-overlap is not a perceptual uniqueness guarantee. Similar surroundings remain in continuous activities. Physical camera mounting is unverified.')
Path('docs/evidence-1029/MEDIA064_INVENTORY.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')
sheet=Image.new('RGB',(6*180,6*350),'#222');draw=ImageDraw.Draw(sheet)
for row,c in enumerate(data['chapters']):
    for col,m in enumerate([c['hero'],*c['materials']]):
        im=Image.open(pack/m['poster']);im.thumbnail((180,320));sheet.paste(im,(col*180,row*350));draw.text((col*180+4,row*350+325),c['id']+' '+m.get('type','hero'),fill='white')
sheet.save('docs/evidence-1029/MEDIA064_CONTACT.jpg',quality=85)
print('PASS',len(results),'assets; zero overlapping body video intervals')
