local file = 'reframework/autorun/re2_coop/held_equipment.lua'
local function object(fields)
    fields = fields or {}
    function fields:get_address() return tostring(self) end
    function fields:get_field(name) return self[name] end
    function fields:call(name, ...)
        local value = self[name]
        if type(value)=='function' then return value(...) end
        assert(value~=nil, 'unexpected native call '..name)
        return value
    end
    return fields
end
local zero, unit, identity = {x=0,y=0,z=0}, {x=1,y=1,z=1}, {x=0,y=0,z=0,w=1}
local left, right = object({get_Name='l_weapon'}), object({get_Name='r_weapon'})
local function joint(name) return ({l_weapon=left,r_weapon=right})[name] end
local root = object({getJointByName=joint})
local function resource(path) return object({get_ResourcePath='SectionRoot/Character/Weapon/'..path}) end
local function renderer(mesh, material)
    return object({getMesh=resource(mesh),get_Material=resource(material),get_Enabled=true,
        get_MeshReady=true,get_MaterialReady=true})
end
local weapon_mesh=renderer('wp0000/wp0000_VP70.mesh','wp0000/wp0000_VP70.mdf2')
local light_mesh=renderer('wp4530/wp4530_FlashLight.mesh','wp4530/wp4530_mat.mdf2')
local weapon_obj=object({get_Draw=true})
weapon_mesh.get_GameObject=weapon_obj
local constraint=object({Joint=right,OfsetPosition={x=0.125,y=-0.25,z=0},OfsetRotation=identity,OfsetScale=unit})
local arm=object({get_IsEquiped=true,get_Status=1,get_AttachJoint=constraint,get_Mesh=weapon_mesh,get_GameObject=weapon_obj})
local inventory=object({get_EquipWeapon=arm})
local lamp_transform=object({get_Parent=root,get_ParentJoint='l_weapon',get_LocalPosition={x=0.007,y=-0.007,z=0.017},
    get_LocalRotation=identity,get_LocalScale=unit})
local ies_obj=object({get_Draw=true})
local ies=object({get_GameObject=ies_obj,get_Enabled=true,get_Lumen=20})
local lamp_component=object({get_IESLight=ies,get_IESLightGameObject=ies_obj})
local lamp=object({get_Draw=true,get_Transform=lamp_transform,
    ['getComponent(System.Type)']=function(t) return ({['via.render.Mesh']=light_mesh,['app.ropeway.FlashLight']=lamp_component})[t] end})
light_mesh.get_GameObject=lamp
local condition=object({get_Equipment=inventory,get_TakeFlashLight=true,get_OnFlashLight=true,get_FlashLight=lamp})
local player=object({get_Transform=root,['getComponent(System.Type)']=function(t)
    assert(t=='app.ropeway.survivor.SurvivorCondition'); return condition end})
