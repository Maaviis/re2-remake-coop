local M = {}

function M.new(interval, clock)
    assert(type(interval) == 'number' and interval > 0 and interval < math.huge)
    if not clock then
        local method
        clock = function()
            if not method then
                local definition = sdk.find_type_definition('via.Application')
                method = definition and definition:get_method('get_UpTimeSecond')
            end
            return method and method:call(nil)
        end
    end
    local function read_clock()
        local ok, now = pcall(clock)
        if ok and type(now) == 'number' and now >= 0 and now < math.huge then return now end
    end
    local previous = read_clock()
    local deadline = previous and previous + interval
    return function()
        local now = read_clock()
        if not now then return false end
        if not previous then
            previous, deadline = now, now + interval
            return false, now
        end
        if now < previous then deadline = now + interval end
        previous = now
        if now + 1e-8 < deadline then return false, now end
        -- Keep the elapsed cadence without replaying samples missed during a pause.
        deadline = deadline + (math.floor((now + 1e-8 - deadline) / interval) + 1) * interval
        return true, now
    end
end

return M
