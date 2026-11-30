local module=dofile('reframework/autorun/re2_coop/sample_clock.lua')

for _,fps in ipairs({30,60,120}) do
    local now,samples=0,0
    local due=module.new(0.05,function() return now end)
    assert(not due())
    for frame=1,fps*10 do
        now=frame/fps
        if due() then samples=samples+1 end
        assert(not due(), 'one frame must never generate a catch-up burst')
    end
    assert(samples==200, 'snapshot frequency must follow elapsed time at '..fps..' FPS')
    now=20
    assert(due() and not due(), 'resuming after a render pause emits only the current sample')
    now=0
    assert(not due(), 'a clock reset must discard the previous deadline')
    now=0.05
    assert(due())
end

do
    local value,failed=nil,false
    local due=module.new(0.05,function()
        if failed then error('native clock temporarily unavailable') end
        return value
    end)
    assert(not due())
    for _,invalid in ipairs({0/0,math.huge,-math.huge,-1}) do
        value=invalid
        assert(not due(), 'invalid uptime must never schedule snapshots')
    end
    failed=true
    assert(not due(), 'a native read error must not escape the frame callback')
    failed=false
    value=1
    assert(not due())
    value=1.05
    assert(due())
    value=0/0
    assert(not due())
    value=1.1
    assert(due(), 'invalid reads must not poison a valid deadline')
end

print('Elapsed sampling: 20 Hz at 30/60/120 FPS, no catch-up bursts and clock reset passed')
