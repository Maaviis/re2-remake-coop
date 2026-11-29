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
        getActiveMotionBankCount = {'System.UInt32', {}},
        ['getActiveMotionBank(System.UInt32)'] = {'via.motion.MotionBank', {'System.UInt32'}},
        getDynamicMotionBankCount = {'System.Int32', {}},
        ['getDynamicMotionBank(System.Int32)'] = {'via.motion.DynamicMotionBank', {'System.Int32'}},
        ['setDynamicMotionBankCount(System.Int32)'] = {'System.Void', {'System.Int32'}},
        ['setDynamicMotionBank(System.Int32, via.motion.DynamicMotionBank)'] = {
            'System.Void', {'System.Int32', 'via.motion.DynamicMotionBank'}},
        ['setupMotionBank()'] = {'System.Void', {}},
        ['getMotionInfo(System.UInt32, System.UInt32, via.motion.MotionInfo)'] = {
            'System.Boolean', {'System.UInt32', 'System.UInt32', 'via.motion.MotionInfo'},
        },
        ['getMotionInfo(System.UInt32, System.Int32, System.UInt32, via.motion.MotionInfo)'] = {
            'System.Boolean', {'System.UInt32', 'System.Int32', 'System.UInt32', 'via.motion.MotionInfo'},
        },
    },
}

definitions['via.motion.MotionBank'] = {
    get_BankID={'System.UInt32',{}},get_BankType={'System.UInt32',{}},
    get_TargetMotionList={'via.motion.MotionListBaseResourceHolder',{}},
    get_MotionList={'via.motion.MotionListBaseResourceHolder',{}},
}
definitions['via.ResourceHolder'] = {get_ResourcePath={'System.String',{}}}
definitions['via.motion.DynamicMotionBank'] = {
    ['.ctor()']={'System.Void',{}},
    get_MotionList={'via.motion.MotionListResourceHolder',{}},
    set_MotionList={'System.Void',{'via.motion.MotionListResourceHolder'}},
}
definitions['via.motion.DynamicMotionBankBase'] = {}
for property,result in pairs({OverwriteBankID='System.Boolean',BankID='System.UInt32',
    OverwriteBankType='System.Boolean',BankType='System.UInt32',Priority='System.Int32',Order='System.Int32',
    OverwriteBankTypeMaskBit='System.Boolean',BankTypeMaskBit='System.UInt32'}) do
    definitions['via.motion.DynamicMotionBankBase']['get_'..property]={result,{}}
    definitions['via.motion.DynamicMotionBankBase']['set_'..property]={'System.Void',{result}}
end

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
