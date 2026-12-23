"""OSM contributors, ODbL. Build from the same Shandong PBF as build_map.py."""
import osmium, sys, struct, math
from pathlib import Path
weights={'primary':1.6,'secondary':1.3,'tertiary':1.1,'residential':1,'unclassified':1.15,'living_street':1,'cycleway':1,'service':1.35,'path':1.5}
nodes={}
coords=[]
edges=[]
places=set()
def inside(p):
    return p.valid() and 35.45<p.lat<37.15 and 119.4<p.lon<121.15
def poi(t,p):
    name=t.get('name:zh') or t.get('name')
    if name and len(name)<=40 and inside(p) and any(k in t for k in ['place','tourism','amenity','leisure','railway','shop','building','office']):
        places.add((name.replace('\t',' ').replace('\n',' '),round(p.lat,6),round(p.lon,6)))
class Graph(osmium.SimpleHandler):
    def node(self,n):
        if n.tags: poi(n.tags,n.location)
    def way(self,w):
        t=w.tags
        if len(w.nodes)<2 or not t:return
        poi(t,w.nodes[len(w.nodes)//2].location)
        h=t.get('highway','').split('_link')[0]
        if h not in weights or t.get('bicycle') in ('no','private') or t.get('motorroad')=='yes':return
        if t.get('access') in ('no','private','customers') and t.get('bicycle') not in ('yes','designated'):return
        if h=='path' and t.get('bicycle') not in ('yes','designated'):return
        one=t.get('oneway:bicycle',t.get('oneway','yes' if t.get('junction')=='roundabout' else 'no'))
        prev=None
        for n in w.nodes:
            if not inside(n.location):prev=None;continue
            if n.ref not in nodes:
                nodes[n.ref]=len(coords)
                coords.append((round(n.lat*1e6),round(n.lon*1e6)))
                edges.append([])
            i=nodes[n.ref]
            if prev!=None and prev!=i:
                a,b=coords[prev];c,d=coords[i]
                cost=max(1,round(math.hypot((a-c)*.1112,(b-d)*.09)*weights[h]*10))
                if one!='-1':edges[prev].append((i,cost))
                if one not in ('yes','true','1'):edges[i].append((prev,cost))
            prev=i
Graph().apply_file(sys.argv[1],locations=True)
root=Path('entry/src/main/resources/rawfile')
with (root/'roads.bin').open('wb') as f:
    f.write(struct.pack('<I',len(coords)))
    offset=0
    for (a,b),row in zip(coords,edges):
        f.write(struct.pack('<iiI',a,b,offset))
        offset+=len(row)
    f.write(struct.pack('<iiI',0,0,offset))
    for row in edges:
        for edge in row:f.write(struct.pack('<II',*edge))
(root/'places.tsv').write_text('\n'.join('%s\t%s\t%s'%p for p in sorted(places)),encoding='utf8')
print(len(coords),offset,len(places))
