import os
import bpy, math
from mathutils import Vector
from math import sin, cos, pi

# Subaru Levorg VM4 2014 procedural Blender 4.x model\n# BODY ARCHITECTURE: 5-door sport wagon, extended roof and full-height cargo rear.
# Coordinates: X width, Y length (front=-Y), Z up. Units: metres.
# Target proportions: 4.69 x 1.78 x 1.49 m, wheelbase 2.65 m.
OUT_BLEND="/tmp/Levorg_VM4_Blender_Prototype.blend"
OUT_GLB="/tmp/Levorg_VM4_Prototype.glb"
OUT_PNG="/tmp/Levorg_VM4_preview.png"

bpy.ops.object.select_all(action='SELECT'); bpy.ops.object.delete(use_global=False)
for datablocks in (bpy.data.meshes, bpy.data.curves, bpy.data.materials, bpy.data.cameras, bpy.data.lights):
    for d in list(datablocks):
        if d.users==0: datablocks.remove(d)

def material(name,color,metal=0.0,rough=.35):
    m=bpy.data.materials.new(name); m.diffuse_color=(*color,1); m.use_nodes=True
    p=m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value=(*color,1); p.inputs["Metallic"].default_value=metal; p.inputs["Roughness"].default_value=rough
    return m
BLUE=material("Deep sapphire blue metallic",(.012,.035,.115),.48,.30)
GLASS=material("Smoked automotive glass",(.004,.009,.016),.05,.22)
BLACK=material("Piano black trim",(.006,.009,.013),.18,.25)
TIRE=material("Tyre rubber",(.012,.014,.016),.0,.82)
RIM=material("Machined graphite alloy",(.22,.26,.31),.82,.22)
SILVER=material("Bright aluminium",(.68,.72,.78),.88,.19)
RED=material("Tail lamp red",(.58,.008,.015),.25,.2)
WHITE=material("LED white",(.86,.94,1),.2,.16)
AMBER=material("Indicator amber",(1,.19,.012),.15,.22)
PLATE=material("Registration plate",(.9,.91,.86),.05,.4)
DARK=material("Grille mesh",(.008,.012,.016),.12,.32)

def finish(o,mat):
    if mat: o.data.materials.append(mat)
    return o
def cube(name,loc,dim,mat,bevel=.025):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc); o=bpy.context.object; o.name=name; o.dimensions=dim
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    if bevel:
        b=o.modifiers.new("Soft stamped edges","BEVEL"); b.width=bevel; b.segments=3
        o.modifiers.new("Weighted corner normals","WEIGHTED_NORMAL")
    return finish(o,mat)
def uv(name,loc,scale,mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32,ring_count=16,location=loc); o=bpy.context.object; o.name=name; o.scale=scale
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True); bpy.ops.object.shade_smooth()
    return finish(o,mat)
def cyl(name,loc,r,depth,mat,rot=(0,pi/2,0),verts=64):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts,radius=r,depth=depth,location=loc,rotation=rot)
    o=bpy.context.object; o.name=name; bpy.ops.object.shade_smooth(); return finish(o,mat)
def line(name,pts,r,mat):
    c=bpy.data.curves.new(name,"CURVE"); c.dimensions="3D"; c.bevel_depth=r; c.bevel_resolution=3
    s=c.splines.new("POLY"); s.points.add(len(pts)-1)
    for p,v in zip(s.points,pts): p.co=(*v,1)
    o=bpy.data.objects.new(name,c); bpy.context.collection.objects.link(o); c.materials.append(mat); return o
def panel(name,pts,mat):
    me=bpy.data.meshes.new(name); me.from_pydata(pts,[],[tuple(range(len(pts)))]); me.materials.append(mat); me.update()
    o=bpy.data.objects.new(name,me); bpy.context.collection.objects.link(o); return o
def txt(name,body,loc,rot,size,mat):
    c=bpy.data.curves.new(name,"FONT"); c.body=body; c.size=size; c.extrude=.0008
    o=bpy.data.objects.new(name,c); bpy.context.collection.objects.link(o); o.location=loc; o.rotation_euler=rot; c.materials.append(mat)

