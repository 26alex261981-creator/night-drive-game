import bpy, math
from mathutils import Vector
from math import sin, cos, pi

# Subaru Levorg VM4 2014 - Blender build for Nakhodka Road Race.
# Built from the current procedural Levorg script; validation is performed by CI.
# Reference proportions: 4690 x 1780 x 1490 mm; wheelbase 2650 mm.
# Coordinates: X width, Y length (front = -Y), Z up.
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
for d in list(bpy.data.materials): bpy.data.materials.remove(d)

def mat(n,c,metal=0,rough=.32):
 m=bpy.data.materials.new(n); m.diffuse_color=(*c,1); m.use_nodes=True
 p=m.node_tree.nodes.get('Principled BSDF'); p.inputs['Base Color'].default_value=(*c,1); p.inputs['Metallic'].default_value=metal; p.inputs['Roughness'].default_value=rough
 return m
blue=mat('Lapis deep navy metallic',(.012,.035,.12),.72,.22)
glass=mat('Dark tinted glass',(.018,.032,.048),.18,.18)
black=mat('Piano black trim',(.006,.009,.013),.18,.25)
rubber=mat('Tyre rubber',(.012,.014,.016),.02,.78)
rim=mat('Gunmetal alloy',(.24,.28,.33),.82,.22)
silver=mat('Bright metal',(.65,.69,.74),.85,.18)
red=mat('Tail lamp red',(.58,.012,.018),.28,.2)
white=mat('LED white',(.85,.94,1),.15,.16)
amber=mat('Indicator amber',(1,.19,.015),.15,.22)
dark=mat('Grille mesh',(.008,.012,.016),.12,.3)
plate=mat('Registration plate',(.86,.88,.84),.05,.4)
rubber_black=black

def assign(o,m): o.data.materials.append(m); return o
def mesh_obj(name,verts,faces,material,smooth=False):
 me=bpy.data.meshes.new(name+' mesh'); me.from_pydata(verts,[],faces); me.materials.append(material); me.update()
 ob=bpy.data.objects.new(name,me); bpy.context.collection.objects.link(ob)
 if smooth:
  for p in me.polygons:p.use_smooth=True
 return ob
def cube(n,loc,scale,m,bev=.025):
 bpy.ops.mesh.primitive_cube_add(size=1,location=loc); o=bpy.context.object; o.name=n; o.dimensions=scale
 bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
 if bev:
  b=o.modifiers.new('Stamped edge radii','BEVEL'); b.width=bev; b.segments=3
  o.modifiers.new('Weighted normals','WEIGHTED_NORMAL')
 return assign(o,m)
def uv(n,loc,scale,m):
 bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=16,location=loc); o=bpy.context.object; o.name=n; o.scale=scale
 bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); bpy.ops.object.shade_smooth(); return assign(o,m)
def cyl(n,loc,r,depth,m,rot=(0,pi/2,0),v=64):
 bpy.ops.mesh.primitive_cylinder_add(vertices=v,radius=r,depth=depth,location=loc,rotation=rot); o=bpy.context.object; o.name=n
 bpy.ops.object.shade_smooth(); return assign(o,m)
def curve(n,pts,bevel,m):
 cu=bpy.data.curves.new(n,'CURVE'); cu.dimensions='3D'; cu.bevel_depth=bevel; cu.bevel_resolution=3
 sp=cu.splines.new('POLY'); sp.points.add(len(pts)-1)
 for p,co in zip(sp.points,pts):p.co=(*co,1)
 ob=bpy.data.objects.new(n,cu); bpy.context.collection.objects.link(ob); cu.materials.append(m); return ob

