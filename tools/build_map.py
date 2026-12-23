"""Build RideProbe's offline vector data from an OSM PBF using osmium 4.
Data © OpenStreetMap contributors, ODbL 1.0, https://www.openstreetmap.org/copyright
Usage: python tools/build_map.py shandong.osm.pbf
"""
import math
import struct
import sys
from collections import defaultdict, Counter
from pathlib import Path
import osmium

REGION = (119.40, 35.45, 121.15, 37.15)
SCALE = 1 << 26
groups = defaultdict(list)
counts = Counter()


def project(lon, lat):
    return (round((lon + 180) * SCALE / 360),
            round((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) * SCALE / 2))


def inside(lon, lat):
    west, south, east, north = REGION
    return west <= lon <= east and south <= lat <= north


def add(kind, zoom, pts, name=''):
    if not pts:
        return
    x, y = pts[len(pts)//2]
    label = name.encode('utf8') if len(name) <= 24 else b''
    groups[kind, zoom, x//8192, y//8192].append((pts, label))
    counts[kind] += 1


class Roads(osmium.SimpleHandler):
    def node(self, n):
        if not n.tags or 'place' not in n.tags or not inside(n.location.lon, n.location.lat):
            return
        z = {'city':6, 'town':9, 'suburb':10, 'district':9, 'village':13, 'neighbourhood':14}.get(n.tags['place'])
        name = n.tags.get('name:zh') or n.tags.get('name')
        if name and z:
            add(10, z, [project(n.location.lon,n.location.lat)], name)

    def way(self, w):
        t = w.tags
        if not t or len(w.nodes)<2:
            return
        road = t.get('highway','').split('_link')[0]
        natural = t.get('natural')
        if road in ('motorway','trunk'): kind,z = 9,6
        elif road in ('primary','secondary'): kind,z = 8,9
        elif road in ('tertiary','unclassified'): kind,z = 7,11
        elif road in ('residential','living_street','pedestrian'): kind,z = 6,13
        elif road in ('cycleway','path','footway','track','service','steps'): kind,z = 5,14
        elif natural=='coastline': kind,z = 4,6
        elif t.get('waterway') in ('river','stream','canal'): kind,z = 3,10
        elif natural=='water' or t.get('landuse')=='reservoir': kind,z = 2,10
        elif natural in ('wood','scrub') or t.get('landuse') in ('forest','grass') or t.get('leisure')=='park': kind,z = 1,11
        else: return
        if not any(n.location.valid() and inside(n.lon,n.lat) for n in w.nodes):
            return
        pts=[]
        for n in w.nodes:
            if not n.location.valid(): return
            p=project(n.lon,n.lat)
            if not pts or pts[-1]!=p: pts.append(p)
        if len(pts)<2: return
        if kind in (1,2) and pts[0]!=pts[-1]: return
        label=(t.get('name:zh') or t.get('name') or '') if kind>=6 else ''
        add(kind,z,pts,label)


Roads().apply_file(sys.argv[1], locations=True, idx='flex_mem')
target=Path('entry/src/main/resources/rawfile/qingdao.rpmdata')
target.parent.mkdir(exist_ok=True,parents=True)
with target.open('wb') as f:
    f.write(b'RPM1')
    for (kind,z,_,_), paths in sorted(groups.items()):
        xs,ys=zip(*(p for pts,_ in paths for p in pts))
        x,y=min(xs),min(ys)
        wide=max(max(xs)-x,max(ys)-y)>65535
        payload=bytearray()
        for pts,label in paths:
            payload.extend(struct.pack('<HB',len(pts),len(label)))
            payload.extend(label)
            for a,b in pts:
                payload.extend(struct.pack('<II' if wide else '<HH',a-x,b-y))
        f.write(struct.pack('<BBHIIIII',kind,z,int(wide),x,y,max(xs),max(ys),len(payload)))
        f.write(payload)
print(target, target.stat().st_size, counts)
