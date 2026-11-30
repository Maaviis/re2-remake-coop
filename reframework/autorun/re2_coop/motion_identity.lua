-- TDB 70 clip metadata for the scoped pose sender and owned avatar.
local M = {}
local bank_type_getter

local function checked_method(definition, signature, result_name, ...)
    local method = definition and definition:get_method(signature)
    assert(method and not method:is_static(), 'motion method unavailable: ' .. signature)
    local result, params = method:get_return_type(), method:get_param_types()
    local expected = {...}
    assert(result and result:get_full_name() == result_name and #params == #expected,
        'motion signature changed: ' .. signature)
    for index, name in ipairs(expected) do
        assert(params[index]:get_full_name() == name, 'motion signature changed: ' .. signature)
    end
    return method
end

local function resolve_bank_type_getter()
    return checked_method(sdk.find_type_definition('via.motion.MotionNodeCtrl'),
        'get_MotionBankType', 'System.UInt32')
end

function M.read_bank_type(node)
    if bank_type_getter == nil then
        local ok, method = pcall(resolve_bank_type_getter)
        bank_type_getter = ok and method or false
    end
    if not bank_type_getter then return nil end
    local ok, kind = pcall(bank_type_getter.call, bank_type_getter, node)
    if ok and math.type(kind) == 'integer' and kind >= 0 and kind <= 0xffffffff then return kind end
end

function M.new_lookup()
    local motion = sdk.find_type_definition('via.motion.Motion')
    local info_name = 'via.motion.MotionInfo'
    local info_type = sdk.find_type_definition(info_name)
    local ctor = checked_method(info_type, '.ctor()', 'System.Void')
    local name = checked_method(info_type, 'get_MotionName', 'System.String')
    local duration_ok, duration = pcall(checked_method, info_type, 'get_MotionEndFrame', 'System.Single')
    local default = checked_method(motion,
        'getMotionInfo(System.UInt32, System.UInt32, via.motion.MotionInfo)',
        'System.Boolean', 'System.UInt32', 'System.UInt32', info_name)
    local typed = checked_method(motion,
        'getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)',
        'System.Boolean', 'System.UInt32', 'System.Int32', 'System.UInt32', info_name)
    -- This reference is owned by Lua for the lifetime of the active avatar.
    local info = assert(sdk.create_instance_global(info_name))
    ctor:call(info)
    return {info=info, name=name, duration=duration_ok and duration or nil, default=default, typed=typed}
end

function M.read_clip(lookup, motion, bank, id, kind, force_typed)
    local found
    if kind == -1 and not force_typed then
        found = lookup.default:call(motion, bank, id, lookup.info)
    else
        found = lookup.typed:call(motion, bank, kind, id, lookup.info)
    end
    if found ~= true then return nil end
    local name = lookup.name:call(lookup.info)
    if not lookup.duration then return name end
    local ok, duration = pcall(lookup.duration.call, lookup.duration, lookup.info)
    return name, ok and duration or nil
end

local list_folders={pl00=true,pl10=true,common=true}
local function uint(value) return math.type(value)=='integer' and value>=0 and value<=0xffffffff end
function M.valid_list(path)
    if type(path)~='string' or #path>240 or path:find('//',1,true) then return false end
    local folder,tail=path:match('^sectionroot/animation/player/([a-z0-9_]+)/([a-z0-9_/]+)%.motlist$')
    return folder~=nil and list_folders[folder]==true and tail:sub(1,1)~='/' and tail:sub(-1)~='/'
end
function M.list_for_character(path,character)
    if not M.valid_list(path) then return false end
    local expected=({pl0000='pl00',pl1000='pl10'})[character]
    local folder=path:match('^sectionroot/animation/player/([^/]+)/')
    return expected~=nil and (folder==expected or folder=='common')
end
local function canonical_list(path)
    if type(path)~='string' then return nil end
    path=path:lower():gsub('\\','/'):gsub('^natives/stm/',''):gsub('%.%d+$','')
    if M.valid_list(path) then return path end
end
local function checked(owner,signature,result,...)
    return checked_method(sdk.find_type_definition(owner),signature,result,...)
end