# Main body shell: smooth lofted station mesh with tapered nose/tail and wheel-arch cut-outs.
stations=[
(-2.345,.68,.77,.43,.82),(-2.30,.76,.83,.40,.89),(-2.18,.82,.88,.37,.96),
(-2.00,.86,.89,.35,1.00),(-1.72,.88,.90,.345,1.015),(-1.35,.89,.90,.34,1.02),
(-.90,.89,.90,.34,1.02),(-.35,.89,.90,.34,1.02),(.35,.89,.90,.34,1.02),
(.90,.89,.90,.345,1.02),(1.35,.88,.90,.35,1.01),(1.72,.86,.89,.36,1.00),
(2.00,.83,.87,.38,.97),(2.20,.78,.83,.40,.92),(2.345,.68,.74,.43,.84)]
# Cross section is a rounded shoulder profile; bottom is omitted centrally for underbody.
ring_n=12; verts=[]; faces=[]
for y,wb,wt,z0,zt in stations:
    # lift lower body over each wheel while retaining continuous fender volume
    zleft=z0
    for x,z in [(0,z0),(.55,z0),(.80,z0+.035),(wb,z0+.17),(wt,zt-.13),(wt-.06,zt),(0,zt+.015),
                (-(wt-.06),zt),(-wt,zt-.13),(-wb,z0+.17),(-.80,z0+.035),(-.55,z0)]:
        verts.append((x,y,z))
for i in range(len(stations)-1):
    for j in range(ring_n):
        a=i*ring_n+j; b=i*ring_n+(j+1)%ring_n
        faces.append((a,b,b+ring_n,a+ring_n))
faces += [tuple(range(ring_n-1,-1,-1)),tuple((len(stations)-1)*ring_n+j for j in range(ring_n))]
me=bpy.data.meshes.new("Levorg continuous shell mesh"); me.from_pydata(verts,[],faces); me.materials.append(BLUE); me.update()
body=bpy.data.objects.new("Continuous sculpted Levorg body shell",me); bpy.context.collection.objects.link(body)
for p in me.polygons:p.use_smooth=True
bev=body.modifiers.new("Panel edge softness","BEVEL"); bev.width=.012; bev.segments=2
body.modifiers.new("Body weighted normals","WEIGHTED_NORMAL")

# Raised hood and stamped creases.
for s in (-1,1):
    line("Hood character crease",[(s*.27,-2.22,.89),(s*.36,-1.92,.98),(s*.52,-1.55,1.015),(s*.64,-1.20,1.01)],.012,BLUE)
cube("Hood centre power bulge",(0,-1.77,1.015),(.88,.92,.035),BLUE,.09)
# Cabin greenhouse with wagon roof, raked windshield and rear hatch glass.
panel("Windshield",[(-.76,-1.30,1.00),(.76,-1.30,1.00),(.70,-.49,1.475),(-.70,-.49,1.475)],GLASS)
panel("Rear hatch glass",[(-.70,1.48,1.485),(.70,1.48,1.485),(.78,2.18,.91),(-.78,2.18,.91)],GLASS)
panel("Roof glass panoramic centre",[(-.68,-.42,1.49),(.68,-.42,1.49),(.68,1.46,1.49),(-.68,1.46,1.49)],GLASS)
# Roof outer skin, slightly crowned.
panel("Painted roof panel",[(-.72,-.42,1.505),(0,-.42,1.535),(.72,-.42,1.505),(.72,1.46,1.505),(0,1.46,1.535),(-.72,1.46,1.505)],BLUE)
for s in (-1,1):
    # Four separate panes follow the long wagon profile.
    panes=[
      [(-1.18,1.02),(-.53,1.43),(-.42,1.43),(-.42,1.02)],
      [(-.34,1.43),(.34,1.43),(.34,1.02),(-.34,1.02)],
      [(.45,1.42),(1.02,1.39),(1.02,1.02),(.45,1.02)],
      [(1.12,1.39),(1.88,1.05),(1.88,1.00),(1.12,1.02)]]
    for i,q in enumerate(panes): panel("Side glazing pane "+str(i),[(s*.925,y,z) for y,z in q],GLASS)
    for y,z,h in [(-.48,1.22,.43),(.40,1.22,.42),(1.08,1.20,.38)]:
        cube("Black window pillar",(s*.934,y,z),(.025,.055,h),BLACK,.010)
    # Structural pillars connect the side glazing to the roof.
    line("A pillar",[(s*.91,-1.29,1.00),(s*.73,-.49,1.475)],.035,BLACK)
    line("B pillar",[(s*.935,-.40,1.02),(s*.72,-.40,1.47)],.035,BLACK)
    line("C pillar",[(s*.935,.98,1.02),(s*.73,.96,1.47)],.035,BLACK)
    line("D pillar",[(s*.925,2.02,.94),(s*.76,1.46,1.47)],.045,BLACK)
    line("Window lower bright trim",[(s*.936,-1.18,1.015),(s*.94,-.35,1.02),(s*.94,.52,1.02),(s*.936,1.65,1.005)],.009,SILVER)
    line("Door shoulder crease",[(s*.89,-1.60,.88),(s*.91,-.70,.91),(s*.91,.55,.91),(s*.87,1.72,.88)],.012,BLUE)
    cube("Side sill extension",(s*.88,.12,.34),(.10,2.75,.10),BLACK,.025)
    for y in (-.42,.92): cube("Door handle",(s*.914,y,.91),(.025,.16,.04),BLUE,.012)
    cube("Mirror mounting base",(s*.91,-1.02,1.035),(.11,.16,.07),BLACK,.018)
    uv("Aerodynamic side mirror",(s*1.00,-1.02,1.10),(.15,.22,.115),BLUE)
    cube("Mirror repeater",(s*1.145,-1.04,1.105),(.012,.12,.018),WHITE,.006)
    # Roof rails.
    line("Roof rail",[(s*.65,-.25,1.52),(s*.66,.45,1.54),(s*.65,1.40,1.52)],.018,SILVER)
    for yy in (-.18,.48,1.32):
        cube("Roof rail foot",(s*.65,yy,1.515),(.07,.09,.045),BLACK,.012)

