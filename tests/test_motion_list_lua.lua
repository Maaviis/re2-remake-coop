-- Resources below are synthetic fixtures, not confirmed installed RE2 paths.
local types=dofile('tests/motion_identity_fixture.lua')
local script='reframework/autorun/re2_coop/motion_identity.lua'
local path='sectionroot/animation/player/pl10/motion/test_guest_run.motlist'
local function fixture()
    local f={now=100,count=0,slots={},loads=0,allocations=0,source_writes=0,resources=0}
    local function object(id,call) return {get_address=function() return id end,call=call} end
    function f.seed_bank(index,priority)
        local existing=object(500+index,function(_,name)
            if name=='get_Priority' or name=='get_Order' then return priority end
            error('existing native bank must only be read: '..name)
        end)
        f.slots[index]=existing;f.count=math.max(f.count,index+1)
        return existing
    end
    local native_holder=object(50,function(_,name)
        assert(name=='get_ResourcePath');return f.path or 'natives/stm/'..path..'.99'
    end)
    local bank=object(60,function(_,name)
        if name=='get_BankID' then return f.bank_id or 1000 end
        if name=='get_BankType' then return f.bank_type or 0x80000004 end
        if name=='get_TargetMotionList' then return native_holder end
        error('unexpected bank call:'..name)
    end)
    f.source=object(10,function(_,name,index,kind,id,info)
        if name:match('^set') or name=='setupMotionBank()' then
            f.source_writes=f.source_writes+1;error('local player motion must only be read')
        end
        if name=='getActiveMotionBankCount' then f.resources=f.resources+1;return f.active_count or 1 end
        if name=='getActiveMotionBank(System.UInt32)' then
            if index==1 and f.other_bank then return f.other_bank end
            return bank
        end
        assert(name=='getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)')
        assert(index==1000 and kind==-0x7ffffffc and id==160)
        info.name=f.clip_name or 'claire_run';return not f.lookup_miss
    end)
    f.owned=object(20,function(_,name,index,value,id,info)
        if name=='getActiveMotionBankCount' then return #(f.active_ids or {}) end
        if name=='getActiveMotionBank(System.UInt32)' then
            local bank_id=f.active_ids[index+1]
            return object(800+index,function(_,getter)
                if getter=='get_BankID' then return bank_id end
                if getter=='get_BankType' then return f.selected.bank_type end
                assert(getter=='get_TargetMotionList')
                return {call=function() return path:gsub('test_guest_run','competing') end}
            end)
        end
        if name=='getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)' then
            assert(info and math.type(id)=='integer' and value==-0x7ffffffc)
            f.alias_queries=(f.alias_queries or 0)+1
            if f.lookup_error then error('native failure') end
            if f.nil_result then return nil end
            if f.lookup_result~=nil then return f.lookup_result end
            return index==f.hidden_bank
        end
        if name=='getDynamicMotionBankCount' then return f.count end
        if name=='getDynamicMotionBank(System.Int32)' then
            if index<0 or index>=f.count then
                f.out_of_range=true
                error('native slot outside the current count')
            end
            return f.slots[index]
        end
        if name=='setDynamicMotionBankCount(System.Int32)' then
            if index<f.count then
                if f.ignore_shrink then return end
                for slot=index,f.count-1 do f.slots[slot]=nil end
            end
            f.count=index
            return
        end
        if name=='setDynamicMotionBank(System.Int32, via.motion.DynamicMotionBank)' then
            f.slots[index]=value
            if f.throw_after_slot then error('setter applied then raised') end
            return
        end
        assert(name=='setupMotionBank()')
        f.loads=f.loads+1
        if f.replace_on_setup then f.slots[0]=object(999) end
    end)
    local env=setmetatable({sdk={
        find_type_definition=function(owner) return types(owner,f.metadata) end,
        create_instance_global=function(owner)
            assert(owner=='via.motion.MotionInfo')
            return {call=function(self,name)
                if name=='.ctor()' then return end
                if name=='get_MotionName' then return self.name end
                assert(name=='get_MotionEndFrame');return 48
            end}
        end,
        create_instance=function(owner)
            assert(owner=='via.motion.DynamicMotionBank');f.allocations=f.allocations+1
            local obj=object(100+f.allocations,function(self,name,value)
                if name=='.ctor()' then self.initialized=true;return end
                if name=='get_MotionList' and self.MotionList and f.clone_holder then
                    local value=self.MotionList
                    return {get_address=function() return 9000 end,call=function(_,method)
                        assert(method=='get_ResourcePath');return f.wrong_readback_path or value.path end}
                end
                -- RE2 TDB70: Priority and Order access the same native int32.
                if name=='get_Priority' or name=='get_Order' then return self.priority_order end
                if name:match('^get_') then return self[name:sub(5)] end
                assert(self.initialized and name:match('^set_'))
                if name==f.ignore_bank_setter then return end
                if name=='set_Priority' or name=='set_Order' then
                    f[name..'_calls']=(f[name..'_calls'] or 0)+1
                    self.priority_order=value;return
                end
                self[name:sub(5)]=value
            end)
            function obj:add_ref() self.retained=true;return self end
            return obj
        end,
        create_resource=function(kind,value)
            assert(kind=='via.motion.MotionListResource' and value:match('%.motlist$'))
            f.resource_calls=(f.resource_calls or 0)+1
            if f.missing_resource then return nil end
            return {create_holder_global=function(_,holder)
                assert(holder=='via.motion.MotionListResourceHolder')
                return {path=value,get_address=function() return 200+f.resource_calls end,
                    call=function(_,method) assert(method=='get_ResourcePath');return value end}
            end}
        end,
    }},{__index=_G})
    f.api=assert(loadfile(script,'t',env))()
    f.selected={bank=1000,id=160,bank_type=0x80000004,name='claire_run',frame=12,end_frame=48,list=path}
    return f
