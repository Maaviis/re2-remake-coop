local physics = dofile('reframework/autorun/re2_coop/owned_character_controller.lua')
local cc = 'via.physics.CharacterController'
local filter = 'via.physics.FilterInfo'
local holder = 'via.physics.CollisionFilterResourceHolder'
-- Method signatures from the installed RE2 TDB70 (parameter names omitted).
local tdb = [[
[via.GameObject]
via.Component createComponent(System.Type)
via.Component getComponent(System.Type)
System.String get_Name()
System.Boolean get_Valid()
[via.Component]
static System.Void destroy(via.Component)
via.GameObject get_GameObject()
System.Boolean get_Valid()
[via.ResourceHolder]
System.String get_ResourcePath()
[via.physics.CollidableBase]
System.Boolean get_Enabled()
System.Void set_Enabled(System.Boolean)
[via.physics.CharacterController]
System.Void overwriteFilterInfo(via.physics.FilterInfo)
System.Void warp()
System.UInt32 get_SystemUpdateFrame()
System.Boolean get_OverwritePosition()
System.Void set_OverwritePosition(System.Boolean)
via.vec3 get_Position()
via.vec3 get_OriginalPosition()
via.vec3 get_LocalOffsetPosition()
System.Void set_LocalOffsetPosition(via.vec3)
System.Single get_Height()
System.Void set_Height(System.Single)
System.Single get_Radius()
System.Void set_Radius(System.Single)
System.Int32 get_NumGroundContactPoints()
System.Int32 get_NumWallContactPoints()
System.Int32 get_NumCeilingContactPoints()
via.physics.CollisionFilterResourceHolder get_FilterResource()
System.Void set_FilterResource(via.physics.CollisionFilterResourceHolder)
via.physics.FilterInfo get_FilterInfo()
[via.physics.FilterInfo]
System.UInt32 get_Layer()
System.Void set_Layer(System.UInt32)
System.UInt32 get_Group()
System.Void set_Group(System.UInt32)
System.UInt32 get_SubGroup()
System.Void set_SubGroup(System.UInt32)
System.UInt32 get_IgnoreSubGroup()
System.Void set_IgnoreSubGroup(System.UInt32)
System.UInt32 get_MaskBits()
System.Void set_MaskBits(System.UInt32)
System.Void .ctor()
]]
local definitions, methods = {}
for line in tdb:gmatch('[^\n]+') do
    local kind=line:match('^%[(.+)%]$')
    if kind then
        methods={}
        definitions[kind]=methods
    else
        local static=line:sub(1,7)=='static '
        local result,signature=line:gsub('^static ',''):match('^(%S+) (%S+)$')
        methods[signature]={result=result,parameter=signature:match('%(([^%)]+)%)'),static=static}
    end
end
local function typename(name)
    return {get_full_name=function() return name end}