# Main shell: a shaped station loft, with shoulder, haunches and tapered bumpers.
# Each section stores y, half-width at sill, half-width at belt, lower/upper heights.
stations=[
(-2.345,.70,.77,.39,.83),(-2.28,.79,.84,.37,.91),(-2.12,.84,.89,.36,.98),
(-1.82,.87,.90,.35,1.00),(-1.72,.88,.90,.34,1.01),(-1.60,.88,.90,.34,1.01),(-1.48,.88,.90,.34,1.01),(-1.32,.88,.90,.34,1.01),(-1.16,.88,.90,.34,1.01),(-1.04,.88,.90,.34,1.01),(-.70,.89,.90,.34,1.00),
(.35,.89,.90,.34,1.00),(.91,.88,.90,.35,1.01),(1.05,.88,.90,.35,1.01),(1.18,.88,.90,.35,1.01),(1.33,.88,.90,.35,1.01),(1.48,.88,.90,.35,1.01),(1.62,.87,.89,.36,1.00),(1.78,.86,.89,.36,1.00),
(2.12,.82,.86,.38,.96),(2.30,.73,.78,.41,.88),(2.345,.62,.68,.43,.78)]
verts=[]; faces=[]; N=12
for y,wb,wt,z0,zt in stations:
 # cross section around the body, rounded shoulders and undercut rocker
 side_z=z0+.20
 for wy in (-1.32,1.33):
  dy=abs(y-wy)
  if dy < .405:
   side_z=.337+math.sqrt(max(0,.405*.405-dy*dy))+.025
 ring=[(0,z0),(.58,z0),(.82,z0+.06),(wb,side_z),(wt,zt-.10),(wt-.07,zt),(0,zt+.015),
       (-(wt-.07),zt),(-wt,zt-.10),(-wb,z0+.20),(-.82,z0+.06),(-.58,z0)]
 for x,z in ring: verts.append((x,y,z))
for i in range(len(stations)-1):
 for j in range(N): a=i*N+j; b=i*N+(j+1)%N; faces.append((a,b,b+N,a+N))
faces += [tuple(range(N-1,-1,-1)),tuple((len(stations)-1)*N+j for j in range(N))]
shell=mesh_obj('Continuous Levorg stamped body',verts,faces,blue,True)
sub=shell.modifiers.new('Panel edge smoothing','SUBSURF'); sub.levels=1
shell.modifiers.new('Body normals','WEIGHTED_NORMAL')

# Sculpted hood, front fenders and hood scoop.
for s in (-1,1):
 curve('Hood power crease',[(s*.28,-2.20,.91),(s*.34,-1.90,.99),(s*.48,-1.52,1.015),(s*.59,-1.20,1.005)],.012,blue)
# Functional-looking central turbo intercooler scoop, characteristic VM4 detail.
cube('Hood scoop raised base',(0,-1.83,1.015),(.78,.62,.11),blue,.11)
cube('Hood scoop dark opening',(0,-1.82,1.078),(.53,.38,.018),black,.065)
cube('Scoop inner shadow',(0,-1.83,1.089),(.40,.24,.012),dark,.045)
for s in (-1,1):
 cube('Scoop side lip',(s*.29,-1.83,1.105),(.035,.38,.025),blue,.012)

# Greenhouse: long, gently tapered wagon roof, windshield and rear glass.
# Side windows are real polygon panes separated by black pillars.
roof_verts=[(-.77,-1.28,1.00),(.77,-1.28,1.00),(-.70,-.48,1.48),(.70,-.48,1.48),
            (-.70,.94,1.47),(.70,.94,1.47),(-.78,1.72,.99),(.78,1.72,.99)]
roof_faces=[(0,1,3,2),(2,3,5,4),(4,5,7,6)]
mesh_obj('Dark glass greenhouse',roof_verts,roof_faces,glass)
# Roof skin as gently crowned surface
roof=mesh_obj('Body colour roof panel',[(-.72,-.43,1.49),(0,-.43,1.525),(.72,-.43,1.49),
 (-.73,.98,1.485),(0,.98,1.515),(.73,.98,1.485)],[(0,1,4,3),(1,2,5,4)],blue,True)
