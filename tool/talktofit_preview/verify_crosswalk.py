#!/usr/bin/env python3
"""Validate an inert candidate crosswalk against the exact pinned library and current SETKEEP inputs.

This tool is not a migration and never writes app data. stdout is an audit of
headers, license hashes and dependency sizes. No candidate becomes enabled.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess

HERE = Path(__file__).resolve().parent
p = argparse.ArgumentParser(description=__doc__)
p.add_argument("--setkeep", required=True, type=Path)
p.add_argument("--upstream", required=True, type=Path)
p.add_argument("--manifest", type=Path, default=HERE / "crosswalk.v2.2.4.json")
args = p.parse_args()
def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))
def require(condition, message):
    if not condition:
        raise ValueError(message)
def digest(data):
    return hashlib.sha256(data).hexdigest()
def git(*cmd):
    return subprocess.check_output(["git", "-C", str(args.upstream), *cmd], text=True).strip()

manifest = read_json(args.manifest)
require(manifest["mode"] == "candidate_only_no_activation", "manifest must not activate media")
require(git("rev-parse", "HEAD") == manifest["upstream"]["commit"], "wrong upstream commit")
require(not git("status", "--porcelain", "--untracked-files=no"), "tracked upstream files modified")
source_rows = read_json(args.setkeep / "tool/exercise_forms/catalog.json")["exercises"]
selectable = {e["exerciseId"]: e for e in source_rows if e.get("selectable") is not False}
vital = read_json(args.setkeep / "tool/vital_media/mapping.json")["mappings"]
media_source = (args.setkeep / "lib/exercise_media.dart").read_text(encoding="utf-8")
custom_rows = re.findall(
    r"'([^']+)': ExerciseMedia\(\s*exerciseId: '([^']+)',\s*provider: 'setkeep_original',\s*providerAssetId: '([^']+)'",
    media_source
)
require(all(a == b for a,b,c in custom_rows), "custom media ID mismatch")
old_media = {
    row["exerciseId"]: {"provider":"vital_animations","providerAssetId":row["providerAssetId"]}
    for row in vital
}
require(len(old_media) == len(vital), "duplicate Vital ID")
for id_, _, asset in custom_rows:
    require(id_ not in old_media, "duplicate old media")
    old_media[id_] = {"provider":"setkeep_original","providerAssetId":asset}
rows = manifest["entries"]
require(len(rows) == len(selectable) == len({r["exerciseId"] for r in rows}), "duplicate/missing SETKEEP IDs")
require({r["exerciseId"] for r in rows} == set(selectable), "manifest differs from selectable master")
require(set(old_media) <= set(selectable), "old media includes nonselectable ID")
catalog_data = read_json(args.upstream / "data/catalog.json")
catalog = {e["id"]: e for e in catalog_data}
require(len(catalog) == len(catalog_data) == 682, "unexpected pinned catalog")
def counts(items):
    c = Counter(r["status"] for r in items)
    return {status:c[status] for status in ("strong","review","unmatched")}
require(manifest["summary"]["selectable"] == len(rows), "invalid count")
require(manifest["summary"]["all"] == counts(rows), "invalid all count")
require(manifest["summary"]["existing"] == counts(r for r in rows if r["existingGuide"]), "invalid linked count")
require(manifest["summary"]["missing"] == counts(r for r in rows if not r["existingGuide"]), "invalid missing count")
for provider,key in [("vital_animations","vital"),("setkeep_original","self")]:
    require(manifest["summary"][key] == counts(r for r in rows if r["existingGuide"] and r["existingGuide"]["provider"] == provider), "invalid provider count")
initial = Counter(r["priorMissingStatus"] for r in rows if not r["existingGuide"])
require(dict(initial) == manifest["summary"]["initialMissing"], "invalid prior count")

seen = defaultdict(list)
for row in rows:
    id_ = row["exerciseId"]
    require(row["activation"] == "not_verified_do_not_enable", f"unexpected activation {id_}")
    require(row["existingGuide"] == old_media.get(id_), f"old media mismatch {id_}")
    require(all(row[k] == selectable[id_][k] for k in (
        "exerciseName","category","equipmentId","equipmentLabel","gripType"
    )), f"master metadata mismatch {id_}")
    require(row["status"] in {"strong","review","unmatched"} and bool(row["reason"]), f"invalid status {id_}")
    clip = row["clipId"]
    require((clip is None) == (row["status"] == "unmatched"), f"candidate status inconsistent {id_}")
    require(all(c in catalog for c in row["relatedClipIds"]), f"related clip missing {id_}")
    if clip:
        require(clip in catalog, f"clip missing {id_}")
        require(row["clipName"] == catalog[clip]["name"], f"clip name mismatch {id_}")
        require(row["motionSource"] == f"motions/sets/{catalog[clip]['set']}.py", f"motion source mismatch {id_}")
        require((args.upstream / row["motionSource"]).is_file(), f"motion source missing {id_}")
        seen[clip].append(id_)
actual_collisions = {clip: ids for clip,ids in seen.items() if len(ids)>1}
listed_collisions = {r["clipId"]: r["exerciseIds"] for r in manifest["collisions"]}
require(actual_collisions == listed_collisions, "collision list out of sync")
for row in manifest["collisions"]:
    if row["allowedSharedAfterVisualQa"]:
        require(row["clipId"] == "steady-state-rowing-machine" and
                set(row["exerciseIds"]) == {"rowing_machine","hyrox_rowing"} and
                old_media["rowing_machine"] == old_media["hyrox_rowing"],
                "unexpected shared-clip policy")
    else:
        require(sum(r["status"]=="strong" for r in rows if r["clipId"]==row["clipId"]) <= 1,
                f"unresolved clip collision used as strong: {row['clipId']}")

files = {}
clip_index = {}
data_root = args.upstream / "data"
def safe_id(id_):
    require(isinstance(id_,str) and re.fullmatch(r"[A-Za-z0-9_-]+",id_), "unsafe asset identifier")
    return id_

def record(relative):
    path = data_root / relative
    require(path.is_file(), f"missing dependency: {relative}")
    if relative not in files:
        content = path.read_bytes()
        files[relative] = {"bytes":len(content),"sha256":digest(content)}
    return files[relative]

def spans(header, payload_len, relative):
    require(isinstance(header.get("layout"),dict), f"layout missing: {relative}")
    for section, pair in header["layout"].items():
        require(isinstance(pair,list) and len(pair)==2 and all(isinstance(n,int) and n>=0 for n in pair), f"layout malformed {relative}:{section}")
        offset,length=pair
        require(offset+length <= payload_len, f"layout range invalid {relative}:{section}")

def record_pair(folder, name):
    stem = folder + "/" + safe_id(name)
    for suffix in (".json",".bin"): record(stem+suffix)
    spans(read_json(data_root/(stem+".json")),files[stem+".bin"]["bytes"],stem)
    return [stem+".json",stem+".bin"]

for clip in sorted(seen):
    both={}
    for sex in ("male","female"):
        relative=f"clips/{safe_id(clip)}-{sex}.bin"
        record(relative)
        blob=(data_root/relative).read_bytes()
        require(blob[:4]==b"TTF1" and len(blob)>16, f"clip magic {relative}")
        offset=struct.unpack_from("<I",blob,4)[0]
        require(16<=offset<len(blob) and offset%16==0, f"clip header offset {relative}")
        header=json.loads(blob[8:offset])
        spans(header,len(blob)-offset,relative)
        require(header["fps"]==catalog[clip]["fps"],f"fps mismatch {relative}")
        require(len(header["counts"])==len(catalog[clip]["muscles"])+1,f"muscle count {relative}")
        every=[relative]+record_pair("rigs",header["rig"])
        require(files[f"rigs/{header['rig']}.bin"]["sha256"]==header["rigHash"], f"rig hash mismatch {relative}")
        skin=f"skins/{sex}.jpg"
        record(skin); every.append(skin)
        names=sorted(set(filter(None,[header.get("prop"),header.get("stationary"),
                      *(piece[0] for piece in header.get("pieces",[])),*header.get("rigid",[])])))
        for name in names: every += record_pair("equipment",name)
        for mistake in catalog[clip].get("mistakes",[]):
            require(mistake["id"] in header.get("guides",{}), f"missing mistake guide {relative}")
        both[sex]={"files":sorted(set(every)),"rig":header["rig"],
                   "prop":header.get("prop"),"stationary":header.get("stationary"),
                   "pieces":[piece[0] for piece in header.get("pieces",[])],
                   "rigid":header.get("rigid",[])}
    clip_index[clip]=both

# Actual final binary data and its equipment factory, not the earlier generic motion set,
# decide the load-mechanism distinction.
piece_source=(args.upstream/"tools/gym3d/pieces.mjs").read_text(encoding="utf-8")
by_id={r["exerciseId"]:r for r in rows}
for clip,piece in [
    ("machine-chest-press","iso-bench-press"),
    ("incline-machine-chest-press","iso-incline-press"),
    ("decline-machine-chest-press","iso-decline-press"),
]:
    require(all(f"gym-{piece}" in x["pieces"] for x in clip_index[clip].values()),f"expected final iso rig for {clip}")
    line=next((l for l in piece_source.splitlines() if f"'{piece}':" in l),"")
    require("plates:" in line and "'arm-left': [20]" in line and "'arm-right': [20]" in line,f"plates source {piece}")
for hold in ("chest_press","selectorized_incline_chest_press","selectorized_decline_chest_press"):
    require(by_id[hold]["status"]=="review",f"selectorized clip not held for {hold}")
require(by_id["plate_loaded_chest_press"]["clipId"]=="machine-chest-press","plate loaded chest mapping")
require(all("gym-pendulum-squat" in x["pieces"] for x in clip_index["pendulum-squat-v-squat"].values()),"pendulum actual final mesh")
require(by_id["pendulum_squat"]["status"]=="strong" and by_id["v_squat"]["status"]=="review","pendulum/V separation")
require(by_id["plate_loaded_standing_shoulder_press"]["clipId"] is None,"do not use seated press for standing")
require(by_id["back_extension"]["clipId"]=="machine-45-degree-back-extension","45-degree Roman chair required")

def package_stats(selected):
    all_paths=[]
    for row in selected:
        if row["clipId"]:
            paths=set(path for sex in clip_index[row["clipId"]].values() for path in sex["files"])
            all_paths.extend(paths)
    unique=set(all_paths)
    # Content hashes may be identical even when their filenames differ. Keep
    # paths for loader compatibility; a content-addressed storage can dedup both.
    hashes={files[path]["sha256"]:files[path]["bytes"] for path in unique}
    return {"uniqueClips":len({r["clipId"] for r in selected if r["clipId"]}),
            "fileReferences":len(all_paths),"uniquePaths":len(unique),
            "rawBytesRepeatedPerExercise":sum(files[path]["bytes"] for path in all_paths),
            "rawBytesUniquePaths":sum(files[path]["bytes"] for path in unique),
            "rawBytesUniqueContent":sum(hashes.values())}

licenses={}
for name in ("LICENSE","data/equipment/gym3d-LICENSE.txt","PROVENANCE.md","package-lock.json","node_modules/three/LICENSE"):
    path=args.upstream/name
    if path.is_file():
        b=path.read_bytes()
        licenses[name]={"bytes":len(b),"sha256":digest(b)}
    elif name!="node_modules/three/LICENSE":
        raise ValueError("missing mandatory upstream notice or provenance: "+name)
require("MIT" in (args.upstream/"LICENSE").read_text(encoding="utf-8"),"upstream MIT missing")
require("MIT" in (args.upstream/"data/equipment/gym3d-LICENSE.txt").read_text(encoding="utf-8"),"gym3d MIT missing")
output={
    "upstream":manifest["upstream"],"setkeepBase":manifest["setkeepBase"],
    "summary":manifest["summary"],"assetValidation":{"uniqueClipCount":len(clip_index),
       "maleFemaleHeaders":len(clip_index)*2,"uniqueFiles":len(files),"passed":True,
       "notVisualOrDeviceQa":True},
    "packages":{
       "strongCandidates":package_stats([r for r in rows if r["status"]=="strong"]),
       "allCandidateAndReviewClips":package_stats([r for r in rows if r["clipId"]]),
    },
    "licenses":licenses,"files":files,"clips":clip_index,
}
print(json.dumps(output,ensure_ascii=False,indent=2,sort_keys=True))
