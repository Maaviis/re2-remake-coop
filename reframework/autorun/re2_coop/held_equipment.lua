-- Stock resource pairs recorded on a TDB70 Leon player. Wire slots never supply paths.
local M = {}
local folder = 'SectionRoot/Character/Weapon/'
local assets = {
    weapon = {'wp0000/wp0000_VP70.mesh','wp0000/wp0000_VP70.mdf2'},
    flashlight = {'wp4530/wp4530_FlashLight.mesh','wp4530/wp4530_mat.mdf2'},
}
local function equal(a,b)
    return a and b and a:get_address()==b:get_address()
end
local function component(obj,t)
    return obj:call('getComponent(System.Type)',sdk.typeof(t))
end
local function vector(v)
    return {v.x,v.y,v.z}
end
local function rotation(v)
    return {v.x,v.y,v.z,v.w}
end
local function bounded(v,n,min,max)
    if type(v)~='table' then return false end
    for i=1,n do
        if type(v[i])~='number' or not (v[i]>=min and v[i]<=max) then return false end
    end
    return #v==n
end
local function valid(slot,data)
    if type(data)~='table' or type(data.joint)~='string' or #data.joint>48
        or not data.joint:match('^[a-zA-Z0-9_]+$') then return false end
    if slot=='flashlight' and (data.joint~='l_weapon' or type(data.lit)~='boolean') then return false end
    local q=data.q
    if not bounded(data.p,3,-2,2) or not bounded(data.s,3,0.05,4) or not bounded(q,4,-1.001,1.001) then return false end
    local norm=q[1]^2+q[2]^2+q[3]^2+q[4]^2
    return norm>=0.98 and norm<=1.02
end
local function path_matches(holder,path)
    if not holder then return false end
    local value=holder:call('get_ResourcePath')
    if type(value)=='string' and value:lower()==(folder..path):lower() then return true end
    -- Earlier native captures exposed these same paths through the holder's ToString.
    return holder:call('ToString()'):lower()==('Resource['..folder..path..']'):lower()
end
local function stock_mesh(mesh,slot)
    return mesh and path_matches(mesh:call('getMesh'),assets[slot][1])
        and path_matches(mesh:call('get_Material'),assets[slot][2])
end
local function visible_mesh(mesh)
    return mesh:call('get_Enabled')==true and mesh:call('get_MeshReady')==true
        and mesh:call('get_MaterialReady')==true and mesh:call('get_GameObject'):call('get_Draw')==true
end
local function weapon(player,condition,root)
    local equipment=condition:call('get_Equipment')
    local arm=equipment and equipment:call('get_EquipWeapon')
    -- TDB70 EquipStatus: Equiped=1, Holster=2, Invisible=3.
    if not arm or arm:call('get_IsEquiped')~=true or arm:call('get_Status')~=1
        or not equal(arm:call('get_ParentGameObject'),player) then return end
    local mesh=arm:call('get_Mesh')
    if not stock_mesh(mesh,'weapon') or not visible_mesh(mesh) then return end
    local attachment=arm:call('get_AttachJoint')
    local joint=attachment and attachment:get_field('Joint')
    local name=joint and joint:call('get_Name')
    if not name or not equal(joint,root:call('getJointByName',name)) then return end
    return {joint=name,p=vector(attachment:get_field('OfsetPosition')),q=rotation(attachment:get_field('OfsetRotation')),
        s=vector(attachment:get_field('OfsetScale'))}
end
local function native_light(lamp)
    local controller=component(lamp,'app.ropeway.FlashLight')
    local ies=controller and controller:call('get_IESLight')
    local obj=ies and ies:call('get_GameObject')
    if obj and equal(obj,controller:call('get_IESLightGameObject')) then return ies,obj end
end
local function light_is_on(lamp)
    local ies,obj=native_light(lamp)
    return ies~=nil and obj:call('get_Draw')==true and ies:call('get_Enabled')==true and ies:call('get_Lumen')>0