arm.get_ParentGameObject=player
local spawned, lost, component_types={}, {}, {}
local fail_cone, fail_light_readback
local function create(name)
    local transform=object({get_ParentJoint=''})
    transform['setParent(via.Transform, System.Boolean)']=function(parent) transform.get_Parent=parent end
    for _,key in ipairs({'ParentJoint','LocalPosition','LocalRotation','LocalScale'}) do
        transform['set_'..key]=function(value) transform['get_'..key]=value end
    end
    local obj=object({get_Transform=transform,get_DrawSelf=true})
    obj.set_DrawSelf=function(value) obj.get_DrawSelf=value end
    obj['createComponent(System.Type)']=function(t)
        component_types[#component_types+1]=t
        assert(t=='via.render.Mesh' or t=='via.render.IESLight')
        if t=='via.render.IESLight' then
            local light=object({get_Lumen=function()
                if fail_light_readback then error('native lumen read failed') end
                return 20
            end})
            obj.get_Draw=function() return obj.get_DrawSelf end
            light.get_Enabled=function() return light.Enabled end
            for _,prop in ipairs({'Enabled','IES','Color','Intensity','Radius','Direction','UseResourceCone','Cone','Spread','UseFalloff','Falloff'}) do
                light['set_'..prop]=function(v)
                    if prop=='Cone' and fail_cone then error('native cone write failed') end
                    light[prop]=v
                end
            end
            obj.light=light
            return light
        end
        local row=object({get_MeshReady=true,get_MaterialReady=true})
        row['setMesh(via.render.MeshResourceHolder)']=function(v) row.geometry=v end
        row.set_Material=function(v) row.material=v end
        return row
    end
    spawned[#spawned+1]=obj
    return obj
end
sdk={get_tdb_version=function() return 70 end,typeof=function(t) return t end,
    is_managed_object=function(obj) return obj and not lost[obj] end,
    create_resource=function(_,path)
        assert(path:lower():match('^sectionroot/character/weapon/wp%d+/wp%d+_'))
        return {create_holder_global=function() return path end}
    end,
    find_type_definition=function(t)
        assert(t=='via.GameObject')
        return {get_method=function(_,name)
            assert(name=='create(System.String)' or name=='destroy(via.GameObject)')
            return {is_static=function() return true end,call=function(_,_,value)
                if name=='create(System.String)' then return create(value) end
                lost[value]=true
            end}
        end}
    end}
Vector3f={new=function(x,y,z) return {x=x,y=y,z=z} end}
Quaternion={new=function(w,x,y,z) return {w=w,x=x,y=y,z=z} end}
local messages={}
log={info=function(message) messages[#messages+1]=message end}
local function reported(source, reason)
    local expected='RE2_COOP_HELD_LIGHT '..source..' '..reason
    local count=0
    for _,message in ipairs(messages) do
        if message==expected then count=count+1 end
    end
    return count
end
local mod=dofile(file)
local sample=assert(mod.capture(player))
assert(sample.weapon.joint=='r_weapon' and sample.weapon.p[1]==0.125)
assert(sample.flashlight.joint=='l_weapon' and sample.flashlight.q[4]==1 and sample.flashlight.lit)
assert(mod.capture(player).flashlight.lit)
assert(reported('source','active')==1,'source must report positive native readback only once')
ies.get_Lumen=0
assert(mod.capture(player).flashlight.lit,
    'native switch, enabled component and visibility must survive a zero lumen readback')
ies.get_Lumen=function() error('brightness is temporarily unavailable') end
assert(mod.capture(player).flashlight.lit,
    'brightness diagnostics must not override the native flashlight activation state')
ies.get_Lumen=20
ies.get_Enabled=false
assert(mod.capture(player).flashlight.lit==false)
assert(reported('source','ies_disabled')==1,'disabled IES must be distinguished from the native switch being off')
arm.get_IsEquiped=false
assert(not mod.capture(player).weapon)
arm.get_IsEquiped=true
arm.get_Status=2
assert(not mod.capture(player).weapon, 'native Holster status must clear the hand even while the equipped flag is set')
arm.get_Status=1
constraint.Joint=object({get_Name='r_weapon'})
assert(not mod.capture(player).weapon, 'another skeleton with the same joint name cannot bind this weapon')
constraint.Joint=right
weapon_mesh.getMesh=resource('wp0000/another.mesh')
assert(not mod.capture(player).weapon)
condition.get_TakeFlashLight=false
assert(not mod.capture(player).flashlight)
local visual=mod.new()
visual:update(root,sample,true,player)
assert(#spawned==2 and spawned[1].get_DrawSelf and spawned[2].get_DrawSelf)
local bound={}
for _,part in ipairs(spawned) do bound[part.get_Transform.get_ParentJoint]=part end
assert(bound.r_weapon.get_Transform.get_LocalPosition.x==0.125 and bound.l_weapon.get_Transform.get_LocalPosition.z==0.017)
visual:update(root,sample,false,player)
assert(not spawned[1].get_DrawSelf and not spawned[2].get_DrawSelf)
visual:update(root,{flashlight=sample.flashlight},true,player)
assert(lost[bound.r_weapon] and bound.l_weapon.get_DrawSelf)
local bad={joint='l_weapon',p={0,0,0},q={0,0,0,0},s={1,1,1},lit=true}
visual:update(root,{flashlight=bad},true,player)
assert(lost[bound.l_weapon], 'invalid wire offsets clear any former attachment')
visual:clear()
assert(#component_types==2)
-- Only a matching receiver-local shell/controller/child emitter can supply a light profile.
ies_obj.get_Transform=object({get_Parent=lamp_transform,get_ParentJoint='',get_LocalPosition=zero,
    get_LocalRotation=identity,get_LocalScale=unit})
ies.get_IES=object()
ies.get_Color,ies.get_Intensity,ies.get_Radius,ies.get_Direction=unit,1,11,{x=0,y=0,z=1}
ies.get_UseResourceCone,ies.get_Cone,ies.get_Spread=true,0.6,0.25
ies.get_UseFalloff,ies.get_Falloff=true,1
local observation={flashlight=sample.flashlight}
ies_obj.get_Transform.get_Parent=root
visual:update(root,observation,true,player)
visual:update(root,observation,true,player)
local shell=spawned[#spawned]
assert(shell.get_DrawSelf and reported('receiver','template_attachment_mismatch')==1,
    'a receiver template with a different native parent must leave the shell visible and report the attachment once')
ies_obj.get_Transform.get_Parent=lamp_transform
fail_cone=true
visual:update(root,observation,true,player)
visual:update(root,observation,true,player)
assert(shell.get_DrawSelf and not lost[shell] and lost[spawned[#spawned]]
    and reported('receiver','configure_Cone_failed')==1,
    'a failed optional light write must clean the emitter, preserve the shell and report the property once')
fail_cone=false
fail_light_readback=true
visual:update(root,observation,true,player)
local light_with_failed_readback=spawned[#spawned]
assert(light_with_failed_readback.light.Enabled and not lost[light_with_failed_readback]
    and reported('receiver','readback_failed')==1,
    'native readback failure must leave the successfully enabled emitter alive')
sample.flashlight.lit=false
visual:update(root,observation,true,player)
sample.flashlight.lit=true
fail_light_readback=false
visual:update(root,{flashlight=sample.flashlight},true,player)
local beam=spawned[#spawned]
assert(beam.light.Enabled and beam.light.IES==ies.get_IES and beam.light.Radius==11)
assert(reported('receiver','active')==1,'receiver must distinguish an enabled and emitting light')
assert(beam.get_Transform.get_Parent==shell.get_Transform)
sample.flashlight.lit=false
visual:update(root,{flashlight=sample.flashlight},true,player)
assert(beam.light.Enabled==false,'torch switch off must disable its projected light')
sample.flashlight.lit=true
visual:update(root,{flashlight=sample.flashlight},false,player)
assert(beam.light.Enabled==false,'hidden avatar must not illuminate the room')
visual:clear()
assert(lost[beam] and lost[shell])
print('Held equipment: native resource pairs, joint ownership, torch state, visual lifetime and holster verified')
