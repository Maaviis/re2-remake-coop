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

function M.read_clip(lookup, motion, bank, id, kind)
    local found
    if kind == -1 then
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

return M
