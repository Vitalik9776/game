import bpy as b, math as m, os
if not b.app.background: raise RuntimeError("Spusťte z příkazové řádky v režimu --background.")
os.makedirs("Candy/models",exist_ok=True)
from mathutils import Vector
b.ops.wm.read_factory_settings(use_empty=True)
M={}
for k,h in zip('rtwynsdgcpbh','FF5047 13D5CB FFF7E4 FFC52C 2D305C A95935 21203C 59CF76 65CAFF FFA388 4078A2 626687'.split()):
 a=b.data.materials.new(k);a.diffuse_color=[(int(h[i:i+2],16)/255)**2.2 for i in (0,2,4)]+[1];M[k]=a
def obj(c,p,d,r=0,kind='box'):
 if kind=='box': b.ops.mesh.primitive_cube_add(size=1)
 elif kind=='ball':b.ops.mesh.primitive_uv_sphere_add(segments=16,ring_count=10,radius=.5)
 else:b.ops.mesh.primitive_cylinder_add(vertices=16,radius=.5,depth=1)
 o=b.context.object;o.location=p;o.dimensions=d;o.data.materials.append(M[c])
 if r:
  b.ops.object.transform_apply(location=False,rotation=False,scale=True)
  a=o.modifiers.new('Hrany','BEVEL');a.width=r;a.segments=2
 return o
def ball(c,p,d):return obj(c,p,d,0,'ball')
def rod(c,a,z,w):
 v=Vector(z)-Vector(a);o=obj(c,Vector(a)+v/2,(w,w,v.length),0,'cyl');o.rotation_euler=v.to_track_quat('Z','Y').to_euler();return o
def save(n):
 b.ops.object.select_all(action='SELECT')
 for o in list(b.context.selected_objects):
  b.context.view_layer.objects.active=o
  for a in list(o.modifiers):b.ops.object.modifier_apply(modifier=a.name)
 b.ops.object.join();o=b.context.object;o.name=n;b.ops.object.transform_apply(location=True,rotation=True,scale=True)
 b.ops.export_scene.gltf(filepath=os.path.abspath('Candy/models/'+n+'.glb'),export_yup=True)
 b.ops.object.delete()
for c,n in zip('rtybpg',['Koral','Meta','Citron','Ocean','Broskev','Limetka']):
 for y in [-.5,.5]:
  for w,d,k in [(.11,.26,'d'),(.12,.16,'h'),(.13,.09,c)]:rod(k,(-w/2,y,.13),(w/2,y,.13),d)
 obj(c,(0,0,.165),(.21,.91,.095),.037);obj('n',(0,0,.217),(.17,.8,.018),.008)
 obj(c,(0,-.485,.275),(.15,.23,.055),.02);obj('r',(0,-.603,.276),(.1,.02,.034))
 rod(c,(0,.51,.14),(0,.39,1.21),.075);rod('d',(-.34,.39,1.21),(.34,.39,1.21),.047)
 for x in [-.28,.28]:obj(c,(x,.39,1.21),(.14,.065,.065),.025)
 obj('n',(0,.39,1.2),(.14,.11,.09),.02);obj('w',(0,.45,1.2),(.09,.02,.05));save(n)
for s in [-1,1]:
 y=.16*s
 obj('w',(s*.065,y,.29),(.157,.31,.14),.055);obj('n',(s*.065,y,.24),(.16,.315,.045),.018)
 knee=(s*.108,y+.075,.635)
 rod('n',(s*.065,y-.045,.33),knee,.154);ball('n',knee,(.18,.18,.18));rod('n',knee,(s*.094,-.095,.94),.19)
 elbow=(s*.313,.062,1.105)
 rod('t',(s*.174,-.046,1.34),elbow,.155);ball('t',elbow,(.16,)*3);rod('t',elbow,(s*.28,.335,1.2),.135);ball('s',(s*.28,.39,1.21),(.13,)*3)
obj('t',(0,-.062,1.145),(.456,.35,.535),.105);ball('t',(0,-.126,1.396),(.54,.44,.21))
ball('s',(0,.024,1.623),(.445,.44,.46));ball('d',(0,-.048,1.626),(.487,.39,.39))
for s in [-1,1]:
 ball('d',(s*.094,.221,1.607),(.044,.045,.068));ball('w',(s*.094,.241,1.616),(.015,)*3)
 ball('s',(s*.222,.033,1.585),(.079,.074,.11))