# Front fascia, hexagonal Subaru grille and hawk-eye lamps.
def front(name,coords,mat,y=-2.355): return panel(name,[(x,y,z) for x,z in coords],mat)
gr=[(-.56,.83),(-.46,.96),(.46,.96),(.56,.83),(.47,.59),(-.47,.59)]
front("Chrome hexagonal grille surround",gr,SILVER,-2.355)
front("Dark hex grille insert",[(x*.91,.77+(z-.77)*.91) for x,z in gr],DARK,-2.372)
for z in (.64,.70,.76,.82,.88): cube("Grille chrome slat",(0,-2.386,z),(.82,.018,.012),SILVER,.004)
uv("Subaru oval badge",(0,-2.405,.785),(.12,.018,.073),SILVER)
for i in range(6):
    a=2*pi*i/6; uv("Badge star",(cos(a)*.045,-2.426,.785+sin(a)*.026),(.009,.007,.009),WHITE)
for s in (-1,1):
    front("Hawk eye headlamp lens",[(s*.57,.88),(s*.77,.95),(s*1.29,.88),(s*1.20,.70),(s*.77,.67),(s*.59,.74)],GLASS,-2.345)
    line("LED headlamp signature",[(s*.68,-2.37,.84),(s*.84,-2.37,.89),(s*1.18,-2.37,.84)],.016,WHITE)
    uv("Projector lens",(s*.93,-2.38,.79),(.075,.018,.055),SILVER)
    uv("Projector core",(s*.93,-2.40,.79),(.032,.01,.03),WHITE)
    uv("Amber indicator",(s*1.15,-2.375,.75),(.05,.015,.025),AMBER)
front("Lower central intake",[(-.80,.49),(-.68,.34),(.68,.34),(.80,.49),(.66,.56),(-.66,.56)],BLACK,-2.36)
for s in (-1,1):
    front("Fog lamp recess",[(s*.95,.55),(s*1.26,.55),(s*1.30,.40),(s*.98,.39)],BLACK,-2.37)
    cube("Lower DRL",(s*1.12,-2.395,.475),(.18,.018,.022),WHITE,.008)
    cube("Front bumper corner",(s*1.32,-2.27,.57),(.08,.18,.34),BLUE,.03)
cube("Front lower splitter",(0,-2.37,.31),(2.45,.16,.05),BLACK,.02)
# Rear lamp clusters, hatch details and roof spoiler.
for s in (-1,1):
    uv("Wraparound rear lamp",(s*.67,2.355,.87),(.20,.07,.16),RED)
    cube("Rear LED light blade",(s*.68,2.414,.92),(.22,.016,.035),RED,.012)
    cube("Rear clear reverse lamp",(s*.68,2.414,.81),(.13,.014,.035),WHITE,.01)
    cyl("Polished exhaust outlet",(s*.73,2.37,.30),.075,.16,SILVER,rot=(pi/2,0,0))
    cyl("Exhaust dark bore",(s*.73,2.455,.30),.05,.012,BLACK,rot=(pi/2,0,0))
