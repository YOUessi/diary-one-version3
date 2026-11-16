"""Reproducible 064 selection recipe. Sources are local review inputs, not app data."""
from pathlib import Path
import json, hashlib, subprocess, sys, copy
sys.path.insert(0, 'artifacts/media-tools')
import imageio_ffmpeg
from PIL import Image, ImageDraw

ROOT = Path.cwd()
PACK = ROOT / 'DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle'
FF = imageio_ffmpeg.get_ffmpeg_exe()
MANIFEST = PACK / 'chapter-manifest.json'
data = json.loads((ROOT / 'artifacts/media064/manifest-before.json').read_text())
def bi(en, zh): return dict(en=en, zh=zh)
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def source(name, path, url, creator, dims, crop, size, audio=None, license_url=None):
    return dict(name=name, path=path, url=url, creator=creator, dims=dims, crop=crop, size=size, audio=audio, license_url=license_url)
sea = source('BV1yK9pY1EaN', 'artifacts/source-research-063/tuna-boat.mp4', 'https://www.bilibili.com/video/BV1yK9pY1EaN/', '四季渔猎', [1080,1920], [0,0,1080,1920], [720,1280], 'artifacts/source-research-063/tuna-boat.m4a')
garden = source('BV1ALc5zYEpc', 'artifacts/source-research-063/garden-rooftop.mp4', 'https://www.bilibili.com/video/BV1ALc5zYEpc/', '大侠的楼顶菜园', [1080,1920], [0,0,1080,1920], [720,1280], 'artifacts/source-research-063/garden-rooftop.m4a')
paper = source('pexels-6364305', 'artifacts/media064/paper-pattern.mp4', 'https://www.pexels.com/video/a-person-making-origami-6364305/', 'Yogendra Singh', [1920,1080], [750,120,540,960], [540,960], license_url='https://www.pexels.com/license/')

def render(cid, name, src, start, duration, caption=None, crop=None, role=''):
    folder = PACK / 'assets' / cid; folder.mkdir(parents=True, exist_ok=True)
    x,y,cw,ch = crop or src['crop']; w,h = src['size']
    dest = folder / (name + ('.mp4' if duration else '.jpg'))
    args = [FF,'-hide_banner','-loglevel','error','-ss',str(start),'-i',src['path']]
    audio = name == 'video-01' and src.get('audio') and Path(src['audio']).exists()
    if audio: args += ['-ss',str(start),'-i',src['audio']]
    args += ['-vf',f'crop={cw}:{ch}:{x}:{y},scale={w}:{h}:flags=lanczos,setsar=1','-threads','2']
    if duration:
        args += ['-t',str(duration),'-r','30','-c:v','libx264','-preset','fast','-crf','20','-pix_fmt','yuv420p','-movflags','+faststart']
        args += ['-map','0:v:0','-map','1:a:0','-c:a','aac','-b:a','128k'] if audio else ['-an']
    else: args += ['-frames:v','1','-q:v','2']
    subprocess.run(args+['-y',str(dest)],check=True)
    poster = folder / (name+'-poster.jpg') if duration else dest
    if duration: subprocess.run([FF,'-loglevel','error','-i',str(dest),'-frames:v','1','-q:v','2','-y',str(poster)],check=True)
    figma = poster.with_name(poster.stem+'-figma.jpg')
    im = Image.open(poster); im.thumbnail((720,1280)); im.save(figma,quality=88)
    rel = lambda p: str(p.relative_to(PACK))
    provenance = dict(source_id=src['name'],source_url=src['url'],creator=src['creator'],source_file=src['path'],source_sha256=sha(Path(src['path'])),start_seconds=start,duration_seconds=duration,source_dimensions=src['dims'],crop=dict(x=x,y=y,width=cw,height=ch),upscaled=False,nativeCropToPortrait=True,origin='internal_reference_video_segment' if duration else 'video_frame_extraction',pov_status='FORWARD_OR_OWN_HANDS_VIEW_SELECTED_ONLY',camera_rig_verified=False,nexleap_hardware_capture=False,audio='Original published soundtrack' if audio else 'Silent source derivative',sceneRole=role,usage='Internal demo reference; source attribution retained; commercial license not established' if not src.get('license_url') else 'Pexels source; license URL recorded')
    if src.get('license_url'): provenance['license_url']=src['license_url']
    item=dict(id=cid+'-'+name,type='photo' if duration is None else 'video' if name=='video-01' else 'live',src=rel(dest),poster=rel(poster),figmaPoster=rel(figma),width=w,height=h,duration=duration,hasAudio=bool(audio),audibleAudio=bool(audio),bytes=dest.stat().st_size,sha256=sha(dest),sourceUrl=src['url'],provenance=provenance,focalPoint=dict(x=.5,y=.5),objectPosition='50% 50%',coverPosition='50% 50%',objectFit='cover')
    if name=='hero': item['excludedFromBodyCount']=True
    else: item['caption']=caption
    return item

