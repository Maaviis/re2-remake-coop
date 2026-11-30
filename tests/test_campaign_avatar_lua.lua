local script = 'reframework/autorun/re2_coop/campaign_avatar.lua'
local native_motion_type = dofile('tests/motion_identity_fixture.lua')
local exact = 'pl00_0160_KFF_Gazing_Idle_F_Loop'
local stock_idle = 'pl00_0160_OFF_Gazing_Idle_F_Loop'

local function fixture(scenario, preview)
    local f = {now=100, clock=1, ready=true, drawn=true, created=0, destroyed=0, changes=0, paths={}, banks={},
        parts={}, parts_ready=true, removed_parts=0}
    local resource, joints, dynamic_holder, list_holder = {}, {}, {}, {}
    local bank_type = {is_a=function(_, definition) return definition==f.bank_definition end}
    f.bank_settings={
        {Priority=-3, Order=7, OverwriteBankID=true, BankID=2300,
            OverwriteBankType=true, BankType=0x80000010, OverwriteBankTypeMaskBit=true, BankTypeMaskBit=0x80000000},
        {Priority=8, Order=-2, OverwriteBankID=false, BankID=811,
            OverwriteBankType=true, BankType=4, OverwriteBankTypeMaskBit=false, BankTypeMaskBit=15},
    }
    local function source_bank(index)
        return {get_address=function() return 90+index end, get_type_definition=function() return bank_type end,
            call=function(_, name)
            if name=='get_MotionBank' then return dynamic_holder end
            if name=='get_MotionList' then return list_holder end
            local field=name:match('^get_(%w+)$')
            assert(field and f.bank_settings[index][field]~=nil, 'local bank must only be read')
            return f.bank_settings[index][field]
        end}
    end
    local first_bank, dynamic=source_bank(1),source_bank(2)
    local source = {get_address=function() return 10 end, call=function(_, name, arg)
        if name=='get_MotionBankAsset' then return resource end
        if name=='get_JointMap' then return joints end
        if name=='get_TargetBankType' then return 31 end
        if name=='getDynamicMotionBankCount' then return 2 end
        assert(name=='getDynamicMotionBank(System.Int32)', 'attempted write on the local animation source')
        if arg==1 then return dynamic end
        if f.two_banks and arg==0 then return first_bank end
    end}
    local player = {get_address=function() return 50 end, call=function(_, name, argument)
        assert(name=='getComponent(System.Type)' and argument=='via.motion.Motion')
        return source
    end}
    local node = {call=function(_, name)
        local kind = f.highest_bank_type or f.bank_type
        if name=='get_MotionBankID' then return f.played_bank or 1000 end
        if name=='get_MotionID' then return f.played_id or f.motion_id or 160 end
        if name=='get_MotionBankType' then return (f.node_kind_override or (f.node_type_mismatch and kind==5 and 9 or kind)) & 0xffffffff end
        assert(name=='get_MotionName')
        if f.played_id and f.remap_names then return f.remap_names[f.played_id] end
        if f.variant_names then return f.variant_names[kind] end
        if f.variant and f.bank_type~=4 then return 'wrong_native_variant' end
        return f.clip_name or exact
    end}
    local layer = {get_address=function() return 22 end, call=function(_, name, a, b, c, frames, mode, curve)
        if name=='set_LocalBankType' then f.bank_type=a
        elseif name=='changeMotion(System.UInt32, System.UInt32, System.Single)' then
            if f.remap_names then assert(a>=0x70000000 and f.remap_names[b]);f.played_bank,f.played_id=a,b
            else assert(a==1000 and b==160 and (c==0.0 or (f.allow_positioned_transition and c>0.0))) end
            f.start_frame=c
            f.changes=f.changes+1
        elseif name=='changeMotion(System.UInt32, System.UInt32, System.Single, System.Single, via.motion.InterpolationMode, via.motion.InterpolationCurve)' then
            if f.remap_names then assert(a>=0x70000000 and f.remap_names[b]);f.played_bank,f.played_id=a,b
            else assert(a==1000 and (b==160 or b==f.extra_motion)
                and (c==0.0 or (f.allow_positioned_transition and c>0.0)) and frames>0 and mode==2 and curve==1)
            end
            f.start_frame=c
            f.blends=(f.blends or 0)+1
            f.changes=f.changes+1
        elseif name=='get_HighestWeightMotionNode' then return node
        elseif name=='get_EndFrame' then return f.layer_end_frame or 100
        elseif name=='get_Frame' then return f.invalid_frame and 0/0 or f.frame or 0
        elseif name=='set_Frame(System.Single)' then
            f.frame=a
            f.frame_writes=(f.frame_writes or 0)+1
        elseif name=='set_Speed' then
            f.speed=a
            f.speed_writes=(f.speed_writes or 0)+1
        else
            assert(name=='set_BlendRate' or name=='setup()')
        end
    end}
    local function active_bank(kind,slot) return {get_address=function() return slot and slot:get_address() or 70+(kind & 0xffffffff) end,call=function(_, name)
        if name=='get_BankID' then return slot and slot.BankID or 1000 end
        if name=='get_TargetMotionList' then
            if f.remap_names then
                if slot then return slot.list end
                return {call=function() return 'sectionroot/animation/player/pl00/list/cmn/cmn_move.motlist' end}
            end
            if f.override_leaf then return {call=function() return f.override_leaf end} end
            return f.banks[2] and f.banks[2].list or nil
        end
        assert(name=='get_BankType')
        return kind
    end} end
    local owned_motion = {get_address=function() return 20 end, call=function(_, name, a, b, c, d)
        if name=='get_Valid' then return not f.invalid_motion end
        if f.invalid_root or f.invalid_motion then
            f.invalid_bank_reads=(f.invalid_bank_reads or 0)+1
            error('retired native receiver')
        end
        if name=='set_JointMap' then assert(a==joints)
        elseif name=='set_TargetBankType' then assert(a==31)
        elseif name=='set_MotionBankAsset' then assert(a==resource)
        elseif name=='setDynamicMotionBankCount(System.Int32)' then
            assert(a==2 or f.enable_list and a>2 and a<=(f.remap_names and 11 or 10));f.dynamic_count=a
            for index in pairs(f.banks) do if index>=a then f.banks[index]=nil end end
        elseif name=='getDynamicMotionBankCount' then return f.dynamic_count or 2
        elseif name=='getDynamicMotionBank(System.Int32)' then return f.banks[a]
        elseif name=='setDynamicMotionBank(System.Int32, via.motion.DynamicMotionBank)' then
            assert(b~=dynamic and b~=first_bank)
            if a<2 then assert(b.bank==dynamic_holder and b.list==list_holder)
            else assert(f.enable_list and type(b.list)=='table' and b.list.path:match('%.motlist$')) end
            f.banks[a]=b
        elseif name=='getLayer(System.UInt32)' then return layer
        elseif name=='get_JointsConstructed' then return f.ready
        elseif name=='set_RootMotion' then assert(a==0); f.root_mode=a
        elseif name=='get_RootMotion' then return f.root_mode
        elseif name=='hasMotion(System.UInt32, System.UInt32)' then
            f.motion_lookups=(f.motion_lookups or 0)+1
            return a==1000 and (b==160 or b==f.extra_motion)
        elseif name=='hasMotion(System.UInt32, System.UInt32, System.Int32)' then
            return a==1000 and b==160 and ((f.variant and c==4) or (f.variant_names and f.variant_names[c]~=nil))
        elseif name=='getActiveMotionBankCount' then
            if f.remap_names then return 1+(f.dynamic_count or 2)-2 end
            return f.active_bank_types and #f.active_bank_types or (f.variant and 1 or 0)
        elseif name=='getActiveMotionBank(System.UInt32)' then
            if f.remap_names then return active_bank(f.remap_kind or 5,a>0 and f.banks[a+1] or nil) end
            return active_bank(f.active_bank_types and f.active_bank_types[a+1] or 4)
        elseif name=='getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)' then
            if f.remap_names then
                assert(d.initialized)
                d.name=nil
                if a==1000 then
                    f.original_queries=(f.original_queries or 0)+1
                    d.name=f.remap_names[c] or 'local_only'
                end
                for index=2,(f.dynamic_count or 2)-1 do
                    if f.banks[index].BankID==a and (b & 0xffffffff)==(f.remap_kind or 5) then
                        d.name=f.alias_query_name or f.remap_names[c]
                    end
                end
                return d.name~=nil
            end
                assert(f.ready and d.initialized and a==1000 and (c==160 or c==f.extra_motion),
                'native metadata queried before the owned motion was ready')
            if f.fail_motion_info then error('native motion metadata is not yet readable') end
            d.name=f.variant_names[b]
            d.end_frame=f.variant_end_frames and f.variant_end_frames[b]
            return d.name~=nil
        elseif name=='getMotionInfo(System.UInt32, System.UInt32, via.motion.MotionInfo)' then
            if f.remap_names then return false end
            assert(f.ready and c.initialized and a==1000 and (b==160 or b==f.extra_motion),
                'native metadata queried before the owned motion was ready')
            c.name=f.variant_names[-1]
            c.end_frame=f.variant_end_frames and f.variant_end_frames[-1]
            return c.name~=nil
        elseif name=='setupMotionBank()' then
            f.bank_setups=(f.bank_setups or 0)+1
            assert(not f.list_poisoned,'continued native setup after an unsafe provisional append')
            if f.banks[2] and not f.remap_names then
                if f.replace_list_on_setup then
                    f.banks[2]={get_address=function() return 999 end};f.list_poisoned=true;return
                end
                assert(f.banks[2].OverwriteBankID and f.banks[2].BankID==1000
                    and f.banks[2].OverwriteBankType and f.banks[2].BankType==5)
                f.variant_names[5]=f.imported_clip or exact
            end
        else assert(name=='setLayerCount(System.UInt32)') end
    end}
    local renderer = {call=function(_, name)
        if f.unreadable_mesh and name=='get_MeshReady' then error('unsupported mesh') end
        if name=='get_MeshReady' or name=='get_MaterialReady' or name=='get_SkinningMesh' then return f.ready end
        assert(name=='setMesh(via.render.MeshResourceHolder)' or name=='set_Material(via.render.MeshMaterialResourceHolder)')
    end}
    local head_joint = {get_address=function() return 80 end,call=function(_, method, q)
        assert(method=='set_Rotation')
        f.head_rotation=q
    end}
    local transform = {
        get_address=function() return 31 end,
        call=function(_, name, value)
            assert(name=='getJointByName' and value=='head')
            return head_joint
        end,
        set_position=function(_, p) f.position_writes=(f.position_writes or 0)+1; if not f.ignore_position then f.position=p end end,
        set_rotation=function(_, q) f.rotation=q end,
        get_position=function() return f.position or {x=0,y=0,z=0} end,
        get_rotation=function() return f.rotation end,
    }
    local object = {get_address=function() return 30 end, call=function(_, name, argument)
        if name=='get_Valid' then return not f.invalid_root and (f.root_alive==true or f.defer_teardown==true) end
        if f.invalid_root then f.invalid_root_access=true;error('native access on invalid root') end
        if name=='get_DrawSelf' then return f.drawn end
        if name=='set_DrawSelf' then f.drawn=argument; return end
        if name=='get_Transform' then return transform end
        assert(name=='createComponent(System.Type)')
        return argument=='via.render.Mesh' and renderer or owned_motion
    end}
    local function attachment(label)
        local part={drawn=true,alive=true}
        f.parts[#f.parts+1]=part
        local part_index=#f.parts
        part.renderer={call=function(_,name,value)
            if name=='get_MeshReady' or name=='get_MaterialReady' or name=='get_SkinningMesh' then
                return f.parts_ready
            end
            if name=='setMesh(via.render.MeshResourceHolder)' then part.mesh=value
            else assert(name=='set_Material(via.render.MeshMaterialResourceHolder)'); part.material=value end
        end}
        local joint={call=function(_,name)
            assert(name=='get_ConstraintJoint')
            if not f.unbound_parts then return head_joint end
        end}
        part.transform={get_address=function() return 40+part_index end, call=function(_,name,value,world)
            if name=='setParent(via.Transform, System.Boolean)' then assert(world==false); part.parent=value
            elseif name=='get_Parent' then return part.parent
            elseif name=='set_SameJointsConstraint' then part.constraint=value
            elseif name=='get_SameJointsConstraint' then return part.constraint
            else assert(name=='getJointByName' and value=='head'); return joint end
        end}
        part.object={get_address=function() return 60+part_index end, call=function(_,name,value)
            if name=='get_Valid' then return part.alive or f.defer_parts==true end
            if name=='get_DrawSelf' then return part.drawn end
            if name=='set_DrawSelf' then part.drawn=value; return end
            if name=='get_Transform' then return part.transform end
            assert(name=='createComponent(System.Type)' and value=='via.render.Mesh', label)
            return part.renderer
        end}
        return part.object
    end
    local env
    env = setmetatable({
        require=function(name)
            if name=='re2_coop.motion_identity' then
                return assert(loadfile('reframework/autorun/re2_coop/motion_identity.lua','t',env))()
            end
            assert(name=="re2_coop.held_equipment")
            return {new=function() return {
                update=function(_, parent, gear, visible, source)
                    assert(parent and visible and source==player)
                    f.held=gear
                end,
                clear=function() f.held=nil end,
            } end}
        end,
        sdk={
            get_tdb_version=function() return 70 end,
            typeof=function(name) return name end,
            find_type_definition=function(kind)
                local definition=native_motion_type(kind, f.motion_metadata)
                if kind=='via.motion.DynamicMotionBankBase' then
                    if not f.bank_definition then f.bank_definition=definition end
                    return f.bank_definition
                end
                if definition then return definition end
                if kind=='via.motion.InterpolationMode' or kind=='via.motion.InterpolationCurve' then
                    return {get_field=function(_, key)
                        assert(key=='CrossFade' or key=='Smooth')
                        return {get_data=function() return key=='CrossFade' and 2 or 1 end}
                    end}
                end
                return {get_method=function(_, method)
                    if method=='.ctor()' then return nil end
                    assert(kind=='via.GameObject')
                    return {is_static=function() return true end, call=function(_, receiver, argument)
                        assert(receiver==nil)
                        if method=='create(System.String)' then
                            local label=preview and 'RE2CoopSoloPreview' or 'RE2CoopCampaignAvatar'
                            if argument~=label then
                                assert(argument==label..'Head' or argument==label..'Hair')
                                return attachment(argument)
                            end
                            f.created=f.created+1
                            f.root_alive=true
                            return object
                        end
                        assert(method=='destroy(via.GameObject)')
                        if argument==object then
                            if f.invalid_root then f.invalid_root_access=true;error('destroy called on invalid root') end
                            f.destroyed=f.destroyed+1;f.root_alive=false;return
                        end
                        for _,part in ipairs(f.parts) do
                            if argument==part.object then
                                if f.fail_part_destroy then error('child teardown failed') end
                                assert(part.alive)
                                part.alive=false
                                f.removed_parts=f.removed_parts+1
                                return
                            end
                        end
                        error('attempted to destroy an object the avatar does not own')
                    end}
                end}
            end,
            is_managed_object=function(value)
                if value==object or value==owned_motion or value==renderer or value==layer then return true end
                for _,part in ipairs(f.parts) do
                    if value==part.object or value==part.renderer then return part.alive or f.defer_parts==true end
                end
                return false
            end,
            create_resource=function(kind, path)
                f.paths[#f.paths+1]=path
                if path==f.missing_resource then return nil end
                if kind=='via.motion.MotionListResource' then
                    local address=900+#f.paths
                    return {create_holder_global=function()
                        return {get_address=function() return address end,path=path,call=function(_,name)
                            assert(name=='get_ResourcePath');return path end}
                    end}
                end
                return {create_holder_global=function() return path end}
            end,
            create_instance_global=function(name)
                assert(name=='via.motion.MotionInfo' and f.ready)
                f.motion_infos=(f.motion_infos or 0)+1
                return {call=function(self, method)
                    if method=='.ctor()' then self.initialized=true; return end
                    assert(self.initialized)
                    if method=='get_MotionEndFrame' then return self.end_frame end
                    assert(method=='get_MotionName')
                    return self.name
                end}
            end,
            create_instance=function(name)
                assert(name=='via.motion.DynamicMotionBank')
                if f.alias_source then return dynamic end
                f.allocated_banks=(f.allocated_banks or 0)+1
                local address=200+f.allocated_banks
                return {get_address=function() return address end,
                    add_ref=function(self) self.retained=true; return self end,
                    get_type_definition=function() return bank_type end,
                    call=function(self, key, value)
                        if key=='.ctor()' then return end
                        if key=='set_MotionBank' then self.bank=value; return end
                        if key=='set_MotionList' then self.list=value; return end
                        if key=='get_MotionList' then return self.list end
                        local get=key:match('^get_(%w+)$')
                        if get then return self[get] end
                        local field=assert(key:match('^set_(%w+)$'), key)
                        if field~=f.ignored_setting then self[field]=value end
                    end}
            end,
        },
        os={time=function() return f.now end},
        Vector4f={new=function(x,y,z,w) return {x=x,y=y,z=z,w=w} end},
        Quaternion={new=function(w,x,y,z) return {x=x,y=y,z=z,w=w} end},
    }, {__index=_G})
    local module = assert(loadfile(script, 't', env))()
    f.instance, f.module = module.new(preview,function() return f.clock end,
        preview and function() if f.before_clear then f.before_clear() end end or nil), module
    f.pose={motion={bank=1000,id=160,name=exact,frame=25,end_frame=50}, campaign_area={scenario=scenario},
        observer_sequence=1, origin={x=1,y=2,z=3}, rotation={x=0,y=0,z=0,w=1}}
    function f.update(viewer_role)
        return f.instance:update(player,f.pose,viewer_role or (preview and 'H' or 'G'))
    end
    return f
end

do
    local f=fixture(0)
    f.two_banks=true
    f.update()
    for index, expected in ipairs(f.bank_settings) do
        local bank=assert(f.banks[index-1], 'both occupied native slots must be copied')
        for property,value in pairs(expected) do
            assert(bank[property]==value, 'partner bank lost native '..property..' in slot '..(index-1))
        end
        assert(bank.retained, 'owned wrapper must survive across native frames')
    end
    assert(f.banks[0]~=f.banks[1], 'two slots must retain independent wrappers')
end

do
    local function rejected(f)
        local visible,reason=f.update()
        assert(not visible and reason=='motion_banks_unavailable' and f.created==0 and not next(f.banks))
    end
    local f=fixture(0)
    f.motion_metadata={set_Order={params={'System.UInt32'}}}
    rejected(f)
    assert(not f.allocated_banks, 'a mismatched native signature must stop before allocating its wrapper')
    f=fixture(0)
    f.alias_source=true
    rejected(f)
    f=fixture(0)
    f.ignored_setting='OverwriteBankTypeMaskBit'
    rejected(f)
end

do
    local f=fixture(0)
    f.enable_list=true;f.remap_names={};f.variant_names={[5]=exact}
    local list='sectionroot/animation/player/pl10/list/cmn/cmn_move.motlist'
    local function select_id(id,resource)
        f.remap_names[id]='claire_clip_'..id
        f.pose.motion={bank=1000,bank_type=5,id=id,name=f.remap_names[id],list=resource or list,frame=8,end_frame=50}
        f.pose.observer_sequence=f.pose.observer_sequence+1
    end
    local function confirm()
        for i=1,12 do
            local visible,why=f.update('H')
            if visible and why=='visible' then return end
        end
        error('mapped clip did not reach verified playback: '..f.pose.motion.id)
    end
    select_id(160);confirm()
    local alias_a=f.played_bank
    assert(alias_a~=1000 and f.pose.motion.bank==1000)
    select_id(161);confirm();assert(f.played_bank~=alias_a)
    local queries=f.original_queries
    select_id(160);confirm();assert(f.played_bank==alias_a and f.dynamic_count==4)
    assert(f.original_queries==queries,'committed alias re-queried the original bank')
    local changes=f.changes
    f.pose.motion.bank=alias_a;f.pose.motion.list=nil
    local visible,reason=f.update('H')
    assert(visible and reason=='motion_list_alias_reserved' and f.changes==changes)
    select_id(160,list:gsub('cmn_move','other_list'));confirm();assert(f.played_bank~=alias_a)
    for id=162,166 do select_id(id);confirm() end
    assert(f.created==1 and f.dynamic_count==10)
    local last_verified=f.played_bank
    f.missing_resource=list:gsub('cmn_move','absent');select_id(200,f.missing_resource)
    for i=1,4 do f.update('H') end
    assert(f.created==1 and f.destroyed==0 and f.played_bank==last_verified and f.drawn)
    select_id(201);f.alias_query_name='wrong_native_clip';f.update('H');f.update('H')
    assert(f.destroyed==0 and f.dynamic_count==10 and f.played_bank==last_verified and f.drawn,
        'unverified ninth list retired the current avatar')
    f.alias_query_name=nil
    select_id(167);f.defer_teardown=true
    for i=1,4 do f.update('H') end
    assert(f.created==1 and f.destroyed==1,'replacement preceded native retirement')
    f.defer_teardown=false
    local latest=f.pose.observer_sequence
    f.pose.observer_sequence=latest-1
    local _,late=f.update('H')
    assert(late=='stale_pose' and f.created==1,'late packet rebuilt a retired avatar')
    f.pose.observer_sequence=latest;confirm()
    for id=168,176 do select_id(id);confirm() end
    assert(f.created==3 and f.destroyed==2 and f.played_id==176)
    -- The previous clip itself uses an alias. A bad provisional list must
    -- replay that exact local bank while retaining the original source key.
    local prior=f.played_bank
    select_id(177);f.update('H')
    f.alias_query_name='wrong_native_clip'
    local _,mismatch=f.update('H')
    assert(mismatch=='motion_list_clip_mismatch' and f.played_bank==prior and f.played_id==176)
    f.alias_query_name=nil;select_id(176);confirm()
    -- A replaced native slot may expose exactly the same IDs and path.
    -- Only the original owned wrapper may back a committed alias.
    local original=f.banks[3]
    f.banks[3]=setmetatable({get_address=function() return 99000 end},{__index=original})
    f.defer_teardown=true
    local still_visible,why=f.update('H')
    assert(not still_visible and why=='motion_list_rollback_failed' and f.destroyed==3,
        'foreign native slot retained ownership of a committed alias')
    f.update('H');assert(f.created==3,'unsafe retirement built over a live owned avatar')
end

for _,flag in ipairs({'invalid_root','invalid_motion'}) do
    local f=fixture(0);f.enable_list=true;f.remap_names={[160]=exact};f.variant_names={}
    f.pose.motion.bank_type=5;f.pose.motion.list='sectionroot/animation/player/pl10/list/cmn/cmn_move.motlist'
    for i=1,5 do f.update('H') end
    assert(f.played_id==160)
    f[flag]=true
    f.defer_parts=true
    local visible=f.update('H')
    assert(not visible and not f.invalid_bank_reads and not f.invalid_root_access,'alias ownership or cleanup touched an invalid native receiver')
    f[flag]=false
    f.update('H')
    assert(f.created==1,'an undestroyed child survived into the replacement avatar')
    f.defer_parts=false
    f.update('H')
    assert(f.created==2,'retirement did not finish after the final child became invalid')
end
for _,pathway in ipairs({'external','body','advance'}) do
    local f=fixture(0,pathway=='external');f.enable_list=true;f.remap_names={[160]=exact};f.variant_names={}
    f.pose.motion.bank_type=5;f.pose.motion.list='sectionroot/animation/player/pl10/list/cmn/cmn_move.motlist'
    for i=1,5 do f.update('H') end
    assert(f.played_id==160)
    f.defer_teardown=true;f.defer_parts=true
    if pathway=='external' then
        f.before_clear=function() f.preview_detaches=(f.preview_detaches or 0)+1 end
        assert(not pcall(f.instance.clear,f.instance),'clear reported success before native retirement')
        assert(not pcall(f.instance.clear,f.instance) and f.preview_detaches==1)
    elseif pathway=='body' then
        f.pose.body_model='pl1003';f.update('H')
    else
        f.pose.observer_sequence=2;f.pose.origin.x=2;f.clock=1.1;f.update('H')
        local writes=f.position_writes
        f.invalid_root=true;f.clock=1.15
        assert(f.instance:advance(f.clock)==false and f.position_writes==writes and not f.invalid_root_access)
    end
    f.update('H');assert(f.created==1,'replacement was built before native retirement: '..pathway)
    f.defer_teardown=false;f.defer_parts=false
    if pathway=='advance' then f.root_alive=false;f.invalid_root=false end
    assert(pcall(f.instance.clear,f.instance),'retirement did not complete')
    f.update('H');assert(f.created==2)
end

do
    local f=fixture(0);f.enable_list=true;f.remap_kind=0xffffffff
    f.variant_names={};f.remap_names={[160]='clip_a',[161]='clip_b'}
    f.pose.motion={bank=1000,bank_type=0xffffffff,id=160,name='clip_a',frame=8,end_frame=50,
        list='sectionroot/animation/player/pl10/list/cmn/cmn_move.motlist'}
    for i=1,5 do f.update('H') end
    assert(f.drawn and f.played_id==160)
    f.pose.motion.id,f.pose.motion.name=161,'clip_b';f.pose.observer_sequence=2
    f.update('H');f.alias_query_name='bad_clip';f.update('H')
    f.node_kind_override=4;f.clock=3
    local _,reason=f.update('H')
    assert(reason=='clip_rollback_unverified','list-bound rollback accepted the wrong UInt32 bank type')
end

for scenario=0,1 do
    for _,role in ipairs({'H','G'}) do
        local f=fixture(scenario)
        f.enable_list=true
        f.active_bank_types={5};f.variant_names={[5]='local_player_only'}
        f.pose.motion.bank_type=5
        local remote_character=role=='H' and 1-scenario or scenario
        -- Synthetic resources simulate different native Leon/Claire banks.
        f.pose.motion.list='sectionroot/animation/player/'..(remote_character==0 and 'pl00' or 'pl10')
            ..'/motion/test_guest_run.motlist'
        f.update(role)
        assert(not f.update(role) and f.banks[2] and f.changes==0,
            'missing peer animation resource was not appended to the owned motion')
        assert(not f.update(role) and f.changes==1,'resource loading was confused with successful native playback')
        assert(f.update(role) and f.drawn,'imported peer clip did not pass native played-node readback')
        f.pose.motion.list=f.pose.motion.list:gsub('test_guest_run','test_other_list')
        f.pose.observer_sequence=2
        local visible,reason=f.update(role)
        assert(visible and reason=='motion_list_unavailable' and f.changes==1 and f.dynamic_count==3,
            'same-name resource B was acknowledged while committed resource A still played')
        f.pose.motion.list=f.pose.motion.list:gsub('test_other_list','test_guest_run')
        f.pose.observer_sequence=3
        assert(f.update(role) and f.changes==1,'return to committed resource A reloaded or replayed it')
        f.extra_motion=161;f.pose.motion.id=161;f.pose.motion.name='claire_walk'
        f.variant_names[5],f.variant_names[-1]=nil,'claire_walk'
        f.pose.observer_sequence=4
        local visible,reason=f.update(role)
        assert(visible and f.changes==1 and f.bank_type==5,
            'a follow-up clip on a committed list was confirmed using the default bank')
        local count=#f.paths;f.update(role)
        assert(#f.paths==count and f.dynamic_count==3,'reloaded a peer resource for every pose')
    end
end
do
    local f=fixture(0)
    f.enable_list=true;f.active_bank_types={5};f.variant_names={[5]='local_player_only'}
    f.pose.motion.bank_type=5
    f.pose.motion.list='sectionroot/animation/player/pl10/motion/test_guest_run.motlist'
    f.update('H');f.update('H');assert(f.banks[2])
    f.override_leaf='sectionroot/animation/player/pl10/motion/other_active_resource.motlist'
    local visible=f.update('H')
    assert(not visible and f.changes==0,'same-name clip from a different active resource confirmed the peer list')
end
do
    local f=fixture(0)
    f.enable_list=true;f.active_bank_types={5};f.variant_names={[5]='local_player_only'}
    f.pose.motion.bank_type=5
    f.pose.motion.list='sectionroot/animation/player/pl10/motion/test_guest_run.motlist'
    f.update('H');f.update('H');f.update('H')
    assert(f.changes==1 and not f.drawn)
    f.override_leaf='sectionroot/animation/player/pl10/motion/replaced_before_commit.motlist'
    local visible=f.update('H')
    assert(not visible and not f.banks[2],'late native resource replacement was committed using an old witness')
end
do
    local f=fixture(0)
    f.enable_list=true;f.replace_list_on_setup=true
    f.active_bank_types={5};f.variant_names={[5]='local_player_only'}
    f.pose.motion.bank_type=5
    f.pose.motion.list='sectionroot/animation/player/pl10/motion/test_guest_run.motlist'
    f.update('H')
    local visible,reason=f.update('H')
    assert(not visible and reason=='motion_list_rollback_failed' and f.destroyed==1 and f.changes==0,
        'continued playback on a native Motion after an unsafe resource append')
end
do
    local f=fixture(0)
    f.enable_list=true;f.active_bank_types={5};f.variant_names={[5]='local_player_only'}
    f.pose.motion.bank_type=5
    f.pose.motion.list='sectionroot/animation/player/pl00/motion/test_wrong_character.motlist'
    f.update('H');f.update('H')
    assert(not f.banks[2] and f.changes==0,'a foreign character resource was installed')
    f.pose.motion.list='sectionroot/animation/player/pl10/motion/test_guest_run.motlist'
    f.imported_clip='different_actual_native_clip';f.clock=2.1
    f.update('H');f.clock=3.2;f.update('H')
    assert(not f.banks[2] and f.dynamic_count==2 and f.changes==0 and not f.drawn,
        'a resource with the wrong native clip remained attached to the partner')
end
do
    local f=fixture(0)
    f.enable_list=true;f.active_bank_types={5};f.variant_names={[5]='local_player_only'}
    f.pose.motion.bank_type=5
    f.pose.motion.list='sectionroot/animation/player/pl10/motion/test_guest_run.motlist'
    f.update('H');f.update('H');assert(f.banks[2] and f.changes==0)
    f.variant_names[5],f.variant_names[-1]=nil,exact
    f.update('H')
    assert(f.changes==0,'a default-bank fallback confirmed a provisional typed motion list')
    f.now,f.clock=106,7
    f.update('H')
    assert(not f.banks[2] and f.dynamic_count==2,'pending list outlived the original avatar readiness deadline')
end

do
    local f=fixture(0)
    f.pose.motion=nil
    assert(not f.update() and f.created==0, 'the first valid clip is required before creating a model')
    f.pose.motion={bank=1000,id=160,name=exact,frame=25,end_frame=50}
    f.ready=false
    assert(not f.update() and f.created==1)
    f.pose.motion=nil
    assert(not f.update() and not f.drawn and f.destroyed==0,
        'missing motion during asset initialization must remain pending without a layer call')
end

do
    local f=fixture(0)
    f.update();f.update();assert(f.update())
    f.pose.motion.name='pending_walk'
    f.pose.observer_sequence=2
    f.clock=1.1
    assert(f.update())
    f.pose.motion={bank=1000,id=9000,name='unavailable_interaction',frame=10,end_frame=50}
    f.pose.origin.x=4
    f.pose.equipment={flashlight={lit=true}}
    f.pose.observer_sequence=3
    f.clock=1.4
    assert(f.update() and f.drawn and f.created==1 and f.destroyed==0,
        'an unavailable third clip must preserve the model during a pending second clip')
    assert(f.held==f.pose.equipment)
    f.clock=1.6
    f.instance:advance()
    assert(f.position.x==4)
end

do
    local f=fixture(0)
    f.invalid_frame=true
    f.update();f.update()
    assert(not f.update() and not f.drawn, 'the first frame alignment must be verified before showing the model')
    f.invalid_frame=false
    assert(f.update())
    f.invalid_frame=true
    f.pose.observer_sequence=2
    f.pose.origin.x=4
    assert(f.update() and f.drawn and f.destroyed==0,
        'a transient frame read failure must not remove an already verified model')
end

do
    local f=fixture(0)
    f.pose.observer_run_id='run'
    f.update();f.update();assert(f.update())
    f.pose.observer_sequence=2
    f.pose.origin.x=3
    f.clock=1.05
    assert(f.update())
    f.clock=1.1
    f.instance:advance()
    assert(math.abs(f.position.x-3)<0.001,
        '20 Hz snapshots must not inherit a longer fixed interpolation floor')
end

for _,role in ipairs({'H','G'}) do
    local f=fixture(0)
    f.pose.body_model=role=='H' and 'pl1010' or 'pl0010'
    f.update(role);f.update(role);assert(f.update(role))
    local paths=#f.paths
    f.pose.body_model=nil
    f.pose.observer_sequence=2
    assert(f.update(role) and f.created==1 and f.destroyed==0 and #f.paths==paths,
        'an unreadable optional costume observation must not rebuild a verified character')
end

for _,role in ipairs({'H','G'}) do
    local f=fixture(0)
    f.pose.observer_run_id='run'
    f.pose.observer_sequence=10
    f.update(role); f.update(role); assert(f.update(role))
    f.pose.equipment={flashlight={lit=true}}
    f.pose.motion.name='pl00_0190_KFF_GazingWalk_F_Loop'
    f.pose.observer_sequence=11
    f.clock=1.1
    assert(f.update(role) and f.drawn)
    f.clock=1.5
    local shown,reason=f.update(role)
    assert(shown and reason=='clip_readback_pending' and f.drawn and f.destroyed==0,
        'a pending clip must preserve the existing actor after the blend window')
    assert(f.parts[1].drawn and f.parts[2].drawn and f.held==f.pose.equipment)
    f.now,f.clock=107,8
    assert(f.update(role) and f.created==1 and f.destroyed==0,
        'pending clip confirmation must not reuse the initial asset deadline to despawn')
    f.clip_name=f.pose.motion.name
    assert(f.update(role) and f.changes==2, 'the pending clip must complete without rebuilding or restarting')
end

for _,role in ipairs({'H','G'}) do
    local f=fixture(0)
    f.pose.observer_run_id='run'
    f.pose.observer_sequence=10
    f.update(role);f.update(role);assert(f.update(role))
    f.pose.origin.x=4
    f.pose.observer_sequence=11
    f.clock=1.1
    f.pose.motion=nil
    assert(f.update(role) and f.drawn and f.destroyed==0,
        'a scoped root sample without motion must preserve the verified actor')
    f.clock=1.3
    f.instance:advance()
    assert(f.position.x==4 and f.created==1, 'missing motion must not block root movement')
    f.pose.motion={bank=1000,id=160,name=exact,frame=30,end_frame=50}
    f.pose.observer_sequence=12
    assert(f.update(role) and f.changes==1)
    local changes,speed,position=f.changes,f.speed,f.position.x
    f.pose.observer_sequence=9
    f.pose.motion.name='stale_interaction'
    f.pose.origin.x=99
    f.pose.equipment={weapon={joint='r_weapon'}}
    local shown,reason=f.update(role)
    assert(shown and reason=='stale_pose' and f.changes==changes and f.speed==speed,
        'an old root sample must not overwrite the current animation')
    f.instance:advance()
    assert(f.position.x==position and f.held==nil and f.created==1,
        'stale equipment and root motion must be rejected together')
end

for _,role in ipairs({'H','G'}) do
    local family=role=='H' and 'pl10' or 'pl00'
    local folder='SectionRoot/Character/Player/'..family..'00/'
    local candidate=family..'02'
    for _,failure in ipairs({'missing_mesh','missing_material','pending_mesh','pending_parts','unreadable_mesh'}) do
        local f=fixture(0)
        f.pose.observer_run_id='first'
        f.pose.body_model=candidate
        if failure=='missing_mesh' or failure=='missing_material' then
            f.missing_resource=folder..candidate..'/'..candidate..(failure=='missing_mesh' and '.mesh' or '.mdf2')
        else
            f.ready=failure~='pending_mesh'
            f.parts_ready=failure~='pending_parts'
            f.unreadable_mesh=failure=='unreadable_mesh'
        end
        f.update(role); f.update(role)
        f.unreadable_mesh=false
        f.update(role)
        if failure=='pending_mesh' or failure=='pending_parts' then
            f.now=f.now+6
            f.update(role)
        end
        f.ready,f.parts_ready=true,true
        for _=1,4 do f.update(role) end
        assert(f.drawn and f.destroyed>=1 and f.created==2,
            role..' '..failure..' must rebuild once with its standard body')
        assert(table.concat(f.paths,' '):find('/'..family..'01/'..family..'01.mesh',1,true))
        local path_count=#f.paths
        f.update(role); assert(#f.paths==path_count)
        f.pose.observer_run_id='second'
        f.missing_resource=nil
        f.update(role); f.update(role); f.update(role)
        assert(f.drawn and f.created==3 and f.paths[path_count+1]:find('/'..candidate..'/'..candidate..'.mesh',1,true),
            'a new peer run may use a now available body')
    end
    for _,part in ipairs({'50','70'}) do
        local f=fixture(0)
        f.pose.body_model=family..part
        f.update(role)
        assert(f.paths[1]:find('/'..family..'01/'..family..'01.mesh',1,true),'head or hair cannot replace the body')
    end
end

do
    local f=fixture(0,false)
    f.pose.equipment={weapon={joint='r_weapon'}}
    for _=1,5 do f.update() end
    assert(f.held==f.pose.equipment, 'visible avatar must receive scoped held equipment')
    f.pose.equipment=nil
    f.update()
    assert(f.held==nil, 'empty hands must clear the visible attachment')
    f.pose.equipment={flashlight={lit=true}}
    f.update()
    f.instance:clear()
    assert(f.held==nil, 'scene cleanup must release the held item')
end

do
    local f=fixture(0,false)
    f.pose.body_model='pl0010'
    f.update('G')
    assert(f.paths[1]:find('/pl0010/pl0010.mesh', 1, true))
    f.update('G')
    assert(#f.paths==6, 'unchanged peer outfit rebuilt the character')
    f.pose.body_model='pl1001'
    f.update('G')
    assert(f.paths[7]:find('/pl0001/pl0001.mesh', 1, true), 'foreign character asset was bound')
end

do
    local f=fixture(0,false)
    f.pose.head_rotation={0,0,0,1}
    for _=1,5 do f.update() end
    assert(f.head_rotation and f.head_rotation.w==1)
    f.clock=f.clock+0.1
    f.pose.observer_sequence=2
    f.pose.head_rotation={0,1,0,0}
    f.update()
    f.clock=f.clock+0.05
    f.instance:advance()
    assert(f.head_rotation.y>0 and f.head_rotation.y<1 and f.rotation.w==1,
        'observed head rotation must blend independently of the stationary body')
end

for scenario=0,3 do
    local f=fixture(scenario)
    assert(not f.update('H') and not f.drawn)
    local partner=scenario%2==0 and 'pl1001' or 'pl0001'
    assert(f.paths[1]:find(partner,1,true) and f.paths[2]:find(partner,1,true),
        'the host must see the guest character within the shared scenario')
end

for _,spec in ipairs({{'H','pl1050','pl1070'}, {'G','pl0050','pl0070'}}) do
    local f=fixture(0)
    assert(not f.update(spec[1]))
    assert(#f.parts==2 and #f.paths==6, 'a complete avatar requires separate face and hair meshes')
    for i,part in ipairs(f.parts) do
        assert(part.mesh:find(spec[i+1],1,true) and part.material:find(spec[i+1],1,true))
        assert(part.constraint==true and not part.drawn, 'visual parts must bind to the skeleton while hidden')
    end
    f.parts_ready=false
    assert(not f.update(spec[1]) and not f.drawn)
    f.parts_ready=true
    f.unbound_parts=true
    assert(not f.update(spec[1]) and not f.drawn)
    f.unbound_parts=false
    assert(f.update(spec[1]) and f.drawn)
    assert(f.parts[1].drawn and f.parts[2].drawn)
    f.instance:clear()
    assert(f.removed_parts==2 and f.destroyed==1 and not f.parts[1].drawn and not f.parts[2].drawn)
end

do
    local f=fixture(0)
    local visible, reason = f.update('unknown')
    assert(not visible and reason=='avatar_role_missing' and #f.paths==0)
end

do
    local f=fixture(0)
    f.pose.observer_run_id='remote-run'
    f.update()
    f.update()
    assert(f.update() and f.position.x==1)
    f.clock=1.1
    f.pose.origin.x=3
    f.pose.rotation={x=0,y=-1,z=0,w=0}
    f.pose.observer_sequence=2
    assert(f.update() and f.position.x==1, 'new network pose snapped instead of interpolating')
    f.clock=1.15
    f.instance:advance()
    assert(math.abs(f.position.x-2)<0.001 and math.abs(math.abs(f.rotation.y)-0.7071)<0.001)
    assert(f.update() and math.abs(f.position.x-2)<0.001, 'duplicate poses must not restart smoothing')
    f.clock=1.21
    f.instance:advance()
    assert(f.position.x==3, 'the renderer must stop at the last known position')
    f.clock=1.3
    f.pose.origin.x=30
    f.pose.observer_sequence=3
    assert(f.update() and f.position.x==30, 'large corrections must not run through scenery')
    f.clock=1.4
    f.pose.origin.x=31
    f.pose.observer_run_id='replacement-run'
    f.pose.observer_sequence=1
    assert(f.update() and f.position.x==31, 'new observer stream must not inherit old coordinates')
    f.clock=1.5
    f.pose.origin.x, f.pose.rotation.y, f.pose.observer_sequence=32, 1, 2
    assert(f.update())
    f.clock=1.55
    f.instance:advance()
    assert(math.abs(f.position.x-31.5)<0.001 and math.abs(f.rotation.y)==1,
        'equivalent antipodal rotations must not spin or collapse')
    f.clock=2
    f.pose.origin.x, f.pose.observer_sequence=33, 3
    assert(f.update() and f.position.x==33, 'recovery after a long gap must not replay the old trajectory')
    f.instance:clear()
    f.clock=2.05
    f.instance:advance()
    assert(not f.drawn)
end

do
    local f=fixture(0)
    f.update()
    f.update()
    assert(f.update())
    f.pose.observer_sequence=2
    f.pose.motion.name='new_clip'
    f.clock=1.1
    assert(f.update() and f.drawn and f.blends==1, 'a valid clip change must blend while the avatar stays visible')
    f.clip_name='new_clip'
    f.clock=1.2
    assert(f.update() and f.drawn and f.blends==1)
end

for _, spec in ipairs({
    {'H', 'pl00_0190_KFF_GazingWalk_F_Loop'},
    {'G', 'pl00_0230_KFF_Jog_LCycle_Loop'},
    {'H', 'pl00_0160_KFF_Gazing_Idle_F_Loop'},
    {'G', 'pl00_0160_OFF_Gazing_Idle_F_Loop'},
}) do
    local role, clip = spec[1], spec[2]
    local f=fixture(0)
    f.clip_name, f.pose.motion.name = clip, clip
    f.pose.observer_run_id, f.pose.motion.frame = 'run-1', 48
    f.update(role)
    f.update(role)
    assert(f.update(role) and f.frame==96 and f.speed==1)
    local frame_writes = f.frame_writes

    f.clock, f.pose.observer_sequence, f.pose.motion.frame = 1.09, 2, 1.5
    assert(f.update(role) and f.frame==96 and f.frame_writes==frame_writes and f.speed>1 and f.speed<=1.2,
        'loop wrap with a small phase lead must speed up playback without seeking')
    local speed_writes = f.speed_writes
    assert(f.update(role) and f.speed_writes==speed_writes, 'duplicate packets must not redo phase correction')

    f.frame = 7
    f.clock, f.pose.observer_sequence, f.pose.motion.frame = 1.21, 3, 49
    assert(f.update(role) and f.frame==7 and f.frame_writes==frame_writes and f.speed<1 and f.speed>=0.8,
        'a delayed sample from just before wrap must slow down playback without rewinding')

    f.clock, f.pose.observer_sequence, f.pose.motion.frame = 1.3, 4, 3.5
    assert(f.update(role) and f.speed==1 and f.frame_writes==frame_writes)
    f.clock, f.pose.observer_sequence, f.pose.motion.frame = 1.8, 5, 32
    assert(f.update(role) and f.frame==7 and f.frame_writes==frame_writes and f.speed~=1,
        'a slow but still admitted stream must not seek its loop')
    f.clock, f.pose.observer_sequence, f.pose.motion.frame, f.pose.observer_run_id = 1.9, 1, 12, 'run-2'
    assert(f.update(role) and f.frame==24 and f.speed==1)
    f.clock, f.pose.observer_sequence, f.pose.motion.frame = 2, 2, 25
    assert(f.update(role) and f.speed>1 and f.frame==24)
    f.clock, f.pose.observer_sequence, f.pose.motion.name = 2.1, 3, 'replacement_nonloop_clip'
    assert(f.update(role) and f.speed==1, 'a new clip must not inherit a speed correction')
end

for _, names in ipairs({
    {exact, 'pl00_0190_KFF_GazingWalk_F_Loop'},
    {'pl00_0190_KFF_GazingWalk_F_Loop', exact},
}) do
    local f=fixture(0)
    f.pose.motion.name, f.clip_name = names[1], names[1]
    f.update(); f.update(); assert(f.update())
    local writes=f.frame_writes
    f.pose.observer_sequence, f.pose.motion.name, f.clock = 2, names[2], 1.1
    assert(f.update() and f.blends==1 and f.drawn)
    -- The requested clip becomes dominant while the native crossfade is running.
    f.clip_name, f.frame, f.clock = f.pose.motion.name, 4, 1.15
    f.pose.motion.frame=20
    assert(f.update() and f.drawn and f.frame==4 and f.frame_writes==writes,
        'a visible crossfade must not end with a hard phase seek')
    assert(f.speed>1 and f.changes==2, 'the new loop must converge without restarting playback')
    f.pose.observer_sequence, f.pose.motion.frame, f.clock = 3, 24, 1.2
    assert(f.update() and f.frame==4 and f.frame_writes==writes and f.changes==2)
end

for _, late in ipairs({false,true}) do
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[4]=exact, [5]='native_interaction_once'}
    f.variant_end_frames = {[4]=100, [5]=200}
    f.allow_positioned_transition = true
    f.pose.motion.bank_type, f.pose.observer_run_id = 4, 'typed-run'
    f.update(); f.update(); assert(f.update() and f.drawn)
    local writes=f.frame_writes

    f.pose.motion.bank_type, f.pose.motion.name, f.pose.motion.frame = 5, 'native_interaction_once', 20
    f.pose.observer_sequence, f.clock = 2, 1.05
    assert(f.update() and f.blends==1 and f.start_frame==80 and f.drawn,
        'a verified native crossfade must start at the observed phase in the receiver duration')

    f.pose.motion.frame, f.pose.observer_sequence = 30, 3
    f.clock, f.frame, f.layer_end_frame = late and 1.30 or 1.10, 84, 200
    assert(f.update() and f.drawn and f.frame_writes==writes and f.frame==84,
        'the first confirmed frame of a phase-seeded one-shot must keep native progression')
    if not late then
        f.pose.motion.frame, f.pose.observer_sequence, f.clock, f.frame = 37, 4, 1.15, 90
        assert(f.update() and f.drawn and f.frame_writes==writes and f.frame==90,
            'a more recent observation must preserve the native progression during the blend')
    end
    f.pose.motion.frame, f.pose.observer_sequence, f.clock = 4, 5, 1.35
    assert(f.update() and f.frame_writes==writes+1 and f.frame==16,
        'a restart of the same one-shot must align normally after the blend')
end

for _, receiver_type in ipairs({-1,4}) do
    local f=fixture(0)
    local name='native_action_once'
    f.active_bank_types = {4, 5, 6}
    local default_candidate = receiver_type==-1
    local source_type, next_type = 4, 5
    if not default_candidate then source_type, next_type = 5, 4 end
    f.variant_names = {[4]=name, [5]='wrong_type_five_clip', [6]=name,
        [-1]=default_candidate and name or 'wrong_default_clip'}
    f.variant_end_frames = {[4]=100, [6]=200, [-1]=200}
    f.allow_positioned_transition = true
    f.pose.motion.bank_type, f.pose.motion.name, f.pose.observer_run_id = source_type, name, 'ambiguous-run'
    f.update(); f.update(); assert(f.update() and f.drawn and f.bank_type==4)
    local writes=f.frame_writes

    f.pose.motion.bank_type, f.pose.motion.frame, f.pose.observer_sequence = next_type, 20, 2
    f.highest_bank_type, f.clock = 4, 1.05
    assert(f.update() and f.bank_type==receiver_type and f.blends==1 and f.start_frame==0,
        'a candidate that already matches the outgoing node must use the existing zero start')
    f.pose.motion.frame, f.pose.observer_sequence, f.clock, f.frame = 24, 3, 1.10, 54
    assert(f.update() and f.drawn and f.frame_writes==writes+1 and f.frame==48)
    f.pose.motion.frame, f.pose.observer_sequence, f.clock, f.frame = 26, 4, 1.28, 56
    assert(f.update() and f.drawn and f.frame_writes==writes+2 and f.frame==52,
        'the same outgoing node can remain dominant beyond the estimated blend window')

    f.highest_bank_type, f.layer_end_frame = default_candidate and 6 or 4, default_candidate and 200 or 100
    f.clock, f.frame = 1.30, 87
    f.pose.observer_sequence = 5
    local aligned_frame = default_candidate and 104 or 52
    assert(f.update() and f.drawn and f.frame_writes==writes+3 and f.frame==aligned_frame,
        'without a reliable distinction the transition must retain existing frame alignment')
end

for _, spec in ipairs({{stock_idle,1100,275,2560,640}, {stock_idle,1100,1100,2560,0},
                      {'native_interaction_once',50,50,200,200}, {'native_interaction_once',50,20,0/0,0},
                      {'native_interaction_once',50,20,200,80,-1},
                      {'native_interaction_once',50,20,200,80,5,'native_interaction_once'}}) do
    local name, source_duration, source_frame, native_duration, expected, receiver_type, outgoing_name = table.unpack(spec)
    receiver_type = receiver_type or 5
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[4]=outgoing_name or 'old_walk_loop', [5]='wrong_typed_clip', [-1]='wrong_default_clip'}
    f.variant_names[receiver_type] = name==stock_idle and exact or name
    f.variant_end_frames = {[4]=100, [receiver_type]=native_duration}
    f.allow_positioned_transition = true
    f.pose.motion.bank_type, f.pose.motion.name = 4, f.variant_names[4]
    f.update(); f.update(); assert(f.update() and f.drawn)

    f.pose.motion.bank_type, f.pose.motion.name = 5, name
    f.pose.motion.frame, f.pose.motion.end_frame = source_frame, source_duration
    f.pose.observer_sequence, f.clock = 2, 1.05
    assert(f.update() and f.drawn and f.bank_type==receiver_type and f.start_frame==expected,
        ('incorrect native blend entry for %s at %s/%s with receiver duration %s'):format(
            name, source_frame, source_duration, native_duration))
    if native_duration~=native_duration then
        f.clock, f.frame = 1.10, 0
        assert(f.update() and f.frame==40, 'unusable duration metadata must keep legacy alignment available')
    end
end

do
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[4]=exact, [5]='native_interaction_once'}
    f.variant_end_frames = {[5]=200}
    f.allow_positioned_transition = true
    f.pose.motion.bank_type, f.pose.observer_run_id = 4, 'first-run'
    f.update(); f.update(); assert(f.update() and f.drawn)
    f.pose.motion.bank_type, f.pose.motion.name, f.pose.motion.frame = 5, 'native_interaction_once', 20
    f.pose.observer_sequence, f.clock = 2, 1.05
    assert(f.update() and f.start_frame==80)
    f.pose.motion.frame, f.pose.observer_sequence, f.pose.observer_run_id = 4, 1, 'replacement-run'
    f.clock, f.frame, f.layer_end_frame = 1.10, 84, 200
    assert(f.update() and f.frame==16, 'a replacement observer run must not reuse a previous seed')
end

do
    local f=fixture(0)
    f.update('H')
    f.update('H')
    assert(f.update('H') and f.drawn)
    assert(not f.update('G') and f.destroyed==1 and not f.drawn)
    assert(f.paths[7]:find('pl0001',1,true), 'a changed role must rebuild the partner model')
end

for scenario=0,3 do
    local f=fixture(scenario)
    assert(not f.update() and not f.drawn and f.root_mode==0)
    assert(f.paths[1]:find(scenario%2==0 and 'pl0001' or 'pl1001',1,true))
    assert(f.banks[0]==nil and f.banks[1].bank~=nil)
    assert(not f.update() and not f.drawn and f.changes==1)
    assert(f.update() and f.drawn and f.frame==50 and f.position.x==1)
    f.clock=1.1
    f.pose.origin.x, f.pose.observer_sequence, f.pose.motion.frame = 3, 2, 10
    assert(f.update() and f.frame==50 and f.changes==1 and f.speed<1,
        'idle phase corrections must preserve native playback')
    f.pose.motion=nil
    assert(f.update() and f.destroyed==0 and f.drawn,
        'transient missing motion must preserve an already verified avatar')
end

for scenario=0,3 do
    local f=fixture(scenario,true)
    assert(not f.update() and not f.drawn)
    local partner=scenario%2==0 and 'pl1001' or 'pl0001'
    assert(f.paths[1]:find(partner,1,true) and f.paths[2]:find(partner,1,true),
        'the solo preview must load the partner body and material')
    assert(not f.update() and f.update() and f.drawn and f.frame==50)
end

do
    local f=fixture(0)
    f.variant=true
    f.update()
    f.update()
    for _=1,3 do assert(not f.update() and not f.drawn) end
    assert(f.bank_type==4 and f.changes==2)
    assert(f.update() and f.drawn)
    f.pose.motion.id=9000
    assert(f.update() and f.drawn and f.changes==2)
end

do
    local f=fixture(0)
    local wire_type, native_type = 0x80000004, -0x7ffffffc
    f.active_bank_types = {5, wire_type}
    f.variant_names = {[-1]='wrong_native_variant', [5]=exact, [native_type]=exact}
    f.pose.motion.bank_type, f.pose.observer_run_id = wire_type, 'variant-run'
    f.update()
    f.update()
    assert(f.bank_type==native_type and f.changes==1,
        'the source bank type must win over the default collision and other equal names')
    assert(f.update() and f.drawn)

    f.pose.motion.bank_type, f.pose.observer_sequence, f.clock = 5, 2, 1.05
    assert(f.update() and f.bank_type==5 and f.blends==1 and f.changes==2,
        'a new bank type with the same motion name must transition through native blending')
    f.pose.motion.bank_type, f.pose.observer_sequence, f.clock = wire_type, 1, 1.06
    local visible, reason=f.update()
    assert(visible and reason=='stale_pose' and f.bank_type==5 and f.changes==2,
        'an old bank type cannot restart a rapid blend')
    f.pose.motion.bank_type, f.pose.observer_sequence, f.clock = 5, 2, 1.07
    assert(f.update() and f.drawn)

    f.pose.motion.name, f.pose.motion.bank_type = 'absent_requested_clip', 7
    f.pose.observer_sequence, f.clock = 3, 1.1
    visible, reason=f.update()
    assert(visible and reason=='clip_unavailable_using_previous' and f.drawn and f.changes==2 and f.bank_type==5,
        'a different native clip with the same numeric IDs must leave the verified motion playing')
    assert(f.motion_infos==1, 'an owned avatar must reuse its Lua-tracked native lookup object')
end

do
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[-1]='wrong_default_clip', [4]='wrong_same_type_clip', [5]=exact}
    f.pose.motion.bank_type = 4
    f.update()
    f.update()
    assert(f.bank_type==5 and f.changes==1 and f.update() and f.drawn,
        'the renderer may use a different receiver type when native metadata proves the same clip')
end

for _, exact_available in ipairs({false,true}) do
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[-1]=exact, [4]=exact, [5]=exact_available and stock_idle or nil}
    f.pose.motion.bank_type, f.pose.motion.name = 4, stock_idle
    f.update()
    f.update()
    assert(f.update() and f.drawn and f.changes==1 and f.bank_type==(exact_available and 5 or 4),
        'the previously verified stock idle fallback must still render, after exact native names are exhausted')
end

do
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[-1]='different_default', [4]=exact, [5]='requested_walk_loop'}
    f.pose.motion.bank_type = 4
    f.update()
    f.update()
    assert(f.update() and f.drawn)

    f.pose.motion.bank_type, f.pose.motion.name, f.pose.observer_sequence = 5, 'requested_walk_loop', 2
    f.fail_motion_info, f.clock = true, 1.05
    local visible, reason = f.update()
    assert(visible and reason=='clip_metadata_pending' and f.drawn and f.changes==1,
        'a transient native lookup failure must preserve the verified clip and avatar')
    f.fail_motion_info, f.clock = false, 2.1
    assert(f.update() and f.drawn and f.bank_type==5 and f.changes==2 and f.blends==1)
end

do
    local f=fixture(0)
    f.active_bank_types = {4, 5}
    f.variant_names = {[4]=exact, [5]='requested_walk_loop'}
    f.pose.motion.bank_type = 4
    f.pose.equipment = {weapon={joint='r_weapon'}}
    f.allow_positioned_transition = true
    f.update()
    f.update()
    assert(f.update() and f.drawn)

    f.pose.motion.bank_type, f.pose.motion.name, f.pose.observer_sequence = 5, 'requested_walk_loop', 2
    f.node_type_mismatch, f.clock, f.frame = true, 1.05, 36
    assert(f.update() and f.drawn and f.bank_type==5)
    f.clock=1.1
    assert(f.update() and f.bank_type==5, 'an unconfirmed transition is allowed its native blend window')
    for _, at in ipairs({1.3, 1.35, 1.4}) do
        f.clock=at
        assert(f.update() and f.drawn and f.held==f.pose.equipment)
    end
    assert(f.bank_type==4 and f.changes==3 and f.start_frame==36,
        'a type-mismatched native readback must restore the verified clip at its prior frame once')

    for _, at in ipairs({1.45, 2.6, 5}) do
        f.clock=at
        local visible, reason=f.update()
        assert(visible and reason=='clip_readback_rejected_using_previous' and f.drawn and f.bank_type==4
            and f.changes==3 and f.held==f.pose.equipment and f.destroyed==0,
            'repeated rejected samples must preserve verified playback, the actor and held equipment')
    end
end

do
    local f=fixture(0)
    f.active_bank_types, f.variant_names = {5}, {[5]=exact}
    f.pose.motion.bank_type = 5
    f.allow_positioned_transition = true
    f.update()
    f.update()
    assert(f.update() and f.drawn and f.frame==50)

    f.node_type_mismatch, f.pose.observer_sequence = true, 2
    for _, at in ipairs({1.1, 1.15, 1.2}) do
        f.clock=at
        assert(f.update() and f.drawn)
    end
    assert(f.changes==2 and f.start_frame==50,
        'a previously verified typed clip that drifts in place must get one phased restoration attempt')
    f.clock=1.5
    local visible, reason=f.update()
    assert(visible and reason=='clip_rollback_unverified' and f.changes==2 and f.drawn)
    f.node_type_mismatch, f.clock = false, 1.55
    visible, reason=f.update()
    assert(visible and reason=='clip_readback_rejected_using_previous' and f.changes==2)
    f.node_type_mismatch, f.clock = true, 1.6
    visible, reason=f.update()
    assert(visible and reason=='clip_rollback_unverified' and f.changes==2 and f.drawn,
        'a later drift must withdraw verified status without replaying the same restoration')
end

for _, role in ipairs({'H','G'}) do
    local f=fixture(0)
    f.update(role)
    f.update(role)
    assert(f.update(role) and f.drawn)
    f.pose.motion = {bank=1000,id=9000,name='new_walk_loop',frame=10,end_frame=50}
    f.pose.origin.x, f.pose.observer_sequence, f.clock = 3, 2, 1.1
    local visible, reason = f.update(role)
    assert(visible and reason=='clip_unavailable_using_previous' and f.drawn,
        'an unavailable motion must not replace a verified character with the fallback object')
    assert(f.parts[1].drawn and f.parts[2].drawn and f.frame==50)
    local lookups, setups = f.motion_lookups, f.bank_setups
    f.clock = 1.15
    f.instance:advance()
    assert(math.abs(f.position.x-2)<0.001, 'an unavailable motion must not interrupt position smoothing')
    assert(f.update(role) and f.motion_lookups==lookups and f.bank_setups==setups,
        'repeated packets must not rescan a missing bank each frame')
    f.now, f.clock = 106, 7
    assert(f.update(role) and f.destroyed==0 and f.position.x==3, 'valid previous motion must survive the startup deadline')
    f.extra_motion = 9000
    f.now, f.clock = 107, 8
    assert(f.update(role) and f.blends==1 and f.destroyed==0)
    f.motion_id, f.clip_name = 9000, 'new_walk_loop'
    f.clock = 8.1
    assert(f.update(role) and f.drawn and f.frame==50 and f.speed<1,
        'an available loop must take over without a visible phase seek')
end

do
    local f=fixture(0)
    f.update()
    f.update()
    assert(f.update())
    f.pose.motion.id = 9000
    f.unbound_parts = true
    assert(not f.update() and not f.drawn, 'a broken head constraint must still hide the character')
    f.unbound_parts = false
    f.clip_name = 'unexpected_native_clip'
    local shown,reason=f.update()
    assert(shown and f.drawn and f.destroyed==0 and reason=='clip_unavailable_using_previous',
        'an unresolved native clip must retain a ready owned skeleton with an explicit pending reason')
end

do
    local f=fixture(0)
    f.pose.motion.name='pl00_0160_OFF_Gazing_Idle_F_Loop'
    f.update()
    f.update()
    assert(f.update() and f.drawn and f.frame==50)
    f.pose.motion.name='a_different_clip'
    assert(f.update() and f.drawn)
    f.clock=2
    assert(f.update() and f.drawn and f.destroyed==0,
        'a slow clip confirmation must not hide the existing model')
end

do
    local f=fixture(0)
    assert(not f.update())
    assert(not f.update())
    f.pose.origin.x=5
    f.pose.observer_sequence=2
    f.clock=1.4
    f.ignore_position=true
    assert(not f.update() and not f.drawn)
    assert(not f.module.valid_motion({bank=0xffffffff+1,id=1,name='Game/Assets',frame=1,end_frame=5}))
end

do
    local f=fixture(0)
    f.update()
    f.update()
    assert(f.update() and f.drawn)
    f.ready=false
    local visible, reason = f.update()
    assert(not visible and not f.drawn, 'a lost mesh suppressed the visible fallback')
    assert(reason == 'mesh_or_skeleton_pending', 'missing render readiness was invisible to diagnostics')
    f.ready=true
    assert(f.update() and f.drawn)
end

do
    local f=fixture(0)
    f.update(); f.update(); assert(f.update())
    local before=f.position_writes
    for i=1,120 do
        f.clock=f.clock+1/120
        if i%6==0 then
            f.pose.observer_sequence=f.pose.observer_sequence+1
            assert(f.update())
        else
            f.instance:advance()
        end
    end
    assert(f.position_writes==before, 'stationary avatar incurred '..(f.position_writes-before)..' transform writes')
    f.position={x=2,y=2,z=3}
    assert(f.update() and f.position.x==1, 'external displacement must be repaired')
    f.pose.origin.x=2
    for i=1,48 do
        f.clock=f.clock+1/120
        if i%6==0 then
            f.pose.observer_sequence=f.pose.observer_sequence+1
            assert(f.update())
        else
            f.instance:advance()
        end
        if i==24 then before=f.position_writes end
    end
    assert(f.position.x==2 and f.position_writes==before, 'repeat packets kept a completed movement alive')
end
do
    local f=fixture(0, true)
    local called, owned=false, false
    f.module.on_inspector_sample=function(preview, player, object)
        called=preview and player~=nil
        if object then owned=object~=player end
        error('isolated inspector read failed')
    end
    f.update(); f.update()
    assert(f.update() and f.drawn and called and owned, 'inspection must not interrupt the renderer')
end
do
    local campaign=fixture(0)
    campaign.update()
    assert(type(campaign.instance.preview_root)=='function' and campaign.instance:preview_root()==nil,
        'campaign renderer exposed a root for the explicit physics preview')
    local preview=fixture(0,true)
    preview.update()
    assert(preview.instance:preview_root():get_address()==30,'preview root was not the freshly created avatar')
    local cleared=false
    preview.before_clear=function() assert(preview.destroyed==0);cleared=true end
    preview.instance:clear()
    assert(cleared,'preview destroyed its root without notifying the native controller owner')
    assert(preview.instance:preview_root()==nil,'retired preview root survived cleanup')
end
do
    local f=fixture(0,true)
    f.update();f.update();assert(f.update() and #f.parts>0)
    f.pose.observer_run_id='cleanup-run';f.pose.observer_sequence=2;f.pose.origin.x=3;f.clock=1.1;f.update()
    f.fail_part_destroy=true
    local ok=pcall(f.instance.clear,f.instance)
    assert(not ok and f.destroyed==1,'failed child cleanup prevented the owned root fallback')
    assert(not f.instance:preview_root(),'queued root destruction still exposed a usable preview')
    local writes=f.position_writes;f.clock=1.15;f.instance:advance()
    assert(f.position_writes==writes,'teardown retry moved a root already pending native destruction')
    f.fail_part_destroy=false
    f.instance:clear()
    assert(f.destroyed==1 and f.removed_parts==#f.parts,'retry repeated native root destruction')
end
do
    local f=fixture(0,true)
    f.pose.observer_run_id='preview-run'
    f.update();f.update();assert(f.update())
    f.clock=1.1;f.pose.origin.x=3;f.pose.observer_sequence=2;assert(f.update())
    local cleared=false
    f.before_clear=function() assert(f.destroyed==0);cleared=true end
    f.clock=1.15;f.ignore_position=true
    assert(f.instance:advance()==false and cleared and f.destroyed==1,
        'internal advance failure bypassed native controller cleanup')
end
print('Campaign avatar: stock models, owned bank copy, native clip readback, phase and motion fallback passed')