# Windshield front and rear screen
mesh_obj('Raked front windshield',[(-.76,-1.29,1.005),(.76,-1.29,1.005),(.70,-.49,1.485),(-.70,-.49,1.485)],[(0,1,2,3)],glass)
mesh_obj('Sloping rear hatch glass',[(-.70,.96,1.48),(.70,.96,1.48),(.78,1.73,1.00),(-.78,1.73,1.00)],[(0,1,2,3)],glass)
# Side glazing panels, front quarter / front door / rear door / cargo window.
for s in (-1,1):
 x=s*.795
 side_panels=[
  [(-1.20,1.02),(-.55,1.43),(-.43,1.43),(-.43,1.02)],
  [(-.36,1.43),(.38,1.43),(.38,1.02),(-.36,1.02)],
  [(.48,1.42,),(1.02,1.39),(1.02,1.02),(.48,1.02)],
  [(1.12,1.37),(1.66,1.04),(1.66,1.00),(1.12,1.02)]]
 for k,p in enumerate(side_panels):
  vv=[(x,y,z) for y,z in p]
  mesh_obj('Side window pane '+str(k),vv,[(0,1,2,3)],glass)
 # Pillars as narrow painted/black uprights on side plane
 for y,z,h in [(-.48,1.23,.46),(.42,1.23,.43),(1.08,1.20,.39)]:
  cube('Black window pillar',(s*.805,y,z),(.035,.065,h),black,.014)
 # chrome lower window belt and upper surround
 curve('Window lower chrome',[(s*.81,-1.19,1.005),(s*.82,-.4,1.015),(s*.82,.5,1.015),(s*.81,1.62,1.00)],.012,silver)
 # body side character crease and rocker
 curve('Shoulder character line',[(s*.89,-1.58,.89),(s*.91,-.75,.91),(s*.91,.55,.91),(s*.87,1.72,.88)],.014,blue)
 cube('Sport side skirt',(s*.89,.12,.34),(.10,2.65,.10),black,.035)
 # door handles
 for y in (-.46,.88):
  cube('Body colour door handle',(s*.914,y,.91),(.035,.17,.045),blue,.018)
 # mirror stem and aerodynamic mirror with indicator
 cube('Mirror mount',(s*.91,-1.00,1.04),(.13,.18,.09),black,.025)
 uv('Side mirror housing',(s*1.00,-1.02,1.10),(.16,.23,.12),blue)
 cube('Mirror indicator',(s*1.145,-1.03,1.105),(.012,.13,.025),white,.01)

# Front fascia: hexagonal Subaru grille, chrome surround, headlamps with internal elements.
def front_poly(name,coords,material,y=-2.352):
 vv=[(x,y,z) for x,z in coords]; return mesh_obj(name,vv,[tuple(range(len(vv)))],material)
# grille surround trapezoid / hex
grille=[(-.57,.82),(-.47,.96),(.47,.96),(.57,.82),(.48,.57),(-.48,.57)]
front_poly('Chrome hex grille surround',grille,silver,-2.36)
front_poly('Hexagonal black grille insert',[(x*.91,.76+(z-.76)*.91) for x,z in grille],dark,-2.375)
# grille horizontal bars and fine mesh
for z in (.64,.70,.76,.82,.88):
 cube('Grille horizontal slat',(0,-2.389,z),(.86,.018,.012),silver,.005)
uv('Subaru oval badge',(0,-2.405,.785),(.13,.025,.082),silver)
# Six star field approximated as tiny bright dots
for i in range(6):
 a=2*pi*i/6
 uv('Subaru star',(cos(a)*.045,-2.432,.785+sin(a)*.026),(.012,.008,.012),white)
# swept hawk-eye headlamp lenses, black bezels, projector and DRL
for s in (-1,1):
 pts=[(s*.57,.88),(s*.76,.94),(s*1.29,.88),(s*1.20,.70),(s*.77,.67),(s*.59,.74)]
 front_poly('Hawk eye headlamp lens',pts,glass,-2.34)
 # inner chrome outline and projector lenses
 curve('Headlamp LED signature',[(s*.68,-2.365,.84),(s*.83,-2.37,.89),(s*1.19,-2.365,.84)],.018,white)
 uv('Projector lens',(s*.91,-2.375,.79),(.085,.025,.065),silver)
 uv('Projector centre',(s*.91,-2.399,.79),(.038,.012,.04),white)
 uv('Turn signal',(s*1.15,-2.37,.75),(.055,.018,.028),amber)