cube("Rear hatch centre garnish",(0,2.33,.78),(1.30,.05,.25),BLUE,.05)
cube("Rear bumper valance",(0,2.31,.46),(2.12,.14,.22),BLUE,.06)
cube("Rear diffuser",(0,2.39,.31),(1.48,.12,.10),BLACK,.025)
cube("Roof spoiler mounts",(-.55,1.48,1.49),(.10,.15,.12),BLACK,.025)
cube("Roof spoiler mounts",(.55,1.48,1.49),(.10,.15,.12),BLACK,.025)
cube("Roof spoiler",(0,1.62,1.60),(1.72,.30,.085),BLUE,.04)
cube("High mount brake light",(0,1.78,1.60),(.70,.014,.018),RED,.006)
line("Rear wiper",[(0,2.39,1.00),(.36,2.39,1.02)],.012,BLACK)
uv("Rear Subaru badge",(0,2.405,.80),(.10,.015,.06),SILVER)

# Wheels: four detailed 18-inch assemblies with twin spokes and tyre sidewalls.
for s in (-1,1):
    for y in (-1.325,1.325):
        x=s*.84; z=.345
        cyl("225 45 R18 tyre",(x,y,z),.337,.235,TIRE)
        cyl("Alloy outer rim",(x+s*.124,y,z),.265,.035,RIM)
        cyl("Brake rotor",(x-s*.01,y,z),.215,.018,SILVER)
        cyl("Wheel centre cap",(x+s*.15,y,z),.065,.03,SILVER)
        for k in range(10):
            a=2*pi*k/10
            for off in (-.022,.022):
                yy=y+cos(a)*.155+off*sin(a); zz=z+sin(a)*.155-off*cos(a)
                spoke=cube("Forged twin spoke",(x+s*.165,yy,zz),(.018,.19,.026),SILVER,.008)
                spoke.rotation_euler[0]=a
        for k in range(5):
            a=2*pi*k/5; uv("Wheel lug",(x+s*.18,y+cos(a)*.09,z+sin(a)*.09),(.01,.01,.01),BLACK)
        pts=[(s*.91,y+.405*cos(pi*k/32),z+.405*sin(pi*k/32)) for k in range(33)]
        line("Wheel arch lip",pts,.018,BLACK)

# Plates, badges and small model cues.
cube("Front registration plate",(0,-2.405,.43),(.62,.025,.13),PLATE,.008)
txt("Front plate lettering","Р490ОК 125",(-.265,-2.423,.405),(pi/2,0,0),.064,BLACK)
cube("Rear registration plate",(0,2.415,.64),(.62,.025,.13),PLATE,.008)
txt("Rear plate lettering","Р490ОК 125",(-.265,2.432,.615),(pi/2,0,pi),.064,BLACK)
for s in (-1,1):
    uv("Front fender side marker",(s*.91,-1.62,.80),(.018,.06,.018),AMBER)
uv("Shark fin antenna",(0,1.48,1.56),(.065,.12,.07),BLACK)
cube("Underbody protective tray",(0,0,.245),(1.55,3.95,.14),BLACK,.025)

# Organize the generated objects into named collections for downstream editing.
root=bpy.context.scene.collection
for cname in ["Body","Cabin","Windows","Wheels","Lighting","Trim","Interior_Exterior_Details"]:
    if cname not in bpy.data.collections:
        c=bpy.data.collections.new(cname); root.children.link(c)
for o in list(bpy.context.scene.objects):
    n=o.name.lower()
    if "tyre" in n or "rim" in n or "rotor" in n or "spoke" in n or "wheel" in n or "lug" in n: target="Wheels"
    elif "glass" in n or "window" in n or "windshield" in n or "glazing" in n: target="Windows"
    elif "lamp" in n or "led" in n or "projector" in n or "indicator" in n or "drl" in n: target="Lighting"
    elif "roof" in n or "pillar" in n or "mirror" in n: target="Cabin"
    elif "grille" in n or "bumper" in n or "spoiler" in n or "hood" in n or "body" in n or "shell" in n: target="Body"
    else: target="Interior_Exterior_Details"
    for c in list(o.users_collection): c.objects.unlink(o)
    bpy.data.collections[target].objects.link(o)

# Studio stage, camera and softboxes for a useful preview.
floor_mat=material("Studio floor",(.045,.055,.075),.15,.5)
cube("Studio floor",(0,0,-.055),(200,200,.1),floor_mat,0)
bpy.ops.object.camera_add(location=(6.6,-8.0,4.0)); cam=bpy.context.object
cam.rotation_euler=(Vector((0,0,.82))-cam.location).to_track_quat("-Z","Y").to_euler()
cam.data.type="ORTHO"; cam.data.ortho_scale=7.1; bpy.context.scene.camera=cam
def area(loc,power,size):
    bpy.ops.object.light_add(type="AREA",location=loc); o=bpy.context.object; o.data.energy=power; o.data.shape="DISK"; o.data.size=size
    o.rotation_euler=(Vector((0,0,.7))-o.location).to_track_quat("-Z","Y").to_euler()