-- Read the actual leaf resource of the selected source bank. No guessed paths.
function M.new_list_reader(clock)
    local count=checked('via.motion.Motion','getActiveMotionBankCount','System.UInt32')
    local at=checked('via.motion.Motion','getActiveMotionBank(System.UInt32)','via.motion.MotionBank','System.UInt32')
    local id=checked('via.motion.MotionBank','get_BankID','System.UInt32')
    local kind=checked('via.motion.MotionBank','get_BankType','System.UInt32')
    local target=checked('via.motion.MotionBank','get_TargetMotionList','via.motion.MotionListBaseResourceHolder')
    local path=checked('via.ResourceHolder','get_ResourcePath','System.String')
    local lookup=M.new_lookup()
    local cache
    local self={}
    function self:invalidate() cache=nil end
    function self:read(motion,selected)
        if type(selected)~='table' or not uint(selected.bank) or not uint(selected.id) or not uint(selected.bank_type) then return nil end
        local size=count:call(motion)
        if not uint(size) or size>64 then return nil end
        local now=clock()
        local key=table.concat({motion:get_address(),size,selected.bank,selected.id,selected.bank_type,selected.name},':')
        -- With several slots, another slot can acquire this identity without
        -- changing the count or the previously selected slot. Recheck uniqueness.
        if size==1 and cache and cache.key==key and now>=cache.at and now-cache.at<1 then
            if not cache.path then return nil end
            local bank=at:call(motion,cache.index)
            if bank and bank:get_address()==cache.address and id:call(bank)==selected.bank
                and kind:call(bank)==selected.bank_type then
                local holder=target:call(bank)
                if holder and canonical_list(path:call(holder))==cache.path then return cache.path end
            end
        end
        cache={key=key,at=now}
        local signed=selected.bank_type>0x7fffffff and selected.bank_type-0x100000000 or selected.bank_type
        if M.read_clip(lookup,motion,selected.bank,selected.id,signed,true)~=selected.name then return nil end
        local found,found_at,found_address
        for index=0,size-1 do
            local bank=at:call(motion,index)
            if bank and id:call(bank)==selected.bank and kind:call(bank)==selected.bank_type then
                local holder=target:call(bank)
                local value=holder and canonical_list(path:call(holder))
                if not value or found and found~=value then return nil end
                found,found_at,found_address=value,index,bank:get_address()
            end
        end
        if not found or count:call(motion)~=size then return nil end
        local bank=at:call(motion,found_at)
        if not bank or bank:get_address()~=found_address or id:call(bank)~=selected.bank
            or kind:call(bank)~=selected.bank_type then return nil end
        local holder=target:call(bank)
        if not holder or canonical_list(path:call(holder))~=found then return nil end
        cache.path,cache.index,cache.address=found,found_at,found_address
        return found
    end
    return self
end

