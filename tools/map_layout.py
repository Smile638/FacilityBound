W,H=100,72
g=[['.']*W for _ in range(H)]
def put(x,y,c):
    if 0<=x<W and 0<=y<H: g[y][x]=c
def rect_fill(x0,y0,x1,y1,c):
    for y in range(y0,y1+1):
        for x in range(x0,x1+1): put(x,y,c)
def box(x0,y0,x1,y1,floor=','):
    rect_fill(x0,y0,x1,y1,'#'); rect_fill(x0+1,y0+1,x1-1,y1-1,floor)
def hline(x0,x1,y,c='#'):
    for x in range(x0,x1+1): put(x,y,c)
def vline(x,y0,y1,c='#'):
    for y in range(y0,y1+1): put(x,y,c)
# perimeter
hline(0,W-1,0); hline(0,W-1,H-1); vline(0,0,H-1); vline(W-1,0,H-1)
# ---- North terminal y0..20
box(10,0,89,20)
hline(10,89,11)            # rooms/concourse divider
for x in (25,40,59,74): vline(x,0,11)
# doorways from concourse into rooms
for x in (17,18): put(x,11,'K')      # security stash (keycard)
for x in (32,33): put(x,11,',')
for x in (49,50): put(x,11,',')      # exit hall
for x in (66,67): put(x,11,'B')      # gate lounge boarded
for x in (81,82): put(x,11,',')      # maintenance
for y in (5,6): put(40,y,'K')        # baggage<->exit hall keycard shortcut
for y in (5,6): put(59,y,',')
# N exit in perimeter
for x in (49,50): put(x,0,'N')
# benches in concourse
for bx in range(14,82,8):
    hline(bx,bx+3,15,'c')
# south wall openings of N terminal
for x in (20,21,49,50,51,79,80): put(x,20,',')
for x in (34,35): put(x,20,'B')
for x in (64,65): put(x,20,'K')
# ---- South terminal y51..71 (mirror)
for y in range(0,21):
    for x in range(10,90):
        c=g[y][x]
        if c=='N': c='S'
        g[H-1-y][x]=c
# ---- West hangar
box(1,26,20,45)
for y in range(33,39): put(20,y,'.')
for x in (8,9): put(x,26,'B')
for x in (12,13): put(x,45,',')
rect_fill(4,29,6,31,'x'); rect_fill(14,29,16,30,'x'); rect_fill(4,40,7,42,'x')
rect_fill(10,35,14,36,'c'); rect_fill(15,40,17,42,'c'); rect_fill(3,34,4,37,'c')
# ---- East hangar (mirror x)
for y in range(26,46):
    for x in range(1,21):
        g[y][W-1-x]=g[y][x]
# ---- tarmac planes: fuselage 'P', wings 'w'
def plane(cx,cy,length):
    hline(cx-length//2,cx+length//2,cy,'P'); hline(cx-length//2,cx+length//2,cy+1,'P')
    for y in range(cy-6,cy+8):
        for x in range(cx-2,cx+3):
            if g[y][x]!='P': put(x,y,'w')
    for y in range(cy-2,cy+4):
        for x in range(cx+length//2-3,cx+length//2):
            if g[y][x]!='P': put(x,y,'w')
plane(42,29,22)
plane(60,43,20)
# control tower (stash, keycard door) x 64..72 y 24..32
box(66,23,74,31)
for y in (27,28): put(66,y,'K')
for x in (70,): put(x,31,'B')
# fuel depot small building
box(26,38,34,46)
for x in (30,31): put(x,38,',')
for y in (41,42): put(34,y,'B')
# baggage carts / barriers
for (x,y) in [(24,24),(55,24),(78,48),(22,48),(52,35),(37,36),(50,49)]:
    rect_fill(x,y,x+2,y,'c')
for (x,y,l) in [(12,23,6),(84,49,6)]:
    hline(x,x+l,y,'#')
# ---- objectives
for (x,y) in [(86,3),(3,43),(96,28)]: put(x,y,'b')          # breakers
for (x,y) in [(84,9),(36,9),(70,29),(30,44),(30,66),(62,66),(88,40)]: put(x,y,'k')  # keycard spots
for (x,y) in [(28,2),(63,3),(16,28),(84,32),(22,62),(70,59),(45,47),(68,25),(86,69)]: put(x,y,'p')  # panels
for (x,y) in [(5,60),(94,60),(46,66),(5,10)]: put(x,y,'V')  # survivor spawns
for (x,y) in [(50,22),(50,49),(30,25),(75,47)]: put(x,y,'H')  # hunter spawns
out='\n'.join(''.join(r) for r in g)
print(out)
open('map.txt','w').write(out)
