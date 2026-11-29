local definitions = {
    ['via.motion.MotionNodeCtrl'] = {
        get_MotionBankType = {'System.UInt32', {}},
    },
    ['via.motion.MotionInfo'] = {
        ['.ctor()'] = {'System.Void', {}},
        get_MotionName = {'System.String', {}},
        get_MotionEndFrame = {'System.Single', {}},
    },
    ['via.motion.Motion'] = {
        ['getMotionInfo(System.UInt32, System.UInt32, via.motion.MotionInfo)'] = {
            'System.Boolean', {'System.UInt32', 'System.UInt32', 'via.motion.MotionInfo'},
        },
        ['getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)'] = {
            'System.Boolean', {'System.UInt32', 'System.Int32', 'System.UInt32', 'via.motion.MotionInfo'},
        },
    },
}

local function type_definition(name)
    return {get_full_name=function() return name end}
end

return function(owner, settings)
    local methods = definitions[owner]
    if not methods then return nil end
    return {get_method=function(_, signature)
        local definition = methods[signature]
        local override = settings and settings[signature] or {}
        if not definition or override.missing then return nil end
        local params = {}
        for index, name in ipairs(override.params or definition[2]) do
            params[index] = type_definition(name)
        end
        return {
            is_static=function() return override.static == true end,
            get_return_type=function() return type_definition(override.returns or definition[1]) end,
            get_param_types=function() return params end,
            call=function(_, object, ...) return object:call(signature, ...) end,
        }
    end}
end