end
local function fixture()
    local f = {scene=90, creates=0, destroys=0, writes=0, allocations=0, events={}}
    local sequence = 0
    local function object(class, properties)
        sequence = sequence + 1
        local obj = {class=class, id=sequence, data=properties or {}}
        function obj:get_address() return self.id end
        function obj:get_type_definition()
            return {get_full_name=function() return class end,
                is_a=function(_, name) return class==name or class==holder and name=='via.ResourceHolder' end}
        end
        function obj:add_ref() return self end
        return obj
    end
    local function filter_info(values, readonly)
        local obj = object(filter,values)
        function obj:call(method, value)
            if method=='.ctor()' then return end
            local key = method:match('^get_(%w+)')
            if key then return assert(self.data[key]) end
            assert(not readonly, 'source filter was modified')
            self.data[assert(method:match('^set_(%w+)'))] = value
        end
        return obj
    end
    f.filter = filter_info({Group=11, SubGroup=2, IgnoreSubGroup=1, Layer=6, MaskBits=0x80000001},true)
    local function resource(path)
        local h = object(holder)
        function h:call(name) assert(name:match('^get_ResourcePath')); return path end
        return h
    end
    f.resource = resource('fixture/player-filter')
    local function controller(owner, readonly)
        local obj=object(cc,{Valid=true, Height=1.3, Radius=0.31, LocalOffsetPosition={x=0,y=0.12,z=0},
            Enabled=true, FilterInfo=f.filter, FilterResource=f.resource, GameObject=owner,
            OverwritePosition=false, SystemUpdateFrame=30, Position={x=1,y=0,z=2},
            OriginalPosition={x=1,y=0,z=2}, NumWallContactPoints=0, NumGroundContactPoints=0,
            NumCeilingContactPoints=0})
        function obj:call(method, value)
            local key=method:match('^get_(%w+)')
            if key then
                if key=='Valid' and not readonly and f.throw_valid then error('validity unavailable') end
                if key=='NumCeilingContactPoints' and f.change_scene_during_sample then f.scene=91 end
                return self.data[key]
            end
            assert(not readonly,'local controller was modified')
            f.writes=f.writes+1
            f.events[#f.events+1]=method:match('^[^%(]+')
            if method:match('^warp') then
                if f.reset_filter then self.data.FilterInfo=filter_info({Layer=7,Group=11,SubGroup=2,IgnoreSubGroup=1,MaskBits=0x80000001}) end
                return
            end
            if method:match('^overwriteFilterInfo') then
                assert(value~=f.filter and value.data.MaskBits==0x80000001)
                self.data.FilterInfo=value
                return
            end
            key=assert(method:match('^set_(%w+)'))
            if key=='FilterResource' then
                self.data[key]=resource(f.bad_resource and 'fixture/other' or value:call('get_ResourcePath'))
            else self.data[key]=value end
            if key==f.fail_set then error('setter failed after mutation') end
        end
        return obj
    end
    f.root, f.player=object('via.GameObject'),object('via.GameObject')
    f.source=controller(f.player,true)
    f.player.controller=f.source
    function f.player:call(method, kind)
        if method:match('^get_Valid') then return not self.dead end
        assert(method=='getComponent(System.Type)' and kind==cc,'source object must only be read')
        return self.controller
    end
    function f.root:call(method, kind)
        if method:match('^get_Valid') then return not self.dead end
        if method:match('^get_Name') then return 'RE2CoopSoloPreview' end
        assert(kind==cc)
        if method=='getComponent(System.Type)' then return self.controller end
        assert(method=='createComponent(System.Type)' and not self.controller)
        f.creates=f.creates+1
        self.controller=f.alias and f.source or controller(self,false)
        if f.partial_create then error('native create failed after attachment') end
        return self.controller
    end
    sdk={get_tdb_version=function() return 70 end, typeof=function(kind) return kind end,
        is_managed_object=function(o) return o and o.id and not o.dead end,
        create_instance=function(kind) assert(kind==filter);f.allocations=f.allocations+1;return filter_info({}) end,
        find_type_definition=function(kind)
            return {get_method=function(_,method)
                local signature=assert(definitions[kind])[method]
                if not signature or f.missing==method then return nil end
                return {is_static=function() return signature.static or f.static==method end,
                    get_declaring_type=function() return typename(f.wrong_owner==method and 'via.Behavior' or kind) end,
                    get_param_types=function()
                        if f.wrong_parameter==method then return {typename('System.UInt64')} end
                        return signature.parameter and {typename(signature.parameter)} or {}
                    end,
                    get_return_type=function() return typename(f.wrong_return==method and 'System.UInt64' or signature.result) end,
                    call=function(_,receiver,component)
                    if not signature.static then return receiver:call(method,component) end
                    assert(receiver==nil and component~=f.source and component==f.root.controller)
                    if f.fail_destroy then error('destroy failed') end
                    f.destroys=f.destroys+1
                    f.root.controller=nil
                    component.dead=true
                end}
            end}
        end}
    f.current=function() return f.root,f.player,f.scene end
    function f:attach() return physics.attach(self.root,self.player,self.current) end
    return f
end

for _,kind in ipairs({'unknown_valid','throw_valid'}) do
    local f=fixture()
    local h=assert(f:attach())
    local writes=f.writes
    if kind=='unknown_valid' then f.root.controller.data.Valid=nil else f.throw_valid=true end
    local sample,reason=h:sample()
    assert(not sample and reason=='owned_physics_root_cleanup_required' and not h:clear(),kind)
    assert(f.writes==writes and f.destroys==0,'uncertain validity modified or discarded the native component')
end

for _,fault in ipairs({
    {'wrong_parameter','set_MaskBits(System.UInt32)'}, {'static','get_Height()'},
    {'missing','get_NumCeilingContactPoints()'}, {'wrong_return','destroy(via.Component)'},
    {'wrong_parameter','createComponent(System.Type)'}, {'static','.ctor()'},
    {'wrong_return','get_Valid()'}, {'missing','get_ResourcePath()'}, {'wrong_owner','get_GameObject()'},
}) do
    local f=fixture()
    f[fault[1]]=fault[2]
    local h,reason=f:attach()
    assert(not h and reason=='owned_physics_unsupported',fault[2])
    assert(f.allocations==0 and f.creates==0 and f.writes==0,'unexpected allocation or write on bad ABI')
end

do
    local f=fixture()
    f.reset_filter=true
    assert(not f:attach() and f.destroys==1,'warp replaced configured filter')
end

do
    local f=fixture()
    f.fail_set='Enabled'
    assert(not f:attach() and f.destroys==1,'partial disable must still destroy the owned component')
end

do
    local f=fixture()
    local h=assert(f:attach())
    f.root.controller.data.Radius=0.02
    f.root.controller.data.SystemUpdateFrame=31
    assert(not h:sample() and f.destroys==1,'solver changed capsule while enabled')
end

do
    local f=fixture()
    local h=assert(f:attach())
    f.root.controller.data.Valid=false
    local writes=f.writes
    assert(not h:sample() and f.writes==writes,'stale component must never be mutated')
end

do
    local f=fixture()
    local h=assert(f:attach())
    local c=f.root.controller
    assert(c~=f.source and c.data.Enabled and c.data.OverwritePosition)
    assert(c.data.FilterResource~=f.resource and c.data.FilterInfo~=f.filter)
    assert(f.events[1]=='set_Enabled' and f.events[#f.events]=='warp')
    local s=assert(h:sample())
    assert(s.frame==30 and s.advanced==false and s.wall_contacts==0)
    c.data.SystemUpdateFrame=31
    c.data.NumWallContactPoints=1
    c.data.Position={x=1.2,y=0,z=2}
    c.data.OriginalPosition={x=1.7,y=0,z=2}
    s=assert(h:sample())
    assert(s.advanced and s.wall_contacts==1 and s.position.x==1.2 and s.original_position.x==1.7)
    assert(not assert(h:sample()).advanced and f.destroys==0)
    assert(h:clear() and h:clear() and f.destroys==1)
end

for _,kind in ipairs({'existing','invalid_size','alias','partial_create','bad_resource','fail_set','foreign_owner','scene'}) do
    local f=fixture()
    if kind=='existing' then f.root.controller=f.source
    elseif kind=='invalid_size' then f.source.data.Radius=0/0
    elseif kind=='foreign_owner' then f.source.data.GameObject=f.root
    elseif kind=='scene' then f.scene=nil
    elseif kind=='fail_set' then f.fail_set='Height'
    else f[kind]=true end
    local h,reason=f:attach()
    assert(not h and type(reason)=='string',kind)
    if kind=='alias' or kind=='existing' then assert(f.writes==0 and f.destroys==0,kind)
    elseif kind=='bad_resource' or kind=='fail_set' then assert(f.destroys==1,kind)
    elseif kind=='partial_create' then assert(reason=='owned_physics_root_cleanup_required' and f.destroys==0)
    else assert(f.creates==0 and f.writes==0,kind) end
end

for _,kind in ipairs({'scene','source','replaced','invalid_frame','failure','late_scene'}) do
    local f=fixture()
    local h=assert(f:attach())
    if kind=='scene' then f.scene=91
    elseif kind=='source' then f.player.controller=nil
    elseif kind=='replaced' then f.root.controller=f.source
    elseif kind=='invalid_frame' then f.root.controller.data.SystemUpdateFrame=29
    elseif kind=='late_scene' then f.change_scene_during_sample=true
    else f.fail_destroy=true;f.player.controller=nil end
    local s,reason=h:sample()
    assert(not s and type(reason)=='string',kind)
    if kind=='replaced' then
        assert(reason=='owned_physics_root_cleanup_required' and not h:clear() and f.destroys==0,
            'slot replacement leaves the old active controller unaccounted for')
    elseif kind=='failure' then
        assert(reason=='owned_physics_root_cleanup_required')
        f.fail_destroy=false
        assert(h:clear() and f.destroys==1)
    else assert(f.destroys==1,kind) end
end