configs = [
 dict(id='sea-fishing',source=sea,day='2026-08-15',storageDay='2026-08-19',time='19:40',place=bi('Bluewater Bay','蓝湾海域'),title=bi('When the sea comes alive','灯亮起来，海也热闹了'),teaser=bi('Open water gives way to blue light, bending rods and a flash of silver. The wait finally turns into something worth sharing.','白天的海风，夜里的蓝光，忽然绷紧的鱼线。等来的那一抹银色，让这趟出海有了故事。'),summary=bi('We head out while there is still light over the water. After dark, the boat lights reveal fish moving below the surface. A bent rod, a splash beside the net, and a flash of silver turn a patient evening into a memory with a little more energy.','出发时，海上还亮着。入夜后，船灯把鱼群映在蓝色的水里。弯下的竿尖、抄网旁的水花，还有靠近水面的那抹银色，让等待变成了值得一起回味的热闹。'),tags=[bi('Sea fishing','海钓'),bi('On the water','海上')],jobs=[('hero',14.2,2,None,'Daylight offshore setting',None),('live-01',38,3,bi('A bend in the rod','竿尖有了回应'),'Rod and blue water',None),('photo-01',23,None,bi('Lights along the boats','船灯照亮夜色'),'Night boats environment',None),('live-02',81,3,bi('A splash beside the net','抄网旁的一阵水花'),'Landing action',None),('photo-02',86,None,bi('Silver against the blue','蓝色海水里的一抹银'),'Fish detail',None),('video-01',70,10,bi('Bringing it alongside','慢慢把它带到船边'),'Fish approaches and net enters',None)]),
 dict(id='gardening',source=garden,day='2026-08-14',storageDay='2026-08-18',time='09:15',place=bi('Willow Court','柳庭小区'),title=bi('A little harvest at home','把新鲜摘回家'),teaser=bi('Leaves to tend, seedlings to check, and berries ready for the basket. A little everyday care comes back as something sweet.','摸摸叶子，看看新苗，再把成熟的果实摘进篮子。平日一点点的照料，变成了今天的小收获。'),summary=bi('The rooftop is full of small changes: fresh leaves, a tray of seedlings, and berries turning red. There is no rush between checking the plants and picking what is ready. By the end, a little basket holds the reward for all those ordinary mornings of care.','屋顶每天都有一点变化：新长的叶子、育苗盘里的嫩芽，还有慢慢变红的草莓。看一看，摸一摸，再摘下成熟的果实。照料植物的日常，就这样攒成了篮子里的鲜甜。'),tags=[bi('Gardening','园艺'),bi('Small harvest','小小丰收')],jobs=[('hero',118,2,None,'Harvest basket overview',None),('live-01',38,3,bi('Checking the fresh leaves','看看新长的叶子'),'Leaf care',None),('photo-01',5,None,bi('A garden above the city','城市上方的小菜园'),'Rooftop environment',None),('live-02',164,3,bi('A new tray of seedlings','一盘新的小苗'),'Seedling tray',None),('photo-02',151,None,bi('Enough for a little basket','刚好装满一个小篮子'),'Harvest result',None),('video-01',130,10,bi('Picking what is ready','摘下已经成熟的果实'),'Strawberry picking process',None)]),
 dict(id='paper-craft',source=paper,day='2026-08-13',time='16:20',place=bi('Willow Studio','柳枝工坊'),title=bi('A quiet hour, made by hand','把一张纸，折成一点心意'),teaser=bi('Patterned paper, patient folds, and a table scattered with small ideas. Making something by hand gives the afternoon a gentler pace.','挑一张喜欢的花纸，沿着折痕慢慢压平。桌上散落的小作品，让下午有了更轻缓的节奏。'),summary=bi('A sheet of patterned paper becomes a reason to slow down. The hands fold, turn, and press while small finished shapes wait nearby. Nothing needs to be perfect; the pleasure is in watching an ordinary sheet gradually become something made with care.','挑好花纸，对齐，压平，再翻过来折下一道。小小的作品放在桌边，新的形状在双手之间慢慢出现。不急着把它做到完美，认真做一件小事，本身就很让人满足。'),tags=[bi('Paper craft','纸艺'),bi('Making things','手工')],jobs=[('hero',10,2,None,'Opening the folded paper',None),('live-01',1,3,bi('Pressing the first fold','压平第一道折痕'),'First crease',None),('photo-01',0,None,bi('Little shapes for inspiration','桌边的小小灵感'),'Finished paper shapes',[0,0,606,1078]),('live-02',14,3,bi('Turn it over, try another fold','翻一面，再折一次'),'Turning and opening',None),('photo-02',4,None,bi('Choosing the next pattern','挑选下一张花纸'),'Paper and tools',[1314,0,606,1078]),('video-01',20,10,bi('A few patient folds','慢慢折出新的形状'),'Continuous construction',None)])
]
for c in configs:
    parts=[render(c['id'],name,c['source'],t,dur,cap,crop,role) for name,t,dur,cap,role,crop in c['jobs']]
    chapter={k:c[k] for k in ['id','title','teaser','summary','tags']}
    pres=dict(day=c['day'],time=c['time'],place=c['place'],locationIsFictional=True,notice='Fictional demo location/date, not source EXIF or device GPS.')
    if c.get('storageDay'):pres['storageDay']=c['storageDay']
    chapter.update(demoOnly=True,period=bi('Demo','演示'),myStory='',hero=parts[0],materials=parts[1:],demoPresentation=pres)
    data['chapters']=[x for x in data['chapters'] if x['id'] not in [c['id'],'model-making']]+[chapter]
    print(c['id'],'rendered',flush=True)

