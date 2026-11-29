local native_types = dofile('tests/motion_identity_fixture.lua')
local script = 'reframework/autorun/re2_coop/motion_identity.lua'
local typed_lookup = 'getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)'
local default_lookup = 'getMotionInfo(System.UInt32, System.UInt32, via.motion.MotionInfo)'

local function fixture(override)
    local f = {metadata_reads=0, node_reads=0, allocations=0, constructors=0}
    f.node={call=function(_, method)
        assert(method=='get_MotionBankType')
        f.node_reads=f.node_reads+1
        if f.node_failure then error('node unavailable') end
        return 0x80000004
    end}
    f.motion={call=function(_, method, bank, kind, id, info)
        if method==default_lookup then info, id, kind = id, kind, -1 end
        assert((method==typed_lookup or method==default_lookup) and bank==1000 and id==160 and info.ready)
        info.name=method==default_lookup and 'default_idle' or kind==-1 and 'typed_all_bits' or 'typed_idle'
        info.end_frame=kind==-1 and 68 or 132
        if kind ~= -1 then assert(kind==-0x7ffffffc) end
        return not f.lookup_miss
    end}
    local env = setmetatable({sdk={
        find_type_definition=function(owner)
            f.metadata_reads=f.metadata_reads+1
            return native_types(owner, override)
        end,
        create_instance_global=function(owner)
            assert(owner=='via.motion.MotionInfo')
            f.allocations=f.allocations+1
            return {call=function(self, name)
                if name=='.ctor()' then
                    f.constructors=f.constructors+1
                    self.ready=true
                else
                    if name=='get_MotionEndFrame' then
                        if f.duration_failure then error('duration unavailable') end
                        return self.end_frame
                    end
                    assert(name=='get_MotionName')
                    return self.name
                end
            end}
        end,
    }}, {__index=_G})
    f.identity = assert(loadfile(script, 't', env))()
    return f
end

do
    local f=fixture()
    assert(f.identity.read_bank_type(f.node)==0x80000004)
    f.node_failure=true
    assert(f.identity.read_bank_type(f.node)==nil and f.node_reads==2 and f.metadata_reads==1,
        'a native node read failure must leave the optional type unknown without rereading metadata')
    local lookup=f.identity.new_lookup()
    local name, duration=f.identity.read_clip(lookup, f.motion, 1000, 160, -0x7ffffffc)
    assert(name=='typed_idle' and duration==132)
    name, duration=f.identity.read_clip(lookup, f.motion, 1000, 160, -1)
    assert(name=='default_idle' and duration==68)
    name= f.identity.read_clip(lookup,f.motion,1000,160,-1,true)
    assert(name=='typed_all_bits','UInt32 0xffffffff type used the untyped default lookup')
    f.lookup_miss=true
    name, duration=f.identity.read_clip(lookup, f.motion, 1000, 160, -1)
    assert(name==nil and duration==nil and f.allocations==1 and f.constructors==1,
        'a negative native lookup must not reuse a prior MotionInfo result')
end

do
    local f=fixture({get_MotionEndFrame={returns='System.UInt32'}})
    local lookup=f.identity.new_lookup()
    local name, duration=f.identity.read_clip(lookup, f.motion, 1000, 160, -1)
    assert(name=='default_idle' and duration==nil, 'an incompatible duration getter must preserve clip resolution')

    f=fixture()
    f.duration_failure=true
    lookup=f.identity.new_lookup()
    name, duration=f.identity.read_clip(lookup, f.motion, 1000, 160, -1)
    assert(name=='default_idle' and duration==nil, 'a failing duration getter must preserve clip resolution')
end

for _, override in ipairs({{returns='System.Int32'}, {params={'System.UInt32'}}, {static=true}, {missing=true}}) do
    local f=fixture({get_MotionBankType=override})
    assert(f.identity.read_bank_type(f.node)==nil and f.identity.read_bank_type(f.node)==nil
        and f.metadata_reads==1 and f.node_reads==0, 'an incompatible bank-type getter must remain unused')
end

for _, override in ipairs({
    {['.ctor()']={static=true}},
    {get_MotionName={returns='System.Object'}},
    {[typed_lookup]={params={'System.UInt32', 'System.UInt32', 'System.Int32', 'via.motion.MotionInfo'}}},
    {[default_lookup]={returns='System.Int32'}},
}) do
    local f=fixture(override)
    assert(not pcall(f.identity.new_lookup) and f.allocations==0 and f.constructors==0,
        'all MotionInfo signatures must be verified before a native allocation')
end

print('Native motion identity: typed metadata, guarded calls and Lua-tracked lookup passed')