-- Append only to the receiver's owned visual Motion, never the local Player.
-- Native clip metadata and the played node still have to confirm the animation.
function M.new_list_loader(owned,source,character)
    assert(owned:get_address()~=source:get_address(),'motion_list_local_player')
    local expected=({pl0000='pl00',pl1000='pl10'})[character]
    assert(expected,'motion_list_character')
    local motion,base,dynamic='via.motion.Motion','via.motion.DynamicMotionBankBase','via.motion.DynamicMotionBank'
    local count=checked(motion,'getDynamicMotionBankCount','System.Int32')
    local get=checked(motion,'getDynamicMotionBank(System.Int32)',dynamic,'System.Int32')
    local resize=checked(motion,'setDynamicMotionBankCount(System.Int32)','System.Void','System.Int32')
    local set=checked(motion,'setDynamicMotionBank(System.Int32, via.motion.DynamicMotionBank)','System.Void','System.Int32',dynamic)
    local setup=checked(motion,'setupMotionBank()','System.Void')
    local priority=checked(base,'get_Priority','System.Int32')
    local ctor=checked(dynamic,'.ctor()','System.Void')
    local holder_type='via.motion.MotionListResourceHolder'
    local get_list=checked(dynamic,'get_MotionList',holder_type)
    local set_list=checked(dynamic,'set_MotionList','System.Void',holder_type)
    local resource_path=checked('via.ResourceHolder','get_ResourcePath','System.String')
    local active_count=checked(motion,'getActiveMotionBankCount','System.UInt32')
    local active_at=checked(motion,'getActiveMotionBank(System.UInt32)','via.motion.MotionBank','System.UInt32')
    local active_id=checked('via.motion.MotionBank','get_BankID','System.UInt32')
    local active_type=checked('via.motion.MotionBank','get_BankType','System.UInt32')
    local active_list=checked('via.motion.MotionBank','get_TargetMotionList','via.motion.MotionListBaseResourceHolder')
    local properties={{'OverwriteBankID','System.Boolean'},{'BankID','System.UInt32'},
        {'OverwriteBankType','System.Boolean'},{'BankType','System.UInt32'},
        {'Priority','System.Int32'}} -- TDB70 Order aliases Priority; the array slot is set separately.
    local accessors={}
    for index,property in ipairs(properties) do
        local name,typ=property[1],property[2]
        accessors[index]={get=checked(base,'get_'..name,typ),set=checked(base,'set_'..name,'System.Void',typ)}
    end
    local attempted,committed,entries,attempt_count={},{},{},0
    local pending,disabled
    local rollover_attempts=0
    local aliases,lookup={}
    local self={}

    local function bank_key(selected)
        if type(selected)=='table' and uint(selected.bank) and uint(selected.bank_type) then
            return selected.bank..':'..selected.bank_type
        end
    end

    local function clip_key(selected)
        return selected.list..':'..bank_key(selected)..':'..selected.id
    end

    function self:alias_for(selected)
        if selected.list and uint(selected.id) and bank_key(selected) then
            local entry=aliases[clip_key(selected)]
            return entry and entry.alias
        end
    end

    function self:reserved(bank)
        for _,entry in pairs(aliases) do
            if entry.alias==bank then return true end
        end
        return false
    end

    local function inspect_banks(selected)
        local size=active_count:call(owned)
        if not uint(size) or size>64 then return end
        local occupied,collision={},false
        for index=0,size-1 do
            local bank=active_at:call(owned,index)
            if not bank then return end
            local id=active_id:call(bank)
            if not uint(id) then return end
            occupied[id]=true
            if id==selected.bank and active_type:call(bank)==selected.bank_type then
                local holder=active_list:call(bank)
                local path=holder and canonical_list(resource_path:call(holder))
                if path and path~=selected.list then collision=true end
            end
        end
        if active_count:call(owned)==size then return occupied,collision,size end
    end

    -- An alias belongs to one proved clip. The engine can resolve a direct clip
    -- outside its active banks, so only an explicit false before attachment
    -- proves absence for this exact ID, type and clip on this owned Motion.
    local function typed_alias_lookup(id,bank_type,clip)
        lookup=lookup or M.new_lookup()
        local kind=bank_type
        if kind>0x7fffffff then kind=kind-0x100000000 end
        return lookup.typed:call(owned,id,kind,clip,lookup.info)
    end

    local function free_alias(occupied,selected)
        for candidate=0x70000000,0x7000003f do
            if candidate~=selected.bank and not occupied[candidate] and not self:reserved(candidate) then
                local found=typed_alias_lookup(candidate,selected.bank_type,selected.id)
                if found==false then return candidate end
                if found~=true then return end
            end
        end
    end

    local function same_object(actual,expected_object)
        return actual~=nil and actual:get_address()==expected_object:get_address()
    end

    local function entries_unchanged()
        for _,entry in ipairs(entries) do
            if not same_object(get:call(owned,entry.index),entry.bank) then return false end
        end
        return true
    end

    local function slot_attached(entry)
        return count:call(owned)==entry.index+1 and same_object(get:call(owned,entry.index),entry.bank)
            and entries_unchanged()
    end

    local function rollback(entry,partial)
        local size=count:call(owned)
        if partial and size==entry.index and not entry.setup_attempted then return entries_unchanged() end
        if size~=entry.index+1 or not entries_unchanged() then return false end
        local current=get:call(owned,entry.index)
        if not (same_object(current,entry.bank) or partial and not current and not entry.setup_attempted) then
            return false
        end
        -- A native setter can raise after taking effect. Inspect the count before setup.
        pcall(resize.call,resize,owned,entry.index)
        if count:call(owned)~=entry.index or not entries_unchanged() then return false end
        setup:call(owned)
        return count:call(owned)==entry.index and entries_unchanged()
    end

    local function undo(entry,partial)
        local ok,restored=pcall(rollback,entry,partial)
        if ok and restored and entry.alias then
            ok,restored=pcall(function()
                local occupied=inspect_banks({})
                return occupied~=nil and not occupied[entry.alias]
                    and typed_alias_lookup(entry.alias,entry.bank_type,entry.id)==false
            end)
        end
        if ok and restored then
            if entry.alias then aliases[entry.key]=nil end
            pending=nil
            return true
        end
        -- Retain the native references until the owned object is destroyed.
        disabled=true
        return false
    end

    function self:pending(selected)
        return pending~=nil and pending.source_key==bank_key(selected) and pending.path==selected.list
            and (not pending.alias or pending.id==selected.id)
    end

    function self:unsafe()
        return disabled==true
    end

    function self:finish(selected,accepted)
        if disabled or type(accepted)~='boolean' or not self:pending(selected) then return false end
        if not accepted then return undo(pending,false) end
        local ok,attached=pcall(slot_attached,pending)
        if not ok or not attached then
            disabled=true
            return false
        end
        if pending.rollover then
            -- The caller has confirmed the resource and played node. This ninth
            -- slot remains provisional until the old owned avatar is destroyed.
            return true,'alias_cache_verified'
        end
        committed[pending.key]=pending
        entries[#entries+1]=pending
        pending=nil
        return true
    end

    local function new_bank(selected,size,alias)
        local max_priority=0
        for index=0,size-1 do
            local bank=get:call(owned,index)
            if bank then
                local value=priority:call(bank)
                if math.type(value)~='integer' or value< -0x80000000 or value>=0x7fffffff then return nil end
                max_priority=math.max(max_priority,value)
            end
        end
        local resource=sdk.create_resource('via.motion.MotionListResource',selected.list)
        local holder=resource and resource:create_holder_global(holder_type)
        if not holder then return nil end
        local bank=assert(sdk.create_instance(dynamic))
        bank:add_ref()
        ctor:call(bank)
        set_list:call(bank,holder)
        -- Resource holders can be distinct native objects for the same asset.
        -- Validate the actual stored resource, not the wrapper object's address.
        local stored=get_list:call(bank)
        if not stored or canonical_list(resource_path:call(holder))~=selected.list
            or canonical_list(resource_path:call(stored))~=selected.list then return nil end
        local values={true,alias or selected.bank,true,selected.bank_type,max_priority+1}
        for index,property in ipairs(accessors) do
            property.set:call(bank,values[index])
        end
        for index,property in ipairs(accessors) do
            if property.get:call(bank)~=values[index] then return nil end
        end
        return bank,holder
    end

    local function attach(entry)
        assert(count:call(owned)==entry.index and entries_unchanged())
        resize:call(owned,entry.index+1)
        assert(count:call(owned)==entry.index+1 and not get:call(owned,entry.index))
        set:call(owned,entry.index,entry.bank)
        assert(slot_attached(entry))
        entry.setup_attempted=true
        setup:call(owned)
        assert(slot_attached(entry))
    end

    local function read_owned_size()
        local size=count:call(owned)
        local last=entries[#entries]
        if last and (size~=last.index+1 or not entries_unchanged()) then return nil end
        return size
    end

    function self:owns_aliases()
        if disabled then return false end
        if not next(aliases) then return true end
        local ok,owned_slots=pcall(function()
            if pending then return slot_attached(pending) end
            return read_owned_size()~=nil
        end)
        if not ok or not owned_slots then disabled=true;return false end
        return true
    end

    function self:load(selected)
        local identity=bank_key(selected)
        if disabled or not identity or not M.valid_list(selected.list) then return false end
        local folder=selected.list:match('^sectionroot/animation/player/([^/]+)/')
        if folder~=expected and folder~='common' then return false end
        if pending then
            local checked,attached=pcall(slot_attached,pending)
            if not checked or not attached then
                disabled=true
                return false
            end
            return self:pending(selected),false
        end
        local checked,size=pcall(read_owned_size)
        if not checked or size==nil then
            disabled=#entries>0
            return false
        end
        if not uint(size) or size>64 or self:reserved(selected.bank) then return false end
        local mapped=self:alias_for(selected)
        if mapped then return true,false end
        local previous=committed[identity]
        if previous and previous.path==selected.list then return true,false end
        local ok,occupied,collision,active_size=pcall(inspect_banks,selected)
        if not ok or not occupied then return false end
        if previous and not collision then return false end
        local key=identity
        if collision then
            if not uint(selected.id) then return false end
            key=clip_key(selected)
        end
        local attempt=selected.list..':'..key
        if attempted[attempt] or size>=64 or collision and active_size>=64 then return false end
        -- Eight successful imports may test one provisional successor at a
        -- time. Failed successors keep the verified avatar and are never
        -- repeated. Bound distinct rollover trials like the initial budget.
        local rollover=attempt_count==8 and #entries==8 and collision
        if rollover then
            if rollover_attempts>=8 then return false end
            rollover_attempts=rollover_attempts+1
        else
            if attempt_count>=8 then return false end
            attempt_count=attempt_count+1
        end
        attempted[attempt]=true
        local alias
        if collision then
            local readable
            readable,alias=pcall(free_alias,occupied,selected)
            if not readable or not alias then return false end
        end
        local ok,bank,holder=pcall(new_bank,selected,size,alias)
        if not ok or not bank then return false end
        pending={key=key,source_key=identity,path=selected.list,index=size,bank=bank,holder=holder,
            alias=alias,id=selected.id,bank_type=selected.bank_type,rollover=rollover}
        if alias then aliases[key]=pending end
        if not pcall(attach,pending) then
            undo(pending,true)
            return false
        end
        return true,true
    end
    return self
end

return M