# Move the old three in front by date, preserving their existing identifiers and notes.
places={'hiking':bi('Pine Ridge','松岚山'),'cycling':bi('Maple Loop','枫林环道'),'citywalk':bi('Cedar Street','杉树街')}
for c in data['chapters']:
    if c['id'] in places:
        c['demoPresentation']['place']=places[c['id']]
        c['demoPresentation']['locationIsFictional']=True
        c['demoPresentation']['notice']='Fictional demo location/date, not source EXIF or device GPS.'

# Existing hiking Live duplicated the 10s video. Select another forward-only forest interval.
hike=next(c for c in data['chapters'] if c['id']=='hiking')
hsrc=source('pexels-29142354','../Nexleap-Diary-One/04_App/design_handoffs/UI-DEV-060_2026-10-29/assets/sources/hiking/pexels_29142354.mp4','https://www.pexels.com/video/autumn-walk-on-forest-trail-pov-29142354/','8 K',[2160,3840],[314,0,1530,2720],[1080,1920],license_url='https://www.pexels.com/license/')
hike['materials'][2]=render('hiking','live-02',hsrc,6,3,bi('The path keeps winding','小路还在往前延伸'),role='Forward forest path, distinct interval from first Live')
hike['hero'].pop('sourceMaterialId',None) # Hero remains the ridge preview; body Live no longer uses that source.
city=next(c for c in data['chapters'] if c['id']=='citywalk')
csrc=source('28899417','../Nexleap-Diary-One/04_App/design_handoffs/UI-DEV-061_2026-10-29/assets/sources/citywalk/28899417.mp4','https://www.pexels.com/video/busy-street-scene-in-urban-istanbul-28899417/','Sururi Ballıdağ Director',[2160,3840],[0,0,2160,3840],[1080,1920],license_url='https://www.pexels.com/license/')
city['materials'][2]=render('citywalk','live-02',csrc,12,3,city['materials'][2]['caption'],role='Street continuation after the manual video interval')
data.update(updated='2026-10-30',revision='064-varied-scenes',demoLocationPolicy='All named locations are fictional display fixtures; no inferred GPS.',selectionPolicy='Non-overlapping body video intervals; vary environment, action, detail and result. Counts are demo fixtures only.')
MANIFEST.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
# Some older fixtures declared Figma thumbnail names without packaging those files.
# Keep every declared reference resolvable, including the unchanged original pack.
for chapter in data['chapters']:
    for media in [chapter['hero'], *chapter['materials']]:
        thumbnail = PACK / media['figmaPoster']
        if not thumbnail.exists():
            im = Image.open(PACK / media['poster'])
            im.thumbnail((720, 1280))
            im.save(thumbnail, quality=88)
sheet=Image.new('RGB',(6*180,3*350),'#222');draw=ImageDraw.Draw(sheet)
for row,c in enumerate(data['chapters'][-3:]):
    for col,m in enumerate([c['hero'],*c['materials']]):
        im=Image.open(PACK/m['poster']);im.thumbnail((180,320));sheet.paste(im,(col*180,row*350));draw.text((col*180+4,row*350+325),m['id'],fill='white')
sheet.save('artifacts/media064/final064.jpg')
print('Manifest:',sha(MANIFEST))