end
local function flashlight(_,condition,root)
    if condition:call('get_TakeFlashLight')~=true then return end
    local lamp=condition:call('get_FlashLight')
    local mesh=lamp and component(lamp,'via.render.Mesh')
    if not stock_mesh(mesh,'flashlight') or not visible_mesh(mesh) then return end
    local t=lamp:call('get_Transform')
    if not equal(t:call('get_Parent'),root) or t:call('get_ParentJoint')~='l_weapon'
        or not root:call('getJointByName','l_weapon') then return end
    local lit=false
    if condition:call('get_OnFlashLight')==true then
        local ok,on=pcall(light_is_on,lamp)
        lit=ok and on==true
    end
    return {joint='l_weapon',p=vector(t:call('get_LocalPosition')),q=rotation(t:call('get_LocalRotation')),
        s=vector(t:call('get_LocalScale')),lit=lit}
end
local readers={weapon=weapon,flashlight=flashlight}
-- Only compare the fields that the pose protocol carries. JSON object key order
-- differs between the observer and the bridge.
function M.same(a,b)
    if a==b then return true end
    for slot in pairs(readers) do
        local x,y=a and a[slot],b and b[slot]
        if x~=y then
            if not valid(slot,x) or not valid(slot,y) or x.joint~=y.joint or x.lit~=y.lit then return false end
            for _,key in ipairs({'p','q','s'}) do
                for i=1,#x[key] do
                    if x[key][i]~=y[key][i] then return false end
                end
            end
        end
    end
    return true
end

function M.capture(player)
    if not player or sdk.get_tdb_version()~=70 then return end
    local ok,condition=pcall(component,player,'app.ropeway.survivor.SurvivorCondition')
    local found,root=pcall(player.call,player,'get_Transform')
    if not ok or not condition or not found or not root then return end
    local sample={}
    for slot,read in pairs(readers) do
        local seen,value=pcall(read,player,condition,root)
        if seen and valid(slot,value) then
            -- Keep two fully equipped actors inside the existing Steam snapshot budget.
            for _,key in ipairs({'p','q','s'}) do
                for i,n in ipairs(value[key]) do value[key][i]=math.floor(n*100000+0.5)/100000 end
            end
            if valid(slot,value) then sample[slot]=value end
        end
    end
    return sample
end

local function set_local(transform,p,q,s)
    transform:call('set_LocalPosition',Vector3f.new(p[1],p[2],p[3]))
    transform:call('set_LocalRotation',Quaternion.new(q[4],q[1],q[2],q[3]))
    transform:call('set_LocalScale',Vector3f.new(s[1],s[2],s[3]))
end
local function holder(kind,path)
    local resource=assert(sdk.create_resource(kind,folder..path))
    return assert(resource:create_holder_global(kind..'Holder'))
end

-- Construct light exclusively from a receiver-local native flashlight with the same
-- shell and a directly attached IES emitter. No gameplay scripts are cloned.
local function light_template(player)
    local condition=player and component(player,'app.ropeway.survivor.SurvivorCondition')
    local lamp=condition and condition:call('get_FlashLight')
    if not lamp or not stock_mesh(component(lamp,'via.render.Mesh'),'flashlight') then return end
    local ies,obj=native_light(lamp)
    local transform=obj and obj:call('get_Transform')
    if not transform or not equal(transform:call('get_Parent'),lamp:call('get_Transform'))
        or transform:call('get_ParentJoint')~='' then return end
    local profile=ies:call('get_IES')
    if not profile then return end
    return {ies=ies,profile=profile,p=vector(transform:call('get_LocalPosition')),q=rotation(transform:call('get_LocalRotation')),
        s=vector(transform:call('get_LocalScale'))}
end

