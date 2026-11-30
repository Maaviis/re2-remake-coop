-- Animate an owned visual object from the local campaign's installed motion banks.
local M = {}
local held = require("re2_coop.held_equipment")
local motion_identity = require("re2_coop.motion_identity")
local root = "SectionRoot/Character/Player/"
local character_assets = {
    [0] = {folder = "pl0000", body = "pl0001", head = "pl0050", hair = "pl0070"},
    [1] = {folder = "pl1000", body = "pl1001", head = "pl1050", hair = "pl1070"},
}
character_assets[2], character_assets[3] = character_assets[0], character_assets[1]
local other_character = {[0]=1, [1]=0, [2]=3, [3]=2}
local motion_name, mesh_name = "via.motion.Motion", "via.render.Mesh"
local layer_name, bank_name = "via.motion.TreeLayer", "via.motion.DynamicMotionBank"
local max_dynamic_banks, startup_window = 64, 5
local root_motion_none = 0 -- via.motion.RootPlayMode.None on RE2 TDB 70.
local max_pose_gap, max_blend_distance_squared = 0.35, 16
local clip_blend_frames, clip_blend_window = 6.0, 0.22
local max_speed_correction, phase_deadband_frames = 0.18, 2

local function finite(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function uint32(value)
    return math.type(value) == "integer" and value >= 0 and value <= 0xffffffff
end

function M.valid_motion(value)
    return type(value) == "table" and uint32(value.bank) and uint32(value.id)
        and (value.bank_type == nil or uint32(value.bank_type))
        and (value.list == nil or value.bank_type~=nil and motion_identity.valid_list(value.list))
        and type(value.name) == "string" and #value.name <= 128 and value.name:match("^[%w_%-]+$") ~= nil
        and finite(value.frame) and finite(value.end_frame) and value.end_frame > 0
        and value.frame >= 0 and value.frame <= value.end_frame
end

local function same_clip(a, b)
    return a and a.bank == b.bank and a.id == b.id and a.name == b.name and a.bank_type == b.bank_type and a.list==b.list
end

local function holder(kind, path)
    local resource = assert(sdk.create_resource(kind, path), "missing avatar resource")
    return assert(resource:create_holder_global(kind .. "Holder"), "missing avatar holder")
end

local function mesh_ready(renderer)
    return sdk.is_managed_object(renderer) and renderer:call("get_MeshReady")
        and renderer:call("get_MaterialReady") and renderer:call("get_SkinningMesh")
end

local function instance(name)
    local object = assert(sdk.create_instance(name), "could not allocate " .. name)
    local ctor = sdk.find_type_definition(name):get_method(".ctor()")
    if ctor then ctor:call(object) end
    return object
end

local bank_properties = {
    {"Priority", "System.Int32"}, {"Order", "System.Int32"},
    {"OverwriteBankID", "System.Boolean"}, {"BankID", "System.UInt32"},
    {"OverwriteBankType", "System.Boolean"}, {"BankType", "System.UInt32"},
    {"OverwriteBankTypeMaskBit", "System.Boolean"}, {"BankTypeMaskBit", "System.UInt32"},
}
local bank_accessors

local function bank_method(definition, name, result, parameter)
    local method = assert(definition:get_method(name))
    local params = method:get_param_types()
    assert(not method:is_static() and method:get_return_type():get_full_name() == result)
    assert(#params == (parameter and 1 or 0) and (not parameter or params[1]:get_full_name() == parameter))
    return method
end

local function copy_dynamic_bank(source, bank, list)
    if not bank_accessors then
        local base = assert(sdk.find_type_definition("via.motion.DynamicMotionBankBase"))
        local bound = {base=base, ctor=bank_method(sdk.find_type_definition(bank_name), ".ctor()", "System.Void")}
        for index, property in ipairs(bank_properties) do
            bound[index] = {
                get=bank_method(base, "get_" .. property[1], property[2]),
                set=bank_method(base, "set_" .. property[1], "System.Void", property[2]),
            }
        end
        bank_accessors = bound
    end
    assert(source:get_type_definition():is_a(bank_accessors.base))
    local owned = assert(sdk.create_instance(bank_name))
    assert(owned:get_type_definition():is_a(bank_accessors.base) and owned:get_address() ~= source:get_address())
    owned:add_ref()
    bank_accessors.ctor:call(owned)
    if bank then owned:call("set_MotionBank", bank) end
    if list then owned:call("set_MotionList", list) end
    for _, field in ipairs(bank_accessors) do
        local value = field.get:call(source)
        assert(value ~= nil)
        field.set:call(owned, value)
        assert(field.get:call(owned) == value)
    end
    return owned
end

local function copy_banks(source)
    local common = source:call("get_MotionBankAsset")
    local joints = source:call("get_JointMap")
    local bank_type = source:call("get_TargetBankType")
    local count = source:call("getDynamicMotionBankCount")
    if not common or not joints or not uint32(bank_type) or not uint32(count) or count > max_dynamic_banks then
        return nil
    end
    local banks = {}
    for index = 1, count do
        local source_bank = source:call("getDynamicMotionBank(System.Int32)", index - 1)
        if source_bank then
            local bank, list = source_bank:call("get_MotionBank"), source_bank:call("get_MotionList")
            if bank or list then
                local copied, owned = pcall(copy_dynamic_bank, source_bank, bank, list)
                if not copied then return nil end
                banks[index] = {object=owned, bank=bank, list=list}
            end
        end
    end
    return {common=common, joints=joints, bank_type=bank_type, count=count, banks=banks}
end

local function configure_banks(motion, source)
    motion:call("set_JointMap", source.joints)
    motion:call("set_TargetBankType", source.bank_type)
    motion:call("set_MotionBankAsset", source.common)
    motion:call("setDynamicMotionBankCount(System.Int32)", source.count)
    for index, bank in pairs(source.banks) do
        motion:call("setDynamicMotionBank(System.Int32, via.motion.DynamicMotionBank)", index - 1, bank.object)
    end
    motion:call("setupMotionBank()")
end

local function compatible_idle_name(selected, name)
    -- The installed BareHand bank resolves this observed Leon idle to its KFF variant.
    return selected.bank == 1000 and selected.id == 160
        and selected.name == "pl00_0160_OFF_Gazing_Idle_F_Loop"
        and name == "pl00_0160_KFF_Gazing_Idle_F_Loop"
end

local function matches_node(motion, selected, local_bank_type, native_name)
    if not motion or motion:call("get_MotionBankID") ~= (selected.native_bank or selected.bank)
        or motion:call("get_MotionID") ~= selected.id then return false end
    local name = motion:call("get_MotionName")
    if selected.bank_type ~= nil then
        if name ~= native_name then return false end
        if selected.list then return motion_identity.read_bank_type(motion)==selected.bank_type end
        if local_bank_type == -1 then return true end
        return motion_identity.read_bank_type(motion) == (local_bank_type & 0xffffffff)
    end
    return name == selected.name or compatible_idle_name(selected, name)
end

local function for_native_lookup(selected, alias)
    if not alias then return selected end
    return {bank=alias,bank_type=selected.bank_type,id=selected.id,name=selected.name,list=selected.list}
end

local function continuous_loop(name)
    name = name:lower()
    return name:match("_loop$") ~= nil
        and (name:find("idle", 1, true) or name:find("walk", 1, true)
            or name:find("jog", 1, true) or name:find("run", 1, true)) ~= nil
end

local function set_playback_speed(state, speed)
    if state.speed ~= speed then
        state.layer:call("set_Speed", speed)
        state.speed = speed
    end
end

local function align(state, selected, smooth, preserve_frame)
    local layer = state.layer
    local end_frame, frame = layer:call("get_EndFrame"), layer:call("get_Frame")
    if not finite(end_frame) or end_frame <= 0 or not finite(frame) then return false end
    local target = selected.frame / selected.end_frame * end_frame
    if smooth then
        -- The native loop advances continuously. Use the shortest phase error
        -- across its end and correct it through speed without seeking on packets.
        local half = end_frame * 0.5
        local error_frames = (target - frame + half) % end_frame - half
        local correction = 0
        if math.abs(error_frames) > phase_deadband_frames then
            correction = math.max(-max_speed_correction, math.min(max_speed_correction, error_frames / end_frame * 2))
        end
        set_playback_speed(state, 1 + correction)
        return true, math.max(0, math.min(end_frame, frame))
    end
    set_playback_speed(state, 1)
    if not preserve_frame and math.abs(frame - target) > 3 then
        layer:call("set_Frame(System.Single)", target)
        local readback = layer:call("get_Frame")
        if not finite(readback) or math.abs(readback - target) > 2 then return false end
        frame = readback
    end
    return true, math.max(0, math.min(end_frame, frame))
end

local function matches_transform(transform, p, q)
    local read_p, read_q = transform:get_position(), transform:get_rotation()
    local delta = (read_p.x-p.x)^2 + (read_p.y-p.y)^2 + (read_p.z-p.z)^2
    local length = math.sqrt(read_q.x^2 + read_q.y^2 + read_q.z^2 + read_q.w^2)
    local dot = (read_q.x*q.x + read_q.y*q.y + read_q.z*q.z + read_q.w*q.w) / length
    return delta <= 0.000001 and math.abs(dot) >= 0.99999 and math.abs(dot) <= 1.00001
end

local function place(transform, pose, unchanged)
    local p, q = pose.origin, pose.rotation
    if unchanged and matches_transform(transform, p, q) then return true end
    transform:set_position(Vector4f.new(p.x, p.y, p.z, 1), false)
    transform:set_rotation(Quaternion.new(q.w, q.x, q.y, q.z))
    return matches_transform(transform, p, q)
end

local function interpolate_rotation(a,b,fraction)
    local sign = (a.x*b.x + a.y*b.y + a.z*b.z + a.w*b.w) < 0 and -1 or 1
    local weight = fraction * sign
    local x,y,z,w = a.x*(1-fraction)+b.x*weight, a.y*(1-fraction)+b.y*weight,
        a.z*(1-fraction)+b.z*weight, a.w*(1-fraction)+b.w*weight
    local length = math.sqrt(x*x + y*y + z*z + w*w)
    return {x=x/length,y=y/length,z=z/length,w=w/length}
end

local function render_pose(track, now)
    if not track.from then return track.target end
    local fraction = (now - track.at) / track.duration
    if fraction >= 1 or fraction < 0 then
        track.from = nil
        return track.target
    end
    local a, b = track.from.origin, track.target.origin
    local p = {x=a.x+(b.x-a.x)*fraction, y=a.y+(b.y-a.y)*fraction, z=a.z+(b.z-a.z)*fraction}
    local head = track.target.head
    if head and track.from.head then head=interpolate_rotation(track.from.head, head, fraction) end
    return {origin=p, rotation=interpolate_rotation(track.from.rotation,track.target.rotation,fraction), head=head}
end

local function track_pose(track, pose, now)
    local run, sequence = pose.observer_run_id, pose.observer_sequence
    if track and track.run == run and sequence <= track.sequence then return track end
    local p, q = pose.origin, pose.rotation
    local raw, head = pose.head_rotation
    if raw and finite(raw[1]) and finite(raw[2]) and finite(raw[3]) and finite(raw[4]) then
        local norm=math.sqrt(raw[1]^2+raw[2]^2+raw[3]^2+raw[4]^2)
        if norm >= 0.99 and norm <= 1.01 then
            head={x=raw[1]/norm,y=raw[2]/norm,z=raw[3]/norm,w=raw[4]/norm}
        end
    end
    if track and track.run == run then
        local origin, rotation = track.target.origin, track.target.rotation
        local old = track.target.head
        local same_head = old==head or (old and head and old.x==head.x and old.y==head.y and old.z==head.z and old.w==head.w)
        if same_head and origin.x == p.x and origin.y == p.y and origin.z == p.z
            and rotation.x == q.x and rotation.y == q.y and rotation.z == q.z and rotation.w == q.w then
            track.sequence, track.last_sample_at = sequence, now
            return track
        end
    end
    local target = {head=head,origin={x=p.x,y=p.y,z=p.z}, rotation={x=q.x,y=q.y,z=q.z,w=q.w}}
    local next_pose = {target=target, run=run, sequence=sequence, at=now, last_sample_at=now}
    if track and track.run == run then
        local interval = now-track.last_sample_at
        local previous = render_pose(track, now)
        local prior = previous.origin
        local distance = (p.x-prior.x)^2+(p.y-prior.y)^2+(p.z-prior.z)^2
        if interval > 0 and interval <= max_pose_gap and distance <= max_blend_distance_squared then
            next_pose.from, next_pose.duration = previous, math.min(interval, 0.15)
        end
    end
    return next_pose
end

local function enum_value(name, key)
    local definition = sdk.find_type_definition(name)
    local field = definition and definition:get_field(key)
    return field and field:get_data(nil)
end

local function signed_bank_type(kind)
    return kind > 0x7fffffff and kind - 0x100000000 or kind
end

local function clip_bank_types(motion, selected)
    local variants, seen = {}, {}
    if motion:call("hasMotion(System.UInt32, System.UInt32)", selected.bank, selected.id) == true then
        variants[1], seen[-1] = -1, true
    end
    -- A shared bank ID may select a different weapon or costume variant.
    local count = motion:call("getActiveMotionBankCount")
    if not uint32(count) or count > 256 then return variants end
    for index = 0, count - 1 do
        local bank = motion:call("getActiveMotionBank(System.UInt32)", index)
        if bank and bank:call("get_BankID") == selected.bank then
            local kind = bank:call("get_BankType")
            if uint32(kind) then
                kind = signed_bank_type(kind)
                if not seen[kind] and motion:call("hasMotion(System.UInt32, System.UInt32, System.Int32)",
                        selected.bank, selected.id, kind) == true then
                    variants[#variants+1], seen[kind] = kind, true
                end
            end
        end
    end
    return variants
end

local function verified_bank_types(state, selected)
    state.motion_lookup = state.motion_lookup or motion_identity.new_lookup()
    local motion = state.motion
    local function resolve_clip(kind)
        return motion_identity.read_clip(state.motion_lookup, motion, selected.bank, selected.id, kind,
            selected.bank_type==0xffffffff and kind==-1)
    end

    -- Query the native metadata before changing a live layer. The same IDs can
    -- resolve to a different clip in a bank with another type.
    local source_type = signed_bank_type(selected.bank_type)
    local source_name, source_end = resolve_clip(source_type)
    local verified, compatible, compatible_name = {}, {}, nil
    local verified_end, compatible_end
    if source_name == selected.name then
        verified[1], verified_end = source_type, source_end
    elseif compatible_idle_name(selected, source_name) then
        compatible[1], compatible_name, compatible_end = source_type, source_name, source_end
    end
    for _, kind in ipairs(clip_bank_types(motion, selected)) do
        if kind ~= source_type then
            local name, end_frame = resolve_clip(kind)
            if name == selected.name then
                if #verified == 0 then verified_end = end_frame end
                verified[#verified+1] = kind
            elseif compatible_idle_name(selected, name) then
                if #compatible == 0 then compatible_end = end_frame end
                compatible[#compatible+1], compatible_name = kind, name
            end
        end
    end
    if #verified > 0 then return verified, selected.name, verified_end end
    return compatible, compatible_name, compatible_end
end

function M.new(preview, clock, before_preview_clear)
    assert(before_preview_clear==nil or (preview==true and type(before_preview_clear)=='function'))
    if sdk.get_tdb_version() ~= 70 then return nil end
    local definition = assert(sdk.find_type_definition("via.GameObject"))
    local create = assert(definition:get_method("create(System.String)"))
    local destroy = assert(definition:get_method("destroy(via.GameObject)"))
    assert(create:is_static() and destroy:is_static(), "unsupported avatar object API")
    local motion_type, mesh_type = assert(sdk.typeof(motion_name)), assert(sdk.typeof(mesh_name))
    if not clock then
        local uptime = assert(sdk.find_type_definition("via.Application"):get_method("get_UpTimeSecond"))
        clock = function() return uptime:call(nil) end
    end
    local crossfade = enum_value("via.motion.InterpolationMode", "CrossFade")
    local smooth_curve = enum_value("via.motion.InterpolationCurve", "Smooth")
    local self = {}
    local state, retry_at, retry_reason
    local rejected_body, rejected_run
    local retiring_state,rebuild_run,rebuild_sequence

    local function native_valid(object)
        if not object then return false end
        local managed=sdk.is_managed_object(object)
        if managed==false then return false end
        if managed~=true then return nil end
        local ok,valid=pcall(object.call,object,'get_Valid')
        if ok and type(valid)=='boolean' then return valid end
    end

    local function draw_object(object, enabled)
        if object:call("get_DrawSelf") == enabled then return end
        object:call("set_DrawSelf", enabled)
        assert(object:call("get_DrawSelf") == enabled, "avatar visibility readback failed")
    end

    local function visible(enabled)
        draw_object(state.object, enabled)
        for _, part in ipairs(state.parts) do draw_object(part.object, enabled) end
        if not enabled and state.held then state.held:clear() end
        state.showing = enabled
    end

    local function request_clear()
        local failure
        local function cleanup(action)
            local ok,reason=pcall(action)
            if not ok then failure=failure or reason end
        end
        local owned=state or retiring_state
        if owned and (state or owned.retry_cleanup) then
            if owned.list_loader then retiring_state=owned end
            owned.retry_cleanup=false
            owned.showing=false
            -- Internal rejection/advance paths also own the root teardown.
            -- The preview capsule must be disabled before any root is destroyed.
            if before_preview_clear and not owned.preview_cleared then
                cleanup(function() before_preview_clear();owned.preview_cleared=true end)
            end
            if owned.held then cleanup(function() owned.held:clear();owned.held=nil end) end
            local function destroy_part(part)
                if part.destroy_requested then return end
                local valid
                if retiring_state then valid=native_valid(part.object) else valid=sdk.is_managed_object(part.object) end
                if valid==false then part.native_retired=true;part.destroy_requested=true;return end
                if valid~=true then owned.retry_cleanup=true;return end
                pcall(draw_object,part.object,false)
                cleanup(function()
                    destroy:call(nil,part.object)
                    part.destroy_requested=true
                end)
            end
            for _,part in ipairs(owned.parts) do destroy_part(part) end
            destroy_part(owned)
        end
        -- Retain state for retry on failure, but always attempt the owned root.
        if failure then owned.retry_cleanup=true;error(failure) end
        state, retry_at, retry_reason = nil, nil, nil
        rejected_body, rejected_run = nil, nil
    end

    local function retirement_complete()
        if not retiring_state then return true end
        if retiring_state.retry_cleanup then return false end
        if not retiring_state.native_retired and native_valid(retiring_state.object)~=false then return false end
        for _,part in ipairs(retiring_state.parts) do
            if not part.native_retired and native_valid(part.object)~=false then return false end
        end
        retiring_state=nil
        return true
    end

    function self:clear()
        request_clear()
        -- External owners discard this handle after a successful clear.
        if not retirement_complete() then error('owned avatar retirement pending') end
    end

    local function retire_owned(pose,reason)
        -- Hold the bank wrappers, resources, root and parts through deferred
        -- native destruction, including an unverified rollback.
        retiring_state=state
        rebuild_run,rebuild_sequence=pose.observer_run_id,pose.observer_sequence
        request_clear()
        return false,reason
    end

    local function reject_body(body, run)
        request_clear()
        rejected_body, rejected_run = body, run
        return false, 'observed_body_unavailable'
    end

    local function bind_mesh(part, model)
        local path = root .. state.assets.folder .. "/" .. model .. "/" .. model
        part.mesh = holder("via.render.MeshResource", path .. ".mesh")
        part.material = holder("via.render.MeshMaterialResource", path .. ".mdf2")
        part.renderer = assert(part.object:call("createComponent(System.Type)", mesh_type))
        part.renderer:call("setMesh(via.render.MeshResourceHolder)", part.mesh)
        part.renderer:call("set_Material(via.render.MeshMaterialResourceHolder)", part.material)
    end

    local function add_part(name, model)
        local object = assert(create:call(nil, name), "could not create avatar part")
        local part = {object=object}
        state.parts[#state.parts+1] = part
        draw_object(object, false)
        local transform = assert(object:call("get_Transform"))
        transform:call("setParent(via.Transform, System.Boolean)", state.transform, false)
        transform:call("set_SameJointsConstraint", true)
        part.transform = transform
        bind_mesh(part, model)
    end

    local function build(player, assets, body, pose)
        local source = player:call("getComponent(System.Type)", motion_type)
        local banks = source and copy_banks(source)
        if not banks then return false end
        local name = preview and "RE2CoopSoloPreview" or "RE2CoopCampaignAvatar"
        local object = assert(create:call(nil, name), "could not create avatar")
        assert(object:get_address() ~= player:get_address(), "avatar aliases the local player")
        state = {object=object, assets=assets, body=body, banks=banks, parts={}, player=player, motion_source=source,
            deadline=os.time()+startup_window}
        state.transform = assert(object:call("get_Transform"))
        visible(false)
        assert(place(state.transform, pose), "initial avatar pose readback failed")
        if body == assets.body then
            bind_mesh(state, body)
        elseif not pcall(bind_mesh, state, body) then
            return false, 'observed_body_unavailable'
        end
        state.motion = assert(object:call("createComponent(System.Type)", motion_type))
        assert(state.motion:get_address() ~= source:get_address(), "avatar motion aliases the local player")
        configure_banks(state.motion, banks)
        state.motion:call("set_RootMotion", root_motion_none)
        assert(state.motion:call("get_RootMotion") == root_motion_none, "could not disable avatar root motion")
        state.motion:call("setLayerCount(System.UInt32)", 1)
        if not state.motion:call("getLayer(System.UInt32)", 0) then
            state.motion:call("setLayer(System.UInt32, via.motion.TreeLayer)", 0, instance(layer_name))
        end
        add_part(name .. "Head", assets.head)
        add_part(name .. "Hair", assets.hair)
        return true
    end

    local function parts_ready()
        local head = state.transform:call("getJointByName", "head")
        if not head then return false end
        for _, part in ipairs(state.parts) do
            if not mesh_ready(part.renderer) then return false end
            local parent = part.transform:call("get_Parent")
            local joint = part.transform:call("getJointByName", "head")
            local constraint = joint and joint:call("get_ConstraintJoint")
            if not parent or parent:get_address() ~= state.transform:get_address()
                or not part.transform:call("get_SameJointsConstraint")
                or not constraint or constraint:get_address() ~= head:get_address() then return false end
        end
        return true
    end

    local function init_layer(now)
        if not sdk.is_managed_object(state.motion) then return false end
        if not mesh_ready(state.renderer) or not state.motion:call("get_JointsConstructed") then
            if state.bank_retry_at == nil or now >= state.bank_retry_at then
                state.motion:call("setupMotionBank()")
                state.bank_retry_at = now + 1
            end
            return false
        end
        local layer = state.motion:call("getLayer(System.UInt32)", 0)
        if not layer then return false end
        if state.layer and sdk.is_managed_object(state.layer)
            and layer:get_address() == state.layer:get_address() then return true end
        layer:call("set_LocalBankType", -1)
        layer:call("set_BlendRate", 1.0)
        layer:call("set_Speed", 1.0)
        layer:call("setup()")
        state.layer, state.selected, state.aligned, state.missing, state.phase_seed = layer, nil, nil, nil, nil
        state.verified, state.rejected, state.rejected_run, state.rollback_until = nil, nil, nil, nil
        state.has_verified_animation = false
        state.speed = 1
        return true
    end

    local function play_variant(selected, bank_type, frame, blend)
        local bank=selected.native_bank or selected.bank
        state.layer:call("set_LocalBankType", bank_type)
        if blend then
            state.layer:call(
                "changeMotion(System.UInt32, System.UInt32, System.Single, System.Single, via.motion.InterpolationMode, via.motion.InterpolationCurve)",
                bank, selected.id, frame, clip_blend_frames, crossfade, smooth_curve)
        else
            state.layer:call("changeMotion(System.UInt32, System.UInt32, System.Single)", bank, selected.id, frame)
        end
    end

    local function next_variant(start_frame)
        local index = state.variant + 1
        local bank_type = state.variants[index]
        if bank_type == nil then return false end
        state.variant, state.clip_checks = index, 0
        local blend = index == 1 and state.blend_until
        if blend and start_frame then
            -- The outgoing node must be distinguishable from the seeded candidate at readback.
            local ok, ambiguous = pcall(function()
                local outgoing = state.layer:call("get_HighestWeightMotionNode")
                if not outgoing then return true end
                if not matches_node(outgoing, state.selected, -1, state.native_clip_name) then return false end
                if bank_type == -1 then return true end
                local outgoing_kind = motion_identity.read_bank_type(outgoing)
                return outgoing_kind == nil or outgoing_kind == (bank_type & 0xffffffff)
            end)
            if not ok or ambiguous then start_frame = nil end
        end
        state.phase_seed = nil
        play_variant(state.selected, bank_type, blend and start_frame or 0.0, blend)
        if blend and start_frame then state.phase_seed = {run=state.input_run, deadline=blend} end
        return true
    end

    local function reject_variant(at)
        local verified = state.verified
        state.rejected, state.selected = state.selected, verified.clip
        state.rejected_run = state.input_run
        state.native_clip_name = verified.name
        state.variants, state.variant, state.clip_checks = {verified.kind}, 1, 0
        state.aligned, state.blended_entry, state.blend_until, state.phase_seed = nil, nil, nil, nil
        local ok = pcall(play_variant, verified.clip, verified.kind, verified.frame,
            state.showing and crossfade and smooth_curve)
        state.rollback_until = ok and at + clip_blend_window or at
        return ok and 'clip_rollback_pending' or 'clip_rollback_unverified'
    end

    local function rejected_reason(at)
        local verified = state.verified
        local ok, restored = pcall(function()
            local node = state.layer:call("get_HighestWeightMotionNode")
            return matches_node(node, verified.clip, verified.kind, verified.name)
        end)
        if not ok or not restored then
            return state.rollback_until and at < state.rollback_until
                and 'clip_rollback_pending' or 'clip_rollback_unverified'
        end
        state.rollback_until = nil
        return 'clip_readback_rejected_using_previous'
    end

    local function cancel_list(at,reject)
        local pending=state.list_pending
        if not pending then return true end
        local ok,restored=pcall(state.list_loader.finish,state.list_loader,pending,false)
        if not ok or not restored then state.list_rollback_failed=true;return false end
        if state.list_witness then state.list_witness:invalidate() end
        state.list_pending,state.list_pending_deadline,state.list_pending_run=nil,nil,nil
        if state.verified then
            state.selected=pending
            reject_variant(at)
            if not reject then state.rejected,state.rejected_run,state.rollback_until=nil,nil,nil end
        else
            state.selected,state.aligned=nil,nil
        end
        return true
    end

    local function select_clip(selected, at)
        if state.list_loader and state.list_loader:reserved(selected.bank) then
            return false,'motion_list_alias_reserved'
        end
        local missing = state.missing
        if same_clip(missing, selected) and at < missing.retry_at then return false, missing.reason end
        if selected.list and not motion_identity.list_for_character(selected.list,state.assets.folder) then
            return false,'motion_list_character_mismatch'
        end
        local checked, variants, native_name, native_end = true, nil, nil, nil
        if selected.list then
            if not state.motion_lookup then
                local ok,lookup=pcall(motion_identity.new_lookup)
                if not ok then return false,'clip_metadata_pending' end
                state.motion_lookup=lookup
            end
        elseif selected.bank_type ~= nil then
            checked, variants, native_name, native_end = pcall(verified_bank_types, state, selected)
        else
            variants = clip_bank_types(state.motion, selected)
        end
        local alias=state.list_loader and state.list_loader:alias_for(selected)
        if checked and selected.list and not state.list_pending and not alias then
            if state.list_witness==nil then
                local ok,reader=pcall(motion_identity.new_list_reader,function() return os.time() end)
                state.list_witness=ok and reader or false
            end
            local witnessed
            if state.list_witness then
                local ok,value=pcall(state.list_witness.read,state.list_witness,state.motion,selected)
                if ok then witnessed=value end
            end
            if witnessed~=selected.list then
                if state.list_loader==nil then
                    local ok,reader=pcall(motion_identity.new_list_loader,state.motion,state.motion_source,state.assets.folder)
                    state.list_loader=ok and reader or false
                end
                if state.list_loader then
                    local ok,loaded,added=pcall(state.list_loader.load,state.list_loader,selected)
                    if ok and loaded and added then
                        -- Loading the native asset is not clip or playback confirmation.
                        state.list_pending={list=selected.list,bank=selected.bank,bank_type=selected.bank_type,
                            id=selected.id,name=selected.name}
                        state.list_pending_deadline,state.list_pending_run=state.deadline,state.input_run
                        if state.list_witness then state.list_witness:invalidate() end
                        state.missing=nil
                        return false,'motion_list_pending'
                    end
                    if state.list_loader:unsafe() then
                        state.list_rollback_failed=true
                        return false,'motion_list_rollback_failed'
                    end
                    if not ok or not loaded then return false,'motion_list_unavailable' end
                else
                    return false,'motion_list_unavailable'
                end
            end
        end
        if selected.list then
            local kind=signed_bank_type(selected.bank_type)
            local native=for_native_lookup(selected,alias)
            local ok,name,duration=pcall(motion_identity.read_clip,state.motion_lookup,state.motion,native.bank,selected.id,kind,true)
            if not ok or name==nil then return false,'motion_list_pending' end
            if name~=selected.name then
                if state.list_pending then cancel_list(at,true) end
                return false,'motion_list_clip_mismatch'
            end
            local known,resource=false,nil
            if state.list_witness then
                known,resource=pcall(state.list_witness.read,state.list_witness,state.motion,native)
            end
            if not known or resource~=selected.list then return false,'motion_list_resource_pending' end
            -- A matching default/other bank does not confirm a resource-bound clip.
            checked,variants,native_name,native_end=true,{kind},name,duration
        end
        if not checked or #variants == 0 then
            local reason = not checked and 'clip_metadata_pending' or nil
            state.missing = {bank=selected.bank, id=selected.id, name=selected.name, bank_type=selected.bank_type,list=selected.list,
                retry_at=at+1, reason=reason}
            if checked then state.motion:call("setupMotionBank()") end
            return false, reason
        end
        local verified = state.verified
        if selected.bank_type ~= nil and verified and state.selected == verified.clip then
            local ok, frame = pcall(state.layer.call, state.layer, "get_Frame")
            verified.frame = ok and finite(frame) and frame >= 0 and frame or 0.0
        end
        state.variants, state.blend_until, state.missing = variants, nil, nil
        state.native_clip_name = native_name
        set_playback_speed(state, 1)
        local start_frame
        if state.selected and state.showing and crossfade and smooth_curve then
            state.blend_until = at + clip_blend_window
            if finite(native_end) and native_end > 0 then
                local phase = selected.frame / selected.end_frame
                if native_name:lower():match('_loop$') then phase = phase % 1 end
                start_frame = phase * native_end
            end
        end
        -- A visible native crossfade already advances the incoming clip. Seeking
        -- after it becomes dominant would replace the blended pose with a jump.
        state.blended_entry = state.blend_until ~= nil
        state.selected = {bank=selected.bank, id=selected.id, name=selected.name, bank_type=selected.bank_type,list=selected.list,
            native_bank=alias,continuous_loop=continuous_loop(selected.name)}
        state.aligned, state.variant = nil, 0
        next_variant(start_frame)
        return true
    end

    local function place_head(rendered)
        if not rendered.head or state.head_unavailable then return end
        local ok = pcall(function()
            local joint=state.transform:call("getJointByName","head")
            local q=rendered.head
            if joint then joint:call("set_Rotation",Quaternion.new(q.w,q.x,q.y,q.z)) end
        end)
        state.head_unavailable=not ok
    end

    local function apply_pose(pose, at)
        state.track = track_pose(state.track, pose, at)
        local rendered = render_pose(state.track, at)
        local placed = place(state.transform, rendered, rendered == state.placed)
        state.placed = placed and rendered or nil
        if placed then place_head(rendered) end
        visible(placed)
        if placed and (pose.equipment or state.held) then
            state.held = state.held or held.new()
            if state.held then state.held:update(state.transform, pose.equipment, true, state.player) end
        end
        return placed
    end

    local function retain_pose(pose, at, reason)
        if state.has_verified_animation and sdk.is_managed_object(state.motion)
            and sdk.is_managed_object(state.layer) and mesh_ready(state.renderer)
            and state.motion:call("get_JointsConstructed") and parts_ready() then
            -- Clip readback can lag behind a native transition. Keep the owned
            -- skeleton and attachments while accepting current root movement.
            state.deadline = os.time() + startup_window
            return apply_pose(pose, at), reason
        end
        visible(false)
        return false, reason
    end

    function self:advance(at)
        if not (state and state.showing and not state.destroy_requested and state.track) then return end
        if state.list_loader and (native_valid(state.object)~=true or native_valid(state.motion)~=true) then
            request_clear();return false
        end
        if not state.track.from and not state.track.target.head then return end
        local moving = state.track.from ~= nil
        local rendered = render_pose(state.track, at or clock())
        if not sdk.is_managed_object(state.object) or (moving and not place(state.transform,rendered)) then
            request_clear()
            return false
        end
        place_head(rendered)
    end

    function self:update(player, pose, viewer_role, sample_time)
        if rebuild_sequence and pose.observer_run_id==rebuild_run then
            if pose.observer_sequence<rebuild_sequence then return false,'stale_pose' end
            rebuild_sequence=pose.observer_sequence
        end
        if retiring_state then
            request_clear()
            if not retirement_complete() then return false,'motion_list_cache_retiring' end
        end
        if M.on_inspector_sample then
            pcall(M.on_inspector_sample, preview == true, player, state and state.object)
        end
        if viewer_role ~= 'H' and viewer_role ~= 'G' then request_clear(); return false, 'avatar_role_missing' end
        if state and state.input_run == pose.observer_run_id and state.input_sequence
            and pose.observer_sequence < state.input_sequence then
            return state.showing, 'stale_pose'
        end
        if state and state.phase_seed and state.phase_seed.run ~= pose.observer_run_id then
            state.phase_seed = nil
        end
        local selected = pose.motion
        if state and state.list_loader and (native_valid(state.object)~=true or native_valid(state.motion)~=true
            or not state.list_loader:owns_aliases()) then
            return retire_owned(pose,'motion_list_rollback_failed')
        end
        local scenario = pose.campaign_area and pose.campaign_area.scenario
        if viewer_role == 'H' then scenario = other_character[scenario] end
        local assets = character_assets[scenario]
        if not assets then request_clear(); return false, 'motion_or_scenario_missing' end
        -- Only adopt an observed body belonging to the character this role portrays.
        local body = assets.body
        if pose.body_model == nil and state and state.assets == assets then body = state.body end
        if type(pose.body_model)=='string' and pose.body_model:match('^pl[01]0%d%d$')
            and pose.body_model~=assets.head and pose.body_model~=assets.hair
            and pose.body_model:sub(1,4)==assets.folder:sub(1,4) then body=pose.body_model end
        if rejected_body==body and rejected_run==pose.observer_run_id then
            body=assets.body
        else
            rejected_body, rejected_run=nil,nil
        end
        if state and (state.assets ~= assets or state.body ~= body) then
            request_clear()
            if not retirement_complete() then return false,'motion_list_cache_retiring' end
        end
        if state and not sdk.is_managed_object(state.object) then
            request_clear()
            return false, 'object_lost'
        end
        if state and state.list_pending and (state.list_pending_run~=pose.observer_run_id
            or os.time()>=state.list_pending_deadline or not M.valid_motion(selected) or not state.list_loader:pending(selected)) then
            if not cancel_list(sample_time or clock(),false) then
                return retire_owned(pose,'motion_list_rollback_failed')
            end
        end
        if not M.valid_motion(selected) then
            if not state then return false, 'motion_or_scenario_missing' end
            state.input_run, state.input_sequence = pose.observer_run_id, pose.observer_sequence
            if sdk.is_managed_object(state.layer) then set_playback_speed(state, 1) end
            return retain_pose(pose, sample_time or clock(), 'motion_observation_pending')
        end
        local now = os.time()
        if retry_at and now < retry_at then return false, retry_reason end
        if not state then
            local built, reason=build(player, assets, body, pose)
            if not built then
                if reason=='observed_body_unavailable' then return reject_body(body,pose.observer_run_id) end
                retry_at, retry_reason = now + 1, 'motion_banks_unavailable'
                return false, retry_reason
            end
            if rebuild_sequence then
                state.input_run,state.input_sequence=pose.observer_run_id,pose.observer_sequence
                rebuild_run,rebuild_sequence=nil,nil
            end
            return false, 'mesh_or_skeleton_pending'
        end
        if not sdk.is_managed_object(state.object) then request_clear(); return false, 'object_lost' end
        state.input_run, state.input_sequence = pose.observer_run_id, pose.observer_sequence
        local at = sample_time or clock()
        local available,ready = pcall(init_layer,now)
        if not available then
            if body~=assets.body then return reject_body(body,pose.observer_run_id) end
            error(ready)
        end
        if ready and state.rejected then
            if state.rejected_run == pose.observer_run_id and same_clip(state.rejected, selected) then
                return retain_pose(pose, at, rejected_reason(at))
            end
            state.rejected, state.rejected_run, state.rollback_until = nil, nil, nil
        end
        if not ready or not same_clip(state.selected, selected) then
            local reason = ready and 'clip_pending' or 'mesh_or_skeleton_pending'
            local changed, unavailable
            if ready and (now < state.deadline or state.aligned) then
                changed, unavailable = select_clip(selected, at)
            end
            if state.list_rollback_failed then return retire_owned(pose,'motion_list_rollback_failed') end
            if ready and not changed and state.has_verified_animation then
                set_playback_speed(state, 1)
                return retain_pose(pose, at, unavailable or 'clip_unavailable_using_previous')
            end
            reason = unavailable or reason
            if now >= state.deadline then
                if not ready and body~=assets.body then return reject_body(body,pose.observer_run_id) end
                request_clear(); retry_at, retry_reason = now + 1, reason
            else
                if changed and state.blend_until and parts_ready() then
                    return apply_pose(pose, at), 'clip_blending'
                end
                visible(false)
            end
            return false, reason
        end
        local node = state.layer:call("get_HighestWeightMotionNode")
        local matches=matches_node(node, state.selected, state.variants[state.variant], state.native_clip_name)
        if not matches then
            if state.blend_until and at < state.blend_until and parts_ready() then
                return apply_pose(pose, at), 'clip_blending'
            end
            state.blend_until = nil
            state.clip_checks = state.clip_checks + 1
            if state.has_verified_animation then
                if state.clip_checks >= 3 and not next_variant() and state.selected.bank_type ~= nil
                    and state.verified then
                    return retain_pose(pose, at, reject_variant(at))
                end
                return retain_pose(pose, at, 'clip_readback_pending')
            end
            visible(false)
            if now >= state.deadline then request_clear(); retry_at, retry_reason = now + 1, 'clip_readback_pending'
            elseif state.clip_checks >= 3 then next_variant() end
            return false, 'clip_readback_pending'
        end
        state.blend_until = nil
        if state.selected.bank_type ~= nil then state.clip_checks = 0 end
        if not parts_ready() then
            visible(false)
            local reason = 'avatar_parts_pending'
            if now >= state.deadline then
                if body~=assets.body then return reject_body(body,pose.observer_run_id) end
                request_clear(); retry_at, retry_reason = now + 1, reason
            end
            return false, reason
        end
        state.deadline = now + startup_window
        local verified_frame
        if state.aligned ~= pose.observer_sequence or state.aligned_run ~= pose.observer_run_id then
            local smooth = state.selected.continuous_loop
                and (state.aligned or (state.blended_entry and state.variant == 1 and state.showing))
                and state.aligned_run == pose.observer_run_id
            -- Keep the seeded native progression through the blend and its first confirmed readback.
            local seed = state.phase_seed
            local preserve_frame = seed and (state.blended_entry or at < seed.deadline)
            local aligned
            aligned, verified_frame = align(state, selected, smooth, preserve_frame)
            if not aligned then
                return retain_pose(pose, at, 'frame_readback_failed')
            end
            if not preserve_frame then state.phase_seed = nil end
            state.aligned, state.aligned_run = pose.observer_sequence, pose.observer_run_id
            state.blended_entry = nil
        end
        if state.list_pending then
            local native=for_native_lookup(selected,state.selected.native_bank)
            local observed,resource=pcall(state.list_witness.read,state.list_witness,state.motion,native)
            if not observed or resource==nil then return retain_pose(pose,at,'motion_list_resource_pending') end
            if resource~=selected.list then
                cancel_list(at,true)
                if state.list_rollback_failed then return retire_owned(pose,'motion_list_rollback_failed') end
                return retain_pose(pose,at,'motion_list_resource_mismatch')
            end
            local ok,committed,retire=pcall(state.list_loader.finish,state.list_loader,selected,true)
            if not ok or not committed then
                cancel_list(at,true)
                if state.list_rollback_failed then return retire_owned(pose,'motion_list_rollback_failed') end
                return retain_pose(pose,at,'motion_list_commit_failed')
            end
            if retire=='alias_cache_verified' then
                return retire_owned(pose,'motion_list_cache_retiring')
            end
            state.list_pending,state.list_pending_deadline,state.list_pending_run=nil,nil,nil
        end
        state.has_verified_animation = true
        local kind = state.variants[state.variant]
        if not state.verified or state.verified.clip ~= state.selected or state.verified.kind ~= kind then
            state.verified = {clip=state.selected, kind=kind, name=state.native_clip_name, frame=0.0}
        end
        if verified_frame then state.verified.frame = verified_frame end
        local placed = apply_pose(pose, at)
        return placed, placed and 'visible' or 'transform_readback_failed'
    end

    -- Only the explicit local preview can attach an experimental native capsule.
    -- Campaign renderers never expose their root through this interface.
    function self:preview_root()
        if preview==true and state and not state.destroy_requested
            and sdk.is_managed_object(state.object) then return state.object end
    end
    return self
end

return M