ball('r',(0,.002,1.775),(.569,.586,.415));ball('w',(0,.002,1.775),(.084,.595,.422))
obj('r',(0,.241,1.699),(.44,.19,.038),.018)
obj('y',(0,-.308,1.194),(.37,.218,.44),.072);obj('y',(0,-.421,1.142),(.295,.087,.213),.038)
obj('n',(0,-.467,1.202),(.255,.012,.017));obj('w',(0,-.47,1.12),(.119,.012,.042))
for x in [-.16,.16]:obj('y',(x,-.106,1.306),(.057,.428,.21),.026)
save('Jezdec')
for c,n in zip('ryt',['Auto','Taxi','Mini']):
 obj(c,(0,0,.548),(1.72,3.55,.76),.18);obj('b',(0,-.16,1.029),(1.53,2.18,.82),.24);obj(c,(0,-.16,1.414),(1.384,1.86,.119),.053)
 for x in [-.8,.8]:
  for y in [-1.12,1.12]:
   rod('d',(x-.124,y,.318),(x+.124,y,.318),.636);rod('w',(x-.132,y,.318),(x+.132,y,.318),.34)
  for s in [-1,1]:obj('w' if s>0 else 'r',(x*.68,1.772*s,.642),(.441,.035,.176),.015)
 obj('w',(0,-1.784,.45),(.4,.02,.136));save(n)
obj('r',(0,0,.055),(.68,.68,.11),.045)
for i in range(4):
 b.ops.mesh.primitive_cone_add(vertices=12,radius1=.3-.06*i,radius2=.24-.06*i,depth=.224,location=(0,0,.218+.224*i));b.context.object.data.materials.append(M['rwrr'[i]])
save('Kuzel')
for x in [-.65,.65]:obj('n',(x,0,.47),(.11,.125,.94));obj('n',(x,0,.065),(.29,.55,.13),.04)
obj('w',(0,0,.721),(1.89,.172,.475),.04)
for x in [-.69,-.23,.23,.69]:obj('r',(x,0,.721),(.223,.18,.436)).rotation_euler.y=.39
save('Zataras')
rod('y',(0,-.064,0),(0,.064,0),.67);rod('w',(0,-.072,0),(0,.072,0),.516);rod('y',(0,-.078,0),(0,.078,0),.446);obj('w',(0,0,0),(.19,.168,.19)).rotation_euler.y=.785;save('Mince')
obj('t',(0,0,0),(.55,.38,.794),.08);obj('w',(0,0,.421),(.234,.177,.09),.02)
for z in [-.212,0,.212]:obj('w',(0,0,z),(.39,.396,.137),.026)
save('Baterie')
rod('s',(0,0,0),(.28,0,4.35),.311)
for i in range(9):
 a=i*2.399
 o=ball('gtg'[i%3],(.28+.754*m.cos(a),.754*m.sin(a),4.36+i%3*.17),(2.436,.77,.344));o.rotation_euler=(0,.35-i%3*.31,a)
save('Palma')
for c,n in zip('ptcy',['Hotel','Kavarna','Byty','Dum']):
 obj(c,(0,0,4),(6,6,8),.22)
 for z in [1.4,4,6.6]:
  for x in [-1.9,0,1.9]:
   obj('w',(x,-3,z),(1.61,.17,1.937),.06);obj('b',(x,-3.1,z),(1.386,.088,1.728));obj('c',(x,-3.15,z+.5),(1.38,.025,.13))
  obj('w',(0,-.077,z+1.23),(6.16,6.44,.191),.073)
 for i in range(12):obj('wr'[i%2],(-2.75+i*.5,-3.432,2.45),(.5,1.03,.181),.037).rotation_euler.x=.27
 save(n)
obj('h',(0,0,-.1),(9,12,.2))
for x in [-1.5,1.5]:
 for y in [-4,0,4]:obj('w',(x,y,.004),(.115,1.992,.008))
for x in [-5.5,5.5]:obj('w',(x,0,0),(2,12,.248),.053)
save('Silnice')
