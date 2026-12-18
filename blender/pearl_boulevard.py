"""Run from project root: blender -b -t 2 -P blender/pearl_boulevard.py"""
import bpy, bmesh, base64
from math import sin,cos,pi
from mathutils import Matrix
from pathlib import Path

bpy.ops.wm.read_factory_settings(use_empty=True)
materials = {}
def paint(name, rgb, light=0, metal=0):
    mat = bpy.data.materials.new("Pearl_"+name)
    mat.use_nodes=True
    p=mat.node_tree.nodes.get("Principled BSDF")
    for key,value in [("Base Color",(*rgb,1)),("Metallic",metal),("Roughness",.31),
                      ("Emission Color",(*rgb,1)),("Emission Strength",light)]:
        p.inputs[key].default_value=value
    materials[name]=mat

paint("brass",(.74,.39,.13),.36,.75)
paint("ivory",(1,.72,.39),2)
paint("amber",(1,.42,.12),.73)
paint("ink",(.04,.05,.07),.16,.45)
paint("glass",(.09,.19,.28),.74,.55)
paint("silver",(.52,.57,.63),.23,.55)
paint("cedar",(.32,.105,.048),.36)
paint("red",(.59,.032,.045),.49)
paint("ice",(.39,.81,1),1.6)
bm=bmesh.new()
# Coordinates in metres, Y up, Z south.
def part(m,x,y,z,w,h,d,a=0,n=0):
    t=Matrix.Translation((x,-z,y)) @ Matrix.Rotation(a,4,'Z') @ Matrix.Diagonal((w,d,h,1))
    first=len(bm.faces)
    if n:
        bmesh.ops.create_cone(bm,cap_ends=True,segments=n,radius1=.5,radius2=.5,depth=1,matrix=t)
    else:
        bmesh.ops.create_cube(bm,size=1,matrix=t)
    for f in list(bm.faces)[first:]:
        f.material_index=list(materials).index(m)

def save(name):
    mesh=bpy.data.meshes.new(name)
    for mat in materials.values(): mesh.materials.append(mat)
    bm.to_mesh(mesh)
    bm.clear()
    obj=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    path=Path('/tmp',name+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(path),export_format='GLB',export_yup=True)
    template=Path('assets/model_data/night_bites.tres').read_text().split('PackedByteArray(')[0]
    Path('assets/model_data',name+'.tres').write_text(template+'PackedByteArray("'+base64.b64encode(path.read_bytes()).decode()+'")\n')
    bpy.data.objects.remove(obj,do_unlink=True)

# Curved fascia, champagne light coves, glazed upper galleries
for i in range(-18,19):
    a=i*.036
    for y,depth in [(5.6,0),(10,1.65),(14,3.4)]:
        x,z=30*sin(a),24.1-30*cos(a)+depth
        for dy,h,d,m in [(0,.91,.45,'brass'),(-.46,.063,.54,'ivory'),(.46,.07,.54,'amber'),(-.32,.036,.53,'ivory')]:
            part(m,x,y+dy,z,1.1,h,d,-a)
        if y>6:
            part('glass',x,y-2,z+.54,1.12,3,.25,-a)
            part('brass',x,y-2,z+.35,.064,3,.2,-a)
            part('amber',x,y-3.35,z+.33,1.1,.09,.16,-a)
for x in [-11.5,-5.5,5.5,11.5]:
    part('brass',x,2.55,-4,.78,5.1,.78,n=32)
    for i in range(16):
        a=i*pi/8
        part('ivory' if i%4==0 else 'brass',x+.39*cos(a),2.6,-4+.39*sin(a),.046,4.8,.046,n=6)
    for j in range(6):
        part('amber' if j==4 else 'brass',x,4.64+j*.09,-4,.85+j*.14,.1,.85+j*.14,n=24)
    part('brass',x,.18,-4,1,.36,1,n=24)
for ring in range(3):
    for i in range(32):
        a=i*pi/16
        r=.45+.36*ring
        part('ivory',r*cos(a),3.58+.31*ring,-2.6+r*sin(a),.056,.39+.17*cos(8*a),.056,n=5)
        part('brass',r*cos(a),4.54+.15*ring,-2.6+r*sin(a),.02,1.53-.31*ring,.02)
for y,z in [(9.7,2),(13.7,4)]:
    part("ink",0,y,z,34,.41,8)
    part("ink",0,y-1.6,z+3,34,3.4,2)
save('pearl_arcade')

# Shop house, open counter, noren, lanterns, upper apartments and condenser.
part('ink',0,4,-1.55,5,8,3)
part('cedar',0,1.46,-.15,4.9,2.9,.15)
for j in range(12):
    part('amber',-2.2+j*.4,1.71,-.04,.34,1.44,.1)
    part('cedar',-2.2+j*.4,4,.25,.09,1.1,.12)
for y in [3,5.5,8]:
    part('ink',0,y,.41,5,.19,1.25)
    part('silver',0,y+.12,.95,5,.05,.06)
    if y<8:
        for j in range(8):
            part('glass' if j%3 else 'amber',-2.1+j*.6,y+1.19,.04,.54,1.65,.16)
part('cedar',0,.49,.9,4.8,.92,.46)
part('brass',0,.97,.9,5,.08,.58)
for j in range(6):
    part('red',-2+j*.8,2.54,1,.765,.78,.055)
    part('ivory',-2+j*.8,2.23,1.04,.764,.025,.02)
for x in [-2.25,2.25]:
    part('cedar',x,1.5,.84,.12,3,.12)
    part('amber',x,2,1.32,.42,.72,.42,n=16)
    for y in [1.62,2.38]: part('ink',x,y,1.32,.33,.09,.33,n=16)
    part('silver',x,4,-.01,.09,8,.4)
for j in range(4):
    x=-1.5+j
    part('ink',x,.38,1.56,.18,.76,.18,n=10)
    part('red',x,.77,1.56,.43,.12,.43,n=16)
part('silver',1.4,6,.54,1.35,.83,.65)
for j in range(9): part('ink',1.4,5.69+j*.074,.88,1.2,.034,.04)
save('pearl_yatai')
for j in range(-1,2):
    z=j*8.25
    part('silver',0,0,z,2.65,2.48,8)
    part('ink',0,-1.26,z,2,.47,7)
    part('ink',0,.26,z,2.69,1.15,8.02)
    part('ice',0,-.49,z,2.7,.083,8)
    for side in [-1,1]:
        for k in range(7):
            part('ivory' if k%3 else 'glass',side*1.355,.29,z-3.18+k*1.06,.05,.84,.91)
        part('ice',side*.92,-.7,z+side*4.02,.54,.14,.06)
save('pearl_express')