area((1,-4,7),1800,5); area((-5,-1,4),1200,4); area((2,5,5),1500,3)
scene=bpy.context.scene
scene.render.engine="BLENDER_EEVEE"
scene.eevee.taa_render_samples=32
scene.render.resolution_x=1600; scene.render.resolution_y=1000; scene.render.resolution_percentage=100
scene.render.image_settings.file_format="PNG"; scene.view_settings.view_transform="AgX"
scene.world.color=(.16,.16,.16); scene.render.filepath=OUT_PNG
# Apply bevels only where safe, keep shell modifiers live for later editing.
for o in bpy.context.scene.objects:
    if o.type=="MESH":
        for p in o.data.polygons: p.use_smooth = p.area < .08
# Save editable source scene.
bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
# Export only vehicle objects, not camera/lights/stage.
bpy.ops.object.select_all(action="DESELECT")
for o in bpy.context.scene.objects:
    if o.name not in ("Studio floor",) and o.type not in ("LIGHT","CAMERA"):
        o.select_set(True)
bpy.context.view_layer.objects.active=body
bpy.ops.export_scene.gltf(filepath=OUT_GLB,export_format="GLB",use_selection=True,export_yup=True)
bpy.ops.render.render(write_still=True)

# ------------------------------------------------------------
# Four-view quality checks and automatic geometry diagnostics.
# The first render is the existing front three-quarter view.
# ------------------------------------------------------------
def set_camera_view(name, location, target, ortho_scale):
    cam_obj = bpy.data.objects.get("CheckCamera")
    if cam_obj is None:
        bpy.ops.object.camera_add()
        cam_obj = bpy.context.object
        cam_obj.name = "CheckCamera"
        cam_obj.data.name = "CheckCameraData"
    cam_obj.location = location
    cam_obj.rotation_euler = (Vector(target) - cam_obj.location).to_track_quat("-Z", "Y").to_euler()
    cam_obj.data.type = "ORTHO"
    cam_obj.data.ortho_scale = ortho_scale
    scene.camera = cam_obj
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.filepath = os.path.join("/tmp", name)
    bpy.ops.render.render(write_still=True)

# Remove the temporary original camera from the render scene.
# Render from consistent, centred vehicle coordinates.
set_camera_view("car_check_front34.png", (6.6, -8.0, 4.0), (0, 0, .82), 7.1)
set_camera_view("car_check_side.png", (7.8, 0.0, 2.3), (0, 0, .78), 6.2)
set_camera_view("car_check_rear.png", (-6.4, 7.8, 3.8), (0, 0, .82), 7.1)
set_camera_view("car_check_top.png", (0.0, 0.0, 10.0), (0, 0, .72), 5.8)

# Diagnostics: report mesh counts, triangle count, bounding dimensions,
# wheel object count and wheel positions without modifying geometry.
bpy.context.view_layer.update()
mesh_objects = [o for o in scene.objects if o.type == "MESH" and o.name != "Studio floor"]
triangles = 0
for obj in mesh_objects:
    deps = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = deps.to_mesh()
    triangles += sum(max(0, len(poly.vertices) - 2) for poly in mesh.polygons)
    deps.to_mesh_clear()

wheel_parts = [o for o in scene.objects if any(k in o.name.lower() for k in ("tyre", "alloy outer rim"))]
wheel_centres = [o for o in scene.objects if o.name == "225 45 R18 tyre"]
print("DIAGNOSTIC mesh_objects=", len(mesh_objects))
print("DIAGNOSTIC triangle_count=", triangles)
print("DIAGNOSTIC wheel_tyres=", len(wheel_centres))
print("DIAGNOSTIC wheel_centres=", [tuple(round(v, 3) for v in o.location) for o in wheel_centres])
print("DIAGNOSTIC target_triangles=15000..40000 (current count is informational)")
print("CHECK_RENDER_FILES=/tmp/car_check_front34.png,/tmp/car_check_side.png,/tmp/car_check_rear.png,/tmp/car_check_top.png")

print("LEVORG_BUILD_OK",OUT_BLEND,OUT_GLB,OUT_PNG)