function M.new()
    if sdk.get_tdb_version()~=70 then return end
    local definition=sdk.find_type_definition('via.GameObject')
    local create=assert(definition:get_method('create(System.String)'))
    local destroy=assert(definition:get_method('destroy(via.GameObject)'))
    local parts={}
    local function remove(obj)
        if sdk.is_managed_object(obj) then
            pcall(obj.call,obj,'set_DrawSelf',false)
            local ok,reason=pcall(destroy.call,destroy,nil,obj)
            if not ok then log.warn('RE2_COOP_HELD cleanup: '..tostring(reason)) end
        end
    end
    local function clear(slot)
        local part=parts[slot]
        if part then
            if part.light then pcall(part.light.call,part.light,'set_Enabled',false) end
            if part.emitter then remove(part.emitter) end
            remove(part.obj)
            parts[slot]=nil
        end
    end
    local function update_beam(part,lit,player)
        if not lit then
            if part.light then part.light:call('set_Enabled',false) end
            return
        end
        if not part.light then
            local tpl=light_template(player)
            if not tpl then return end
            part.emitter=assert(create:call(nil,'RE2CoopHeldLight'))
            part.emitter:call('set_DrawSelf',false)
            local transform=part.emitter:call('get_Transform')
            transform:call('setParent(via.Transform, System.Boolean)',part.transform,false)
            set_local(transform,tpl.p,tpl.q,tpl.s)
            local light=assert(part.emitter:call('createComponent(System.Type)',sdk.typeof('via.render.IESLight')))
            light:call('set_Enabled',false)
            light:call('set_IES',tpl.profile)
            for _,prop in ipairs({'Color','Intensity','Radius','Direction','UseResourceCone','Cone','Spread','UseFalloff','Falloff'}) do
                light:call('set_'..prop,tpl.ies:call('get_'..prop))
            end
            part.light=light
            part.emitter:call('set_DrawSelf',true)
        end
        part.light:call('set_Enabled',true)
    end
    local function update_part(slot,parent,data,visible,player)
        local part=parts[slot]
        if not valid(slot,data) or not parent or not parent:call('getJointByName',data.joint) then clear(slot); return end
        if part and (not equal(part.parent,parent) or part.joint~=data.joint) then clear(slot); part=nil end
        if not part then
            if not visible then return end
            local obj=assert(create:call(nil,'RE2CoopHeld'..slot))
            part={obj=obj,parent=parent,joint=data.joint}
            parts[slot]=part
            obj:call('set_DrawSelf',false)
            part.transform=obj:call('get_Transform')
            part.transform:call('setParent(via.Transform, System.Boolean)',parent,false)
            part.transform:call('set_ParentJoint',data.joint)
            assert(part.transform:call('get_ParentJoint')==data.joint and equal(part.transform:call('get_Parent'),parent))
            part.mesh=assert(obj:call('createComponent(System.Type)',sdk.typeof('via.render.Mesh')))
            part.geometry=holder('via.render.MeshResource',assets[slot][1])
            part.material=holder('via.render.MeshMaterialResource',assets[slot][2])
            part.mesh:call('setMesh(via.render.MeshResourceHolder)',part.geometry)
            part.mesh:call('set_Material',part.material)
        end
        set_local(part.transform,data.p,data.q,data.s)
        local draw=visible==true and part.mesh:call('get_MeshReady')==true and part.mesh:call('get_MaterialReady')==true
        part.obj:call('set_DrawSelf',draw)
        if slot=='flashlight' then
            local ok=pcall(update_beam,part,draw and data.lit,player)
            if not ok and part.emitter then
                remove(part.emitter)
                part.emitter,part.light=nil,nil
            end
        end
    end
    return {
        update=function(_,parent,observation,visible,player)
            for slot in pairs(assets) do
                local data=type(observation)=='table' and observation[slot] or nil
                if not pcall(update_part,slot,parent,data,visible,player) then clear(slot) end
            end
        end,
        clear=function() clear('weapon'); clear('flashlight') end,
    }
end
return M
