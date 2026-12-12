"""Blender bilateral/depth checks and isolated target preview; writes only QA PNGs."""
import bpy, json, os
from pathlib import Path
from mathutils import Vector
project=Path(__file__).resolve().parents[2]
output=Path(os.environ.get('BODY_RENDER_DIR',str(project/'build/mask-qa')))
output.mkdir(parents=True,exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(project/'art/body_tab/body_tab.blend'))
human=bpy.data.objects['BodyTabContinuousSource'];mesh=human.data
result={}
for name in ('lateralDeltoid','erectorSpinae'):
 faces=[p for p in mesh.polygons if mesh.materials[p.material_index].name=='body_'+name]
 assert len(faces)>100
 assert any(p.center.x<0 for p in faces) and any(p.center.x>0 for p in faces)
 assert all(abs(p.center.y)<=.032 for p in faces) if name=='lateralDeltoid' else all(p.center.y>=.022 for p in faces)
 result[name]={'faces':len(faces),'left':sum(p.center.x<0 for p in faces),'right':sum(p.center.x>0 for p in faces)}
print('MASK_CHECKS',json.dumps(result))
for m in mesh.materials:
 m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value=(.7,.005,.015,1) if m.name in ('body_lateralDeltoid','body_erectorSpinae') else (.3,.33,.35,1)
scene=bpy.context.scene;scene.render.engine='CYCLES';scene.cycles.samples=12;scene.cycles.use_denoising=False
scene.render.resolution_x=500;scene.render.resolution_y=650;scene.render.resolution_percentage=100
scene.world.use_nodes=True;scene.world.node_tree.nodes['Background'].inputs[0].default_value=(.15,.15,.15,1)
def aim(o):o.rotation_euler=(Vector((0,0,1.23))-o.location).to_track_quat('-Z','Y').to_euler()
bpy.ops.object.camera_add();cam=bpy.context.object;cam.data.type='ORTHO';cam.data.ortho_scale=.9;scene.camera=cam
for name,pos in [('front',(0,-4,1.23)),('side',(4,0,1.23)),('back',(0,4,1.23))]:
 cam.location=pos;aim(cam)
 bpy.ops.object.light_add(type='AREA',location=(pos[0]-1,pos[1],3));light=bpy.context.object;light.data.energy=450;light.data.size=4;aim(light)
 scene.render.filepath=str(output/(name+'.png'));bpy.ops.render.render(write_still=True);bpy.data.objects.remove(light,do_unlink=True)
