import bpy, math
from mathutils import Vector
from math import sin, cos, pi

# Nakhodka Road Race - Subaru Levorg VM4 2014 visual prototype
# Units: metres. Blender coordinates: X width, Y length (front is -Y), Z up.
bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
for d in bpy.data.materials: bpy.data.materials.remove(d)

def mat(name, color, metallic=0.0, rough=0.35):
    m=bpy.data.materials.new(name); m.diffuse_color=(*color,1); m.use_nodes=True
    bs=m.node_tree.nodes.get('Principled BSDF'); bs.inputs['Base Color'].default_value=(*color,1)
    bs.inputs['Metallic'].default_value=metallic; bs.inputs['Roughness'].default_value=rough
    return m
blue=mat('Deep navy metallic', (0.012,0.035,0.105), .78,.23)
glass=mat('Smoked automotive glass',(0.012,.025,.038),.35,.16)
black=mat('Black trim',(0.008,.012,.016),.15,.3)
rubber=mat('Tyre rubber',(.012,.014,.017),.05,.8)
alloy=mat('Machined alloy',(.42,.46,.5),.82,.22)
silver=mat('Bright chrome',(.65,.68,.72),.85,.18)
red=mat('Tail lamp red',(.55,.012,.018),.35,.2)
white=mat('LED white',(.8,.9,1),.2,.18)
dark=mat('Grille black',(.012,.018,.022),.25,.3)
plate=mat('Plate white',(.82,.84,.82),.1,.4)
def assign(o,m): o.data.materials.append(m); return o
def cube(name, loc, scale, material, bevel=.04):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc); o=bpy.context.object; o.name=name; o.dimensions=scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        mod=o.modifiers.new('Soft stamped edges','BEVEL'); mod.width=bevel; mod.segments=3
        o.modifiers.new('Weighted corner normals','WEIGHTED_NORMAL')
    return assign(o,material)
def uv(name, loc, scale, material):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, location=loc); o=bpy.context.object; o.name=name; o.scale=scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True); bpy.ops.object.shade_smooth(); return assign(o,material)
def cyl(name, loc, radius, depth, material, rot=(pi/2,0,0), vertices=48):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=loc, rotation=rot)
    o=bpy.context.object; o.name=name; bpy.ops.object.shade_smooth(); return assign(o,material)
# Main body: low, long wagon shell with shoulders and tapered ends.
stations=[
(-2.28,1.48,1.42,.68),(-2.05,1.68,1.53,.82),(-1.55,1.78,1.58,.91),
(-.65,1.82,1.58,.92),(.65,1.82,1.58,.92),(1.55,1.76,1.54,.86),(2.12,1.62,1.48,.72),(2.28,1.45,1.40,.66)]
verts=[]; faces=[]; rings=12
for y,w,zside,ztop in stations:
    for j in range(rings):
        a=2*pi*j/rings
        # cross section rounded-rectangle-ish elliptical lower body
        x=w*cos(a); z=.47+(ztop-.47)*(sin(a)*.5+.5) if sin(a)>0 else .47-(.47-.24)*(-sin(a))
        verts.append((x,y,z))
for i in range(len(stations)-1):
    for j in range(rings): a=i*rings+j; b=i*rings+(j+1)%rings; faces.append((a,b,b+rings,a+rings))