# Lower bumper: central intake and separate fog/DRL housings
front_poly('Lower central air intake',[(-.80,.49),(-.68,.35),(.68,.35),(.80,.49),(.67,.56),(-.67,.56)],black,-2.36)
for s in (-1,1):
 front_poly('Fog lamp black bezel',[(s*.94,.55),(s*1.27,.55),(s*1.30,.40),(s*.97,.39)],black,-2.365)
 cube('Lower LED DRL',(s*1.11,-2.39,.475),(.20,.018,.025),white,.01)
 cube('Front bumper corner sculpt',(s*1.34,-2.28,.58),(.08,.17,.35),blue,.035)
cube('Front splitter',(0,-2.36,.32),(2.52,.18,.055),black,.025)
# Headlight washers
for s in (-1,1): cube('Headlamp washer cap',(s*1.34,-2.30,.88),(.10,.025,.035),blue,.015)

# Rear hatch, wraparound lamps, spoiler and bumper.
cube('Rear hatch centre panel',(0,2.30,.79),(1.46,.055,.44),blue,.10)
mesh_obj('Rear glass',[(-.74,1.77,1.00),(.74,1.77,1.00),(.68,2.18,1.02),(-.68,2.18,1.02)],[(0,1,2,3)],glass)
for s in (-1,1):
 # distinctive red C-shaped rear combination lamps
 uv('Rear lamp outer',(s*.78,2.345,.88),(.24,.075,.19),red)
 uv('Rear lamp clear segment',(s*.82,2.405,.82),(.12,.025,.055),white)
 cube('Rear lamp red blade',(s*.88,2.405,.94),(.22,.018,.045),red,.02)
 # dual exhaust tips
 cyl('Exhaust polished tip',(s*.78,2.36,.31),.085,.16,silver)
 cyl('Exhaust dark bore',(s*.78,2.45,.31),.057,.012,black)
# roof spoiler with brake light
for s in (-1,1): cube('Spoiler mounting pedestal',(s*.57,1.63,1.48),(.10,.16,.22),black,.035)
cube('Rear roof spoiler',(0,1.79,1.61),(1.72,.34,.12),blue,.07)
cube('High mount brake lamp',(0,1.965,1.57),(.75,.018,.025),red,.01)
# rear wiper and hatch handle
cube('Rear wiper arm',(0,2.405,1.02),(.52,.025,.025),black,.01)
uv('Rear Subaru badge',(0,2.405,.82),(.12,.02,.075),silver)
# rear bumper and diffuser
cube('Rear bumper valance',(0,2.30,.46),(2.15,.14,.23),blue,.07)
cube('Rear diffuser',(0,2.37,.32),(1.52,.12,.12),black,.035)
cube('Rear registration plate',(0,2.415,.64),(.62,.025,.13),plate,.012)

# Wheels: 225/45R18 proportions, five twin-spoke style alloys.
for s in (-1,1):
 for y in (-1.32,1.33):
  x=s*.82; z=.337
  cyl('225 45 R18 tyre',(x,y,z),.337,.245,rubber)
  cyl('Alloy rim face',(x+s*.132,y,z),.268,.035,rim)
  cyl('Brake disc',(x-s*.025,y,z),.218,.018,silver)
  cyl('Centre hub',(x+s*.164,y,z),.068,.035,silver)
  for k in range(10):
   a=2*pi*k/10
   # paired narrow spokes on wheel plane
   for off in (-.025,.025):
    yy=y+cos(a)*.16+off*sin(a); zz=z+sin(a)*.16-off*cos(a)
    sp=cube('Twin spoke alloy',(x+s*.171,yy,zz),(.022,.205,.028),silver,.009)
    sp.rotation_euler[0]=a
  # visible dark wheel barrel and lug nuts
  for k in range(5):
   a=2*pi*k/5
   uv('Wheel lug',(x+s*.184,y+cos(a)*.09,z+sin(a)*.09),(.012,.012,.012),black)
  # wheel arch lip follows tyre arc
  pts=[]
  for k in range(25):
   a=pi*k/24
   pts.append((s*.91,y+.405*cos(a),z+.405*sin(a)))
  curve('Wheel arch protective lip',pts,.024,black)