end

local f=fixture()
do
    local x=fixture()
    x.active_ids={1000,0x70000000};x.hidden_bank=0x70000001
    local loader=x.api.new_list_loader(x.owned,x.source,'pl1000')
    local function motion(id,list)
        return {bank=1000,bank_type=x.selected.bank_type,id=id,list=list or path,name='native_clip_'..id}
    end
    local a,b=motion(160),motion(161)
    assert(loader:load(a) and x.slots[0].BankID>0x70000001,'colliding list imported on occupied bank')
    local alias=x.slots[0].BankID
    assert(loader:pending(a) and not loader:pending(b) and loader:finish(a,true))
    assert(loader:load(b) and x.slots[1].BankID~=alias and loader:finish(b,true))
    assert(loader:load(a) and x.count==2,'return to old verified alias allocated another slot')
    local changed=motion(160,path:gsub('test_guest_run','other_list'))
    assert(loader:load(changed) and x.slots[2].BankID~=alias and loader:finish(changed,false))
    assert(x.count==2 and loader:load(a) and x.source_writes==0)
    for _,v in ipairs({1,'false',true}) do
        x.lookup_result=v
        assert(not loader:load(motion(170+#tostring(v))) and x.count==2)
    end
    x.lookup_result=nil;x.lookup_error=true
    assert(not loader:load(motion(180)) and x.count==2 and x.resource_calls==3)
    x.lookup_error=false;x.nil_result=true
    assert(not loader:load(motion(181)) and x.count==2)
    local attempted=x.alias_queries
    assert(not loader:load(motion(181)) and x.alias_queries==attempted)
end
do
    local x=fixture();x.active_ids={1000}
    local loader=x.api.new_list_loader(x.owned,x.source,'pl1000')
    x.lookup_error=true
    assert(not loader:load(x.selected))
    x.lookup_error=false
    for id=1,7 do
        x.selected.id=id
        assert(loader:load(x.selected) and loader:finish(x.selected,true))
    end
    x.selected.id=8
    local loaded,_,why=loader:load(x.selected)
    assert(not loaded and why~='alias_cache_full' and x.resource_calls==7,
        'failed alias proof gained a new import budget')
end
do
    local x=fixture()
    local loader=x.api.new_list_loader(x.owned,x.source,'pl1000')
    local normal={bank=800,id=160,bank_type=x.selected.bank_type,list=path}
    assert(loader:load(normal) and loader:finish(normal,true))
    x.active_ids={1000}
    for id=1,7 do
        x.selected.id=id
        assert(loader:load(x.selected) and loader:finish(x.selected,true))
    end
    x.selected.id=8
    assert(loader:load(x.selected) and x.count==9,'mixed committed cache blocked verified rollover staging')
    assert(loader:finish(x.selected,false) and x.count==8 and not loader:load(x.selected))
    x.selected.id=9
    assert(loader:load(x.selected) and x.count==9)
    local committed,retire=loader:finish(x.selected,true)
    assert(committed and retire=='alias_cache_verified' and x.source_writes==0)
end
for _,lag in ipairs({'active','lookup','unknown'}) do
    local x=fixture();x.active_ids={1000}
    local loader=x.api.new_list_loader(x.owned,x.source,'pl1000')
    assert(loader:load(x.selected))
    local alias=x.slots[0].BankID
    if lag=='active' then x.active_ids[2]=alias
    elseif lag=='lookup' then x.hidden_bank=alias
    else x.nil_result=true end
    assert(not loader:finish(x.selected,false) and x.count==0 and loader:reserved(alias)
        and loader:unsafe(),'stale native alias was released after slot rollback: '..lag)
    x.selected.bank=alias;x.selected.list=nil
    assert(not loader:load(x.selected) and x.resource_calls==1 and x.source_writes==0)
end
do
    local high=fixture()
    local existing0,existing1=high.seed_bank(0,1000),high.seed_bank(1,-4)
    local imported=high.api.new_list_loader(high.owned,high.source,'pl1000')
    assert(imported:load(high.selected),
        'Priority/Order alias: writing append slot 2 overwrote required priority 1001')
    assert(high.count==3 and high.slots[0]==existing0 and high.slots[1]==existing1)
    assert(high.slots[2]:call('get_Priority')==1001 and high.slots[2]:call('get_Order')==1001,
        'appended bank must keep highest native priority + 1 in the shared field')
    assert(high.set_Priority_calls==1 and not high.set_Order_calls and high.source_writes==0)
    assert(imported:finish(high.selected,false) and high.count==2
        and high.slots[0]==existing0 and high.slots[1]==existing1 and high.loads==2,
        'rollback changed a preexisting native bank or the append slot')
    assert(existing0:call('get_Priority')==1000 and existing1:call('get_Priority')==-4)
end
do
    local edge=fixture();local existing=edge.seed_bank(0,0x7ffffffe)
    local imported=edge.api.new_list_loader(edge.owned,edge.source,'pl1000')
    assert(imported:load(edge.selected) and edge.slots[1]:call('get_Priority')==0x7fffffff,
        'highest representable new int32 priority was rejected or overwritten')
    assert(imported:finish(edge.selected,true))
    local extra={bank=1001,bank_type=5,list=path:gsub('test_guest_run','overflow')}
    assert(not imported:load(extra) and edge.count==2 and edge.slots[0]==existing
        and edge.resource_calls==1 and edge.allocations==1 and edge.source_writes==0,
        'int32 priority overflow reached resource allocation or changed existing slots')
end
for _,priority in ipairs({0x7fffffff,0x80000000,-0x80000001,1.5}) do
    local bad=fixture();local existing=bad.seed_bank(0,priority)
    local imported=bad.api.new_list_loader(bad.owned,bad.source,'pl1000')
    assert(not imported:load(bad.selected) and bad.count==1 and bad.slots[0]==existing
        and not bad.resource_calls and bad.allocations==0 and bad.source_writes==0,
        'invalid/overflowing native priority did not stop before creating resources')
end
do
    local negative=fixture();local existing=negative.seed_bank(0,-100)
    local imported=negative.api.new_list_loader(negative.owned,negative.source,'pl1000')
    assert(imported:load(negative.selected) and negative.slots[1]:call('get_Priority')==1
        and negative.slots[0]==existing and negative.source_writes==0,
        'negative native priority lost the existing max(0, priority)+1 policy')
end
assert(type(f.api.new_list_reader)=='function' and type(f.api.new_list_loader)=='function',
    'native selected motion-list transport and owned bank loader are missing')
assert(f.api.valid_list(path) and not f.api.valid_list(path..'.99'))
for _,bad in ipairs({'../'..path,path:gsub('pl10','pl20'),path:gsub('/motion/','/../'),
    path:gsub('/motion/','//motion/'),path:upper(),path:gsub('motlist','pfb'),path..'\0',('a'):rep(241)}) do
    assert(not f.api.valid_list(bad),'accepted noncanonical motion resource:'..bad)
end
local reader=f.api.new_list_reader(function() return f.now end)
assert(reader:read(f.source,f.selected)==path,'did not capture the actual selected native list')
f.path='sectionroot/animation/player/pl10/motion/replaced.motlist'
assert(reader:read(f.source,f.selected)==f.path,'same-tick native bank replacement exported the cached old resource')
f.now=101
assert(reader:read(f.source,f.selected)==f.path)
f.now=102;f.bank_type=5
assert(reader:read(f.source,f.selected)==nil,'another native bank type was treated as this clip')
f.bank_type=nil;f.now=103;f.clip_name='foreign_clip'
assert(reader:read(f.source,f.selected)==nil,'native name mismatch still exported a resource')
f.clip_name=nil;f.now=104;f.active_count=65
assert(reader:read(f.source,f.selected)==nil,'unbounded native-bank enumeration')
f.active_count=2;f.now=105
f.other_bank={get_address=function() return 61 end,call=function(_,name)
    if name=='get_BankID' then return 1000 end
    if name=='get_BankType' then return 0x80000004 end
    assert(name=='get_TargetMotionList')
    return {call=function(_,method) assert(method=='get_ResourcePath');return path end}
end}
assert(reader:read(f.source,f.selected)==nil,'ambiguous active resources were guessed')
f=fixture();reader=f.api.new_list_reader(function() return f.now end)
f.active_count=2
local competing=false
f.other_bank={get_address=function() return 61 end,call=function(_,name)
    if name=='get_BankID' then return competing and 1000 or 2000 end
    if name=='get_BankType' then return f.selected.bank_type end
    assert(name=='get_TargetMotionList')
    return {call=function() return path:gsub('test_guest_run','conflicting') end}
end}
assert(reader:read(f.source,f.selected)==path)
competing=true
assert(reader:read(f.source,f.selected)==nil,'same-tick second native bank bypassed unique-resource validation')

f=fixture();f.clone_holder=true
local equivalent=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(equivalent:load(f.selected),'different native holder for the same resource was rejected as unavailable')
assert(equivalent:finish(f.selected,false))
f=fixture();f.clone_holder=true;f.wrong_readback_path=path:gsub('test_guest_run','different_asset')
equivalent=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(not equivalent:load(f.selected) and f.count==0,'different underlying native asset passed readback')

f=fixture()
assert(not pcall(f.api.new_list_loader,f.source,f.source,'pl1000'),'local player motion accepted as owned receiver')
local loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
local loaded,added=loader:load(f.selected)
assert(loaded and added)
assert(type(loader.pending)=='function' and loader:pending(f.selected),
    'appended list was treated as committed before playback confirmation')
local first=f.slots[0]
assert(f.count==1 and f.loads==1 and first.retained and first.MotionList.path==path)
assert(first.OverwriteBankID==true and first.BankID==1000 and first.OverwriteBankType==true
    and first.BankType==0x80000004,'intrinsic list ID/type was used instead of verified sender identity')
local conflicting={bank=1000,id=161,bank_type=f.selected.bank_type,name='claire_walk',
    list=path:gsub('test_guest_run','test_guest_walk')}
assert(not loader:load(conflicting) and f.count==1 and f.resource_calls==1,
    'second list appended before the first was verified')
assert(not loader:finish(conflicting,true) and loader:pending(f.selected),'different resource confirmed the pending bank')
local same_resource={bank=1000,id=162,bank_type=f.selected.bank_type,name='claire_turn',list=path}
assert(loader:pending(same_resource) and loader:finish(same_resource,true) and not loader:pending(f.selected),
    'a verified clip change in the same resource could not complete the append')
assert(not loader:load(conflicting) and f.count==1 and f.slots[0]==first and f.resource_calls==1,
    'conflicting list replaced a previously verified bank')
assert(loader:load(f.selected) and f.count==1 and f.loads==1 and f.resource_calls==1,'reloaded a repeated resource')
for i=2,8 do
    local selected={bank=1000,id=160,bank_type=i,name='claire_run',list=path:gsub('test_guest_run','test_'..i)}
    assert(loader:load(selected) and loader:finish(selected,true))
end
assert(not loader:load({bank=1000,id=160,bank_type=9,name='claire_run',list=path:gsub('test_guest_run','ninth')}))
assert(f.count==8 and f.resource_calls==8,'resource budget exceeded')

f=fixture();loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(loader:load(f.selected))
assert(type(loader.finish)=='function' and loader:finish(f.selected,false) and not loader:pending(f.selected)
    and f.count==0 and f.loads==2,'a wrong unverified clip left an active bank installed')
assert(not loader:load(f.selected) and f.resource_calls==1,'rejected resource was retried')
assert(loader:load(conflicting) and loader:finish(conflicting,true) and f.count==1,
    'rolled-back bank prevented a different list from loading')

f=fixture();loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(loader:load(f.selected))
f.ignore_shrink=true
assert(not loader:finish(f.selected,false) and f.count==1,'failed resize falsely reported a clean rollback')
f.ignore_shrink=false
assert(not loader:load(conflicting) and not loader:finish(f.selected,false) and f.count==1,
    'writes continued after an unverified rollback')

f=fixture();loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(loader:load(f.selected) and loader:finish(f.selected,true))
local another_bank={bank=1000,bank_type=5,list=path}
assert(loader:load(another_bank))
f.count=0
assert(not loader:finish(another_bank,false) and not f.out_of_range,
    'rollback read a slot after its owning array was shrunk')

for _,setter in ipairs({'set_MotionList','set_BankType','set_OverwriteBankID','set_Priority'}) do
    f=fixture();f.ignore_bank_setter=setter
    loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
    assert(not loader:load(f.selected) and f.count==0 and f.loads==0,
        'bank with unapplied property was attached: '..setter)
end
f=fixture();f.replace_on_setup=true;loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(not loader:load(f.selected) and f.count==1 and f.slots[0]:get_address()==999,
    'setup replaced the appended slot or rollback touched a foreign slot')
assert(type(loader.unsafe)=='function' and loader:unsafe() and not loader:load(conflicting)
    and f.count==1 and f.resource_calls==1 and f.loads==1,
    'unrecoverable provisional append did not stop further resource writes')

f=fixture();loader=f.api.new_list_loader(f.owned,f.source,'pl0000')
assert(not loader:load(f.selected) and not f.resource_calls and f.count==0,'Claire resource loaded into Leon role')
f=fixture();f.count=64;loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(not loader:load(f.selected) and not f.resource_calls and f.count==64)
f=fixture();f.missing_resource=true;loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(not loader:load(f.selected) and f.count==0)
assert(not loader:load(f.selected) and f.resource_calls==1,'failed list loaded on every pose')
f=fixture();f.throw_after_slot=true;loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(not loader:load(f.selected) and f.count==0,'partial append not rolled back on owned motion')
f=fixture();loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(loader:load(f.selected));f.slots[0]={get_address=function() return 999 end}
assert(not loader:load(f.selected) and loader:unsafe(),'changed pending native slot was overwritten or trusted')
f=fixture();loader=f.api.new_list_loader(f.owned,f.source,'pl1000')
assert(loader:load(f.selected) and loader:finish(f.selected,true))
first=f.slots[0]
f.slots[0]={get_address=function() return 999 end}
assert(not loader:load(another_bank) and loader:unsafe(), 'foreign change to a committed native slot went unreported')
f.slots[0]=first
assert(not loader:load(another_bank) and f.count==1 and f.resource_calls==1 and f.loads==1,
    'writes resumed after a committed native slot changed')
f=fixture();f.metadata={get_TargetMotionList={returns='System.Object'}}
assert(not pcall(f.api.new_list_reader,function() return 100 end) and f.resources==0,
    'unsupported resource signature reached live getters')
print('Native selected motion list: identity, canonical paths, typed owned append, rollback and budgets passed')