faces += [tuple(range(rings-1,-1,-1)),tuple((len(stations)-1)*rings+j for j in range(rings))]
me=bpy.data.meshes.new('Levorg stamped body mesh'); me.from_pydata(verts,[],faces); me.materials.append(blue)
body=bpy.data.objects.new('Subaru Levorg VM4 body shell',me); bpy.context.collection.objects.link(body)
for p in me.polygons:p.use_smooth=True
bev=body.modifiers.new('Body edge radii','BEVEL'); bev.width=.045; bev.segments=3
body.modifiers.new('Body normals','WEIGHTED_NORMAL')
# Cabin as a tapered wagon greenhouse, front windscreen toward -Y
# lower cabin side line, roof is long and relatively flat
cab_verts=[(-1.36,-1.18,.91),(1.36,-1.18,.91),(-1.23,-.48,1.53),(1.23,-.48,1.53),
(-1.22,.93,1.52),(1.22,.93,1.52),(-1.43,1.63,.88),(1.43,1.63,.88)]
cab_faces=[(0,1,3,2),(2,3,5,4),(4,5,7,6),(0,2,4,6),(1,7,5,3)]
mesh=bpy.data.meshes.new('Long wagon cabin'); mesh.from_pydata(cab_verts,[],cab_faces); mesh.materials.append(glass)
cabin=bpy.data.objects.new('Panoramic dark glass cabin',mesh); bpy.context.collection.objects.link(cabin)
# Roof panel body-colour
cube('Long flat roof', (0,.22,1.57),(2.42,1.48,.12),blue,.12)
# Window pillars / chrome lower belt
for x in [-1.29,1.29]:
    for y,z,h in [(-.88,1.2,.58),(-.35,1.22,.56),(.78,1.2,.56),(1.43,1.14,.55)]:
        cube('Window pillar', (x,y,z),(.065,.075,h),black,.025)
    cube('Window lower bright trim',(x,.16,.96),(.035,2.15,.035),silver,.012)
# bonnet character ridges
for x in [-.55,.55]:
    cube('Bonnet raised crease',(x,-1.72,.84),(.035,.88,.018),blue,.008)
# Front fascia, grille and badge
cube('Front grille surround',(0,-2.255,.66),(1.18,.09,.34),silver,.08)
cube('Hex mesh grille',(0,-2.31,.66),(1.02,.035,.24),dark,.035)
uv('Subaru badge',(0,-2.34,.68),(.105,.025,.07),silver)
# Headlamp housings and LED elements
for s in [-1,1]:
    lamp=uv('Angular headlamp',(s*.99,-2.18,.79),(.42,.13,.14),black); lamp.rotation_euler[1]=s*.12
    uv('LED projector',(s*.99,-2.30,.80),(.19,.035,.045),white)
    cube('Lower fog lamp',(s*1.22,-2.24,.48),(.22,.08,.09),black,.035)
# Front bumper lip and side intakes
cube('Front lower lip',(0,-2.24,.37),(2.55,.16,.07),black,.025)
for s in [-1,1]:
    cube('Bumper side vent',(s*1.24,-2.30,.58),(.22,.035,.16),dark,.025)
# Rear hatch glass / tail lights
cube('Rear hatch glass',(0,2.17,1.02),(1.9,.035,.42),glass,.08)
for s in [-1,1]:
    uv('Wraparound tail lamp',(s*1.45,2.20,.82),(.31,.11,.12),red)
    cube('Rear reflector',(s*1.23,2.27,.48),(.35,.035,.045),red,.015)
cube('Rear bumper diffuser',(0,2.20,.34),(2.35,.13,.12),black,.035)
# Side mirrors
for s in [-1,1]:
    cube('Mirror stem',(s*1.52,-.86,1.12),(.12,.24,.06),black,.025)
    uv('Side mirror',(s*1.62,-.91,1.18),(.18,.22,.12),blue)
# door seams and handles
for s in [-1,1]:
    for y in [-.42,.83]:
        cube('Door handle',(s*1.59,y,1.01),(.035,.19,.035),silver,.015)
    for y in [-.4,.83]:
        cube('Door shutline',(s*1.585,y,.72),(.012,.012,.43),black,.004)
