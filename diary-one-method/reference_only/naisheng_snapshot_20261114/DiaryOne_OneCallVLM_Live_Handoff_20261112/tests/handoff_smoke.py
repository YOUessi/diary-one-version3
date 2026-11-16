#!/usr/bin/env python3
"""Offline contract check. No API, weights, user images or network needed."""
import sys,json,hashlib
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
S=ROOT/"source"
sys.path[:0]=[str(S/"services/algorithm/algorithm/src"),str(S/"services/bff")]
from diary_one_ci import direct_vlm_compact as c,direct_vlm as d
def main():
 assert c.MAX_GALLERY==d.MAX_GALLERY==10
 assert c.SCHEMA["properties"]["chapters"]["items"]["properties"]["selected_images"]["maxItems"]==10
 assert "最多10张" in c.prompt(image_count=20,clip_count=10)
 e=[]
 for i in range(1,21):
  a={"asset_id":f"clip_{(i-1)//2+1}","sequence_index":(i-1)//2}
  f={"frame_id":f"f_{i}","source_timestamp_ms":3000}
  e.append((a,f,Path(f"/dev/null/f_{i}.jpg")))
 def obj(indices):
  return {"chapters":[{"title":"连续海边漫步","story":"沿着海滨步行经过不同的建筑和商店，最后抵达观景台。",
   "selected_images":indices,"key_moments":[{"text":"沿海滨步行","image_index":3}]}],"excluded_images":[]}
 valid,errs,repairs=c.convert(obj([1,3,5]),e)
 assert valid and not errs and not repairs,(errs,repairs)
 assert len(valid["chapters"][0]["experience_frame_ids"])==3
 invalid,errs,repairs=c.convert(obj(list(range(1,12))),e)
 assert invalid is None and any("over_limit" in x for x in errs),errs
 assert not repairs
 invalid,errs,repairs=c.convert(obj([1,1,3]),e)
 assert invalid is None and errs and not repairs
 schema_file=S/"services/bff/shared/contracts/direct_vlm_chapter_v01.schema.json"
 schema=json.loads(schema_file.read_text())
 assert schema["properties"]["chapters"]["items"]["properties"]["selected_media"]["maxItems"]==10
 digest=hashlib.sha256(schema_file.read_bytes()).hexdigest()
 assert digest in (S/"apps/mobile/src/config/algorithmLock.ts").read_text()
 assert "gallery.length > 10" in (S/"apps/mobile/src/cloud/validateDirectVlmResult.ts").read_text()
 assert "len(gallery) <= 10" in (S/"services/bff/shared/direct_result_contract.py").read_text()
 assert (S/"apps/mobile/src/evidence/mobileclip/coverageV07.ts").exists()
 assert (S/"apps/mobile/src/evidence/mobileclip/endpointV05.ts").exists()
 assert "isApplePhotosPaired" in (S/"apps/mobile/modules/diary-one-vision/ios/ChapterMotionExporter.swift").read_text()
 assert not list(S.rglob("*.onnx")) and not list(S.rglob("prompts.f32.bin"))
 print("HANDOFF_SMOKE_PASS: max10, preserve IDs, reject invalid, BFF/mobile hash, V05 Motion, weights excluded")
if __name__=="__main__":main()