# Roof rails, shark-fin antenna, side marker and model-specific badges.
for s in (-1,1):
 curve('Silver roof rail',[(s*.65,-.30,1.505),(s*.66,.20,1.515),(s*.65,1.12,1.505)],.018,silver)
uv('Shark fin antenna',(0,1.53,1.53),(.075,.13,.09),black)
for s in (-1,1):
 uv('Front fender side repeater',(s*.91,-1.62,.80),(.025,.07,.025),amber)
# Front plate, correct Cyrillic visual string as geometric text
cube('Front number plate',(0,-2.405,.43),(.62,.025,.13),plate,.01)
def text_obj(txt,loc,rot,size,material=black):
 cu=bpy.data.curves.new('Registration lettering','FONT'); cu.body=txt; cu.size=size; cu.extrude=.0008
 ob=bpy.data.objects.new('Registration '+txt,cu); bpy.context.collection.objects.link(ob); ob.location=loc; ob.rotation_euler=rot; cu.materials.append(material)
text_obj('Р490ОК 125',(-.265,-2.423,.405),(pi/2,0,0),.064)

# Undertray, realistic studio presentation and camera views.
cube('Underbody',(0,0,.245),(1.55,3.95,.16),black,.04)
floor=mat('Studio floor',(.055,.065,.08),.12,.48)
cube('Studio floor',(0,0,-.05),(200,200,.1),floor,0)
bpy.ops.object.camera_add(location=(6.8,-8.0,4.0)); cam=bpy.context.object
cam.rotation_euler=(Vector((0,0,.82))-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO'; cam.data.ortho_scale=7.1; bpy.context.scene.camera=cam
def area(loc,power,size):
 bpy.ops.object.light_add(type='AREA',location=loc); o=bpy.context.object; o.data.energy=power; o.data.shape='DISK'; o.data.size=size
 o.rotation_euler=(Vector((0,0,.7))-o.location).to_track_quat('-Z','Y').to_euler()
area((1,-4,7),1600,5); area((-5,-1,4),1100,4); area((2,5,5),1400,3)
scene=bpy.context.scene; scene.render.engine='BLENDER_WORKBENCH'
scene.display.shading.light='STUDIO'; scene.display.shading.color_type='MATERIAL'
scene.display.shading.show_shadows=True; scene.display.shading.show_cavity=True
scene.render.resolution_x=1600; scene.render.resolution_y=1000; scene.render.resolution_percentage=100
scene.world.color=(.16,.16,.16); scene.view_settings.view_transform='AgX'
# export all vehicle geometry, excluding studio floor, camera and lights
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.context.scene.objects:
 if o.name!='Studio floor' and o.type not in ('LIGHT','CAMERA'): o.select_set(True)
bpy.context.view_layer.objects.active=shell
bpy.ops.wm.save_as_mainfile(filepath='/tmp/Levorg_VM4_Blender_Prototype.blend')
bpy.ops.export_scene.gltf(filepath='/tmp/Levorg_VM4_Prototype.glb',export_format='GLB',use_selection=True)
# Compatibility copy requested by the original modeling brief.
import shutil
shutil.copyfile('/tmp/Levorg_VM4_Prototype.glb','/tmp/car_model.glb')
scene.render.filepath='/tmp/Levorg_VM4_preview.png'
bpy.ops.render.render(write_still=True)