# wheel arches, wheels, rims, spokes, brake discs
for s in [-1,1]:
  for y in [-1.38,1.32]:
    x=s*1.52
    # tyres along X axis
    cyl('Performance tyre',(x,y,.48),.39,.25,rubber)
    cyl('Alloy rim',(x+s*.135,y,.48),.285,.035,alloy)
    cyl('Hub',(x+s*.16,y,.48),.075,.045,silver)
    for k in range(10):
        a=2*pi*k/10
        # spoke coordinates in wheel plane YZ
        spoke=cube('Split-spoke alloy',(x+s*.17,y+cos(a)*.16,.48+sin(a)*.16),(.025,.23,.045),silver,.012)
        spoke.rotation_euler[0]=a
    # brake disc behind wheel
    cyl('Brake disc',(x-s*.025,y,.48),.235,.025,silver)
    # arch lip approximation
    bpy.ops.mesh.primitive_torus_add(major_radius=.405, minor_radius=.035, major_segments=48, minor_segments=10, location=(s*1.57,y,.48), rotation=(pi/2,0,0))
    tor=bpy.context.object; tor.name='Wheel arch moulding'; tor.scale=(1,1,1); assign(tor,black)
# roof rails
for s in [-1,1]:
    cube('Roof rail',(s*1.02,.22,1.69),(.055,1.72,.055),silver,.025)
# Number plates
cube('Front plate',(0,-2.37,.48),(.62,.025,.13),plate,.015)
cube('Rear plate',(0,2.31,.56),(.62,.025,.13),plate,.015)
# tiny dark text approximated as geometry label
def text_obj(body_text, loc, rot, size):
    cu=bpy.data.curves.new('Plate lettering','FONT'); cu.body=body_text; cu.size=size; cu.extrude=.0008
    ob=bpy.data.objects.new('Registration '+body_text,cu); bpy.context.collection.objects.link(ob); ob.location=loc; ob.rotation_euler=rot
    cu.materials.append(black)
text_obj('P490OK 125',( -.25,-2.389,.445),(pi/2,0,0),.075)
# underbody shadow tray
cube('Underbody',(0,0,.27),(1.45,3.65,.16),black,.06)
# ground and render
ground=mat('Studio floor',(.045,.055,.07),.15,.5)
cube('Studio floor',(0,0,-.10),(200,200,.1),ground,0)
# camera
bpy.ops.object.camera_add(location=(6.7,-8.2,4.5)); cam=bpy.context.object
target=Vector((0,0,.78)); cam.rotation_euler=(target-cam.location).to_track_quat('-Z','Y').to_euler()
cam.data.type='ORTHO'; cam.data.ortho_scale=7.7; bpy.context.scene.camera=cam
# lights
def area(loc,power,size):
    bpy.ops.object.light_add(type='AREA', location=loc); o=bpy.context.object; o.data.energy=power; o.data.shape='DISK'; o.data.size=size
    o.rotation_euler=(Vector((0,0,.7))-o.location).to_track_quat('-Z','Y').to_euler()
area((1,-4,7),1300,5); area((-5,-1,4),950,4); area((2,5,5),1200,3)
scene=bpy.context.scene; scene.render.engine='BLENDER_WORKBENCH'
scene.display.shading.light='STUDIO'
scene.display.shading.color_type='MATERIAL'
scene.display.shading.show_shadows=True
scene.display.shading.show_cavity=True
scene.render.resolution_x=1400; scene.render.resolution_y=900; scene.render.resolution_percentage=100
scene.world.color=(.16,.16,.16)
scene.view_settings.view_transform='AgX'
# Set origin sensibly and export model only
bpy.ops.object.select_all(action='DESELECT')
for o in bpy.context.scene.objects:
    if o.name not in ['Studio floor','Camera'] and o.type not in ['LIGHT','CAMERA']:
        o.select_set(True)
bpy.context.view_layer.objects.active=body
bpy.ops.wm.save_as_mainfile(filepath='/tmp/Levorg_VM4_Blender_Prototype.blend')
bpy.ops.export_scene.gltf(filepath='/tmp/Levorg_VM4_Prototype.glb', export_format='GLB', use_selection=True)
scene.render.filepath='/tmp/Levorg_VM4_preview.png'
bpy.ops.render.render(write_still=True)
