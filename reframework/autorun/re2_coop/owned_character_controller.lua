-- RE2 TDB70. The solo preview supplies its freshly created root after placing it.
local M = {}
local controller_type = 'via.physics.CharacterController'
local filter_type = 'via.physics.FilterInfo'
local filter_fields = {'Layer','Group','SubGroup','IgnoreSubGroup','MaskBits'}
local cleanup_required = 'owned_physics_root_cleanup_required'

local function native_api()
    local api = {}
    local function bind(owner,name,result,parameter,static,key)
        local signature=name..'('..(parameter or '')..')'
        local definition=assert(sdk.find_type_definition(owner))
        local method=assert(definition:get_method(signature),signature)
        local params=method:get_param_types()
        assert(method:get_declaring_type():get_full_name()==owner and method:is_static()==(static==true)
            and method:get_return_type():get_full_name()==result
            and #params==(parameter and 1 or 0) and (not parameter or params[1]:get_full_name()==parameter),signature)
        api[key or name]=method
    end
    local boolean,void='System.Boolean','System.Void'
    local function property(owner,name,kind)
        bind(owner,'get_'..name,kind)
        bind(owner,'set_'..name,void,kind)
    end
    bind('via.GameObject','get_Valid',boolean,nil,false,'object_valid')
    bind('via.GameObject','get_Name','System.String')
    bind('via.GameObject','getComponent','via.Component','System.Type')
    bind('via.GameObject','createComponent','via.Component','System.Type')
    bind('via.Component','get_Valid',boolean,nil,false,'component_valid')
    bind('via.Component','get_GameObject','via.GameObject')
    bind('via.Component','destroy',void,'via.Component',true)
    bind('via.ResourceHolder','get_ResourcePath','System.String')
    bind(filter_type,'.ctor',void)
    for _,field in ipairs(filter_fields) do property(filter_type,field,'System.UInt32') end
    property('via.physics.CollidableBase','Enabled',boolean)
    property(controller_type,'Radius','System.Single')
    property(controller_type,'Height','System.Single')
    property(controller_type,'LocalOffsetPosition','via.vec3')
    property(controller_type,'FilterResource','via.physics.CollisionFilterResourceHolder')
    property(controller_type,'OverwritePosition',boolean)
    bind(controller_type,'overwriteFilterInfo',void,filter_type)
    bind(controller_type,'get_FilterInfo',filter_type)
    bind(controller_type,'warp',void)
    bind(controller_type,'get_SystemUpdateFrame','System.UInt32')
    bind(controller_type,'get_Position','via.vec3')
    bind(controller_type,'get_OriginalPosition','via.vec3')
    for _,kind in ipairs({'Ground','Wall','Ceiling'}) do
        bind(controller_type,'get_Num'..kind..'ContactPoints','System.Int32')
    end
    return api
end

local function address(object)
    if object and sdk.is_managed_object(object) then
        local id = object:get_address()
        if id and id ~= 0 then return id end
    end
end

local function same(a,b)
    local id = address(a)
    return id ~= nil and id == address(b)
end

local function typed(obj,class)
    return address(obj) and obj:get_type_definition():is_a(class)
end

local function finite(n)
    return type(n)=='number' and n > -math.huge and n < math.huge
end

local function vector(v)
    assert(v and finite(v.x) and finite(v.y) and finite(v.z),'invalid controller vector')
    return {x=v.x,y=v.y,z=v.z}
end

local function uint(n,limit)
    assert(math.type(n)=='integer' and n>=0 and n<=limit,'invalid controller integer')
    return n
end

local function filter_values(api,info)
    assert(typed(info,filter_type),'invalid collision filter')
    local values = {}
    for _,key in ipairs(filter_fields) do
        values[key] = uint(api['get_'..key]:call(info),0xffffffff)
    end
    return values
end

local function resource_path(api,holder)
    if holder==nil then return nil end
    assert(typed(holder,'via.physics.CollisionFilterResourceHolder'))
    local path = api.get_ResourcePath:call(holder)
    assert(type(path)=='string' and path~='','missing collision filter resource path')
    return path
end

-- current() resolves the active preview root, current native player and native
-- scene address. Comparing object names alone cannot establish ownership.
function M.attach(owner,player,current)
    if sdk.get_tdb_version()~=70 then return nil,'owned_physics_unsupported' end
    local supported,api = pcall(native_api)
    if not supported then return nil,'owned_physics_unsupported' end
    local source, owned, private_filter, component_type, scene, previous_frame
    local geometry, expected_filter, expected_path
    local creating, closed = false,false
    local handle = {}

    local function component(object)
        return api.getComponent:call(object,component_type)
    end

    local function attached()
        return typed(owned,controller_type) and not same(owned,source) and api.component_valid:call(owned)==true
            and api.object_valid:call(owner)==true
            and same(api.get_GameObject:call(owned),owner) and same(component(owner),owned)
    end

    local function valid_scope()
        local root_now, player_now, scene_now = current()
        return scene_now==scene and same(root_now,owner) and same(player_now,player)
            and not same(owner,player) and api.object_valid:call(owner)==true and api.object_valid:call(player)==true
            and same(component(player),source) and api.component_valid:call(source)==true
            and same(api.get_GameObject:call(source),player)
    end

    function handle:clear()
        if closed then return true end
        local ok = pcall(function()
            if not owned then return end
            assert(typed(owned,controller_type))
            local valid = api.component_valid:call(owned)
            if valid==false then return end
            assert(valid==true and address(owner) and attached(),'owned controller cleanup unconfirmed')
            -- A disabled component cannot keep solving while destroy is queued.
            pcall(api.set_Enabled.call,api.set_Enabled,owned,false)
            assert(api.get_Enabled:call(owned)==false and attached())
            api.destroy:call(nil,owned)
        end)
        if ok then
            closed=true
            owned, private_filter=nil,nil
        end
        return ok
    end

    local function writable()
        assert(valid_scope() and attached(),'controller ownership changed')
    end

    local function property(name,value)
        writable()
        api['set_'..name]:call(owned,value)
        return api['get_'..name]:call(owned)
    end

    local function verify_configuration()
        assert(api.get_Enabled:call(owned)==true and api.get_OverwritePosition:call(owned)==true)
        assert(api.get_Height:call(owned)==geometry.height and api.get_Radius:call(owned)==geometry.radius)
        local offset=vector(api.get_LocalOffsetPosition:call(owned))
        assert(offset.x==geometry.offset.x and offset.y==geometry.offset.y and offset.z==geometry.offset.z)
        assert(resource_path(api,api.get_FilterResource:call(owned))==expected_path)
        local actual=filter_values(api,api.get_FilterInfo:call(owned))
        for _,key in ipairs(filter_fields) do assert(actual[key]==expected_filter[key]) end
    end

    local function setup()
        assert(typed(owner,'via.GameObject') and typed(player,'via.GameObject') and not same(owner,player))
        assert(api.object_valid:call(owner)==true and api.object_valid:call(player)==true)
        assert(api.get_Name:call(owner)=='RE2CoopSoloPreview','foreign preview root')
        component_type=assert(sdk.typeof(controller_type))
        local root_now,player_now,scene_now=current()
        assert(same(root_now,owner) and same(player_now,player) and math.type(scene_now)=='integer' and scene_now~=0)
        scene=scene_now
        assert(component(owner)==nil,'preview root already has a controller')
        source=component(player)
        assert(typed(source,controller_type) and valid_scope() and api.get_Enabled:call(source)==true)
        local height,radius=api.get_Height:call(source),api.get_Radius:call(source)
        assert(finite(height) and height>0 and finite(radius) and radius>0,'invalid source capsule')
        local offset=api.get_LocalOffsetPosition:call(source)
        local coordinates=vector(offset)
        local resource=api.get_FilterResource:call(source)
        local path=resource_path(api,resource)
        local source_filter=api.get_FilterInfo:call(source)
        local values=filter_values(api,source_filter)
        geometry,expected_filter,expected_path={height=height,radius=radius,offset=coordinates},values,path
        private_filter=assert(sdk.create_instance(filter_type))
        assert(typed(private_filter,filter_type) and not same(private_filter,source_filter))
        private_filter:add_ref()
        api['.ctor']:call(private_filter)
        for _,key in ipairs(filter_fields) do
            api['set_'..key]:call(private_filter,values[key])
            assert(api['get_'..key]:call(private_filter)==values[key])
        end
        assert(valid_scope() and component(owner)==nil)
        creating=true
        owned=api.createComponent:call(owner,component_type)
        assert(attached(),'native controller creation identity unknown')
        creating=false
        assert(property('Enabled',false)==false)
        assert(property('Radius',radius)==radius)
        assert(property('Height',height)==height)
        local actual=vector(property('LocalOffsetPosition',offset))
        assert(actual.x==coordinates.x and actual.y==coordinates.y and actual.z==coordinates.z)
        assert(resource_path(api,property('FilterResource',resource))==path)
        writable()
        api.overwriteFilterInfo:call(owned,private_filter)
        local applied=filter_values(api,api.get_FilterInfo:call(owned))
        for _,key in ipairs(filter_fields) do assert(applied[key]==values[key]) end
        assert(property('OverwritePosition',true)==true)
        assert(property('Enabled',true)==true)
        writable()
        api.warp:call(owned)
        writable()
        verify_configuration()
        previous_frame=uint(api.get_SystemUpdateFrame:call(owned),0xffffffff)
    end

    local ok = pcall(setup)
    if not ok then
        if creating or not handle:clear() then return nil,cleanup_required end
        return nil,'owned_physics_setup_failed'
    end

    function handle:sample()
        if closed then return nil,'owned_physics_closed' end
        local valid,sample,reason = pcall(function()
            writable()
            local frame=uint(api.get_SystemUpdateFrame:call(owned),0xffffffff)
            local delta=(frame-previous_frame) & 0xffffffff
            assert(delta<0x80000000,'controller frame reset')
            verify_configuration()
            -- A new engine frame or a reported contact alone does not establish
            -- that the controller solved motion against the requested trajectory.
            local observation = {frame=frame, advanced=delta>0,
                position=vector(api.get_Position:call(owned)),
                original_position=vector(api.get_OriginalPosition:call(owned)),
                ground_contacts=uint(api.get_NumGroundContactPoints:call(owned),0x7fffffff),
                wall_contacts=uint(api.get_NumWallContactPoints:call(owned),0x7fffffff),
                ceiling_contacts=uint(api.get_NumCeilingContactPoints:call(owned),0x7fffffff)}
            if api.get_SystemUpdateFrame:call(owned)~=frame then return nil,'owned_physics_frame_changed' end
            writable()
            previous_frame=frame
            return observation
        end)
        if valid then return sample,reason end
        if not self:clear() then return nil,cleanup_required end
        return nil,'owned_physics_observation_lost'
    end
    return handle
end

return M
