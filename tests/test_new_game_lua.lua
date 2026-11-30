local M = dofile('reframework/autorun/re2_coop/new_game.lua')
local flow_name = 'app.ropeway.gamemastering.MainFlowManager'
local title_name = 'app.ropeway.gamemastering.TitleFlow'
local gui_name = 'app.ropeway.gui.GUIMaster'
local survivor_type = 'app.ropeway.SurvivorDefine.SurvivorType'
local player_type = 'app.ropeway.PlayerDefine.PlayerType'
local condition_type = 'app.ropeway.survivor.player.PlayerCondition'
local native_controller_type = 'app.ropeway.survivor.player.PlayerController'
local names = {ScenarioType={LEON_A=0,CLAIRE_A=1}, Difficulty={EASY=0,NORMAL=1,HARD=2}, State={FINALIZE=29}}
names.SurvivorType, names.PlayerType = {PL0000=0,PL1000=1}, {PL0000=0,PL1000=1000}
local args = {setupNewGame=flow_name..'.ScenarioType',setDifficulty=flow_name..'.Difficulty',
    set_LoadSurvivorType=survivor_type,
    set_StateValue=title_name..'.State',closeMenuMain='System.Action',closeTitleMenu='System.Action'}
local returns = {get_CurrentDifficulty=flow_name..'.Difficulty',get_CurrentScenarioType=flow_name..'.ScenarioType',
    get_LoadSurvivorType=survivor_type,get_CurrentPlayerType=player_type,get_CurrentPlayerCondition=condition_type,
    get_OwnType=player_type,get_Controller=native_controller_type,
    get_StateValue=title_name..'.State',goResetGameToTitle='System.Void',
    get_Title=title_name,get_CurrentPlayer='via.GameObject'}
local now, state, calls, guard, loader, controller, title, flow, gui, player, binding
os.time = function() return now end
reframework = {get_game_name=function() return 're2' end}
local function type_of(name) return {get_full_name=function() return name end} end
local function reflect(name)
    local t = type_of(name)
    function t:get_method(method)
        return {is_static=function() return false end,
            get_return_type=function() return type_of(returns[method] or (args[method] and 'System.Void' or 'System.Boolean')) end,
            get_param_types=function() return args[method] and {type_of(args[method])} or {} end,
            call=function(_,obj,...) return obj:call(method,...) end}
    end
    function t:get_field(member)
        local v = names[name:match('([^.]+)$')][member]
        return v and {is_static=function() return true end,get_data=function() return v end}
    end
    return t
end
local function fixture()
    now, calls, binding = 100, {}, {game_pid=10,run_id='r'}
    state = {get_IsInTitle=true,get_IsInLoadGameData=false,get_IsFinishedLoadScene=false,
        get_IsBusy=false,get_IsErrorBusy=false,isTitleMenuOpened=true,isBusyMenuMain=true,get_StateValue=100,
        isBusyMenuStory=false,isBusyMenuScenario=false,isBusySelectDifficulty=false,isBusyLoad=false}
    local function object(address)
        return {get_address=function() return address end,call=function(self, method, arg)
            if method == 'get_Title' then return title end
            if method == 'get_CurrentPlayer' then return player end
            if method == 'get_CurrentPlayerCondition' then
                state.guest_reads=(state.guest_reads or 0)+1
                return state.condition
            end
            if method == 'get_CurrentPlayerType' then state.guest_reads=(state.guest_reads or 0)+1 end
            if args[method] or method == 'goResetGameToTitle' then
                calls[#calls+1]={method,arg}
                if method == state.throws then error('native failure') end
                if method == 'setupNewGame' then state.get_CurrentScenarioType,state.get_LoadSurvivorType=arg,arg end
                if method == 'setDifficulty' then state.get_CurrentDifficulty=arg end
                if method == 'set_LoadSurvivorType' then state.get_LoadSurvivorType=arg end
                if method == 'set_LoadSurvivorType' and state.survivor_throws_after_write then error('setter applied before failure') end
                if method == 'closeMenuMain' and state.title_state_after_close then state.get_StateValue=state.title_state_after_close end
                return
            end
            assert(state[method]~=nil,method)
            return state[method]
        end}
    end
    flow, gui, title, player = object(10), object(11), object(12), nil
    sdk={get_tdb_version=function() return 70 end,find_type_definition=reflect,
        get_managed_singleton=function(name)
            if name==flow_name then return flow elseif name==gui_name then return gui
            elseif name=='app.ropeway.PlayerManager' and state.player_manager_absent then return nil
            else return object(13) end
        end}
    guard={policy=nil,writes={},active=true,hook_count=26,denied_loads=0,allowed_load_calls=0,
        protection={current=binding, ready=function() return true end,
            matches=function(_,v) return binding and binding.game_pid==v.game_pid and binding.run_id==v.run_id end}}
    loader={phase='idle',error=''}
    controller=M.new(guard,loader)
end
local function selected() return {scenario='CLAIRE_A',difficulty='HARD'} end
local function start() assert(controller:start(selected(), 'attempt', binding)) end
local function poll() controller:poll(true,function() return true end) end
fixture()
assert(controller:ready(selected(),binding))
start()
assert(calls[1][1]=='setDifficulty' and calls[1][2]==2)
assert(calls[2][1]=='setupNewGame' and calls[2][2]==1 and calls[3][1]=='closeTitleMenu' and calls[4][1]=='closeMenuMain')
assert(not controller:start(selected(),'duplicate',binding))
poll(); assert(#calls==4 and loader.phase=='closing_menu')
state.isTitleMenuOpened=false
poll(); assert(#calls==4)
state.isBusyMenuMain,state.isTitleMenuOpened=false,true
poll(); assert(#calls==4)
state.isTitleMenuOpened=false
poll()
assert(calls[5][1]=='set_StateValue' and calls[5][2]==29 and loader.phase=='loading')
state.get_IsInTitle,state.get_IsFinishedLoadScene,state.get_CurrentScenarioType,state.get_CurrentDifficulty=false,true,1,2
player={get_address=function() return 14 end}
poll(); assert(loader.phase=='scene_loaded')
assert(not controller:start(selected(),'duplicate',binding))
assert(controller:world(function() return {scenario=1,map=9,area=4} end).difficulty==2)
assert(not controller:world(function() return {scenario=1,map=0,area=0} end))
assert(not controller:world(function() return {scenario=1,map=435,area=2} end))
assert(not controller:world(function() return {scenario=1,map=9,area=6} end))
state.get_CurrentDifficulty=0
assert(not controller:world(function() return {scenario=1,map=9,area=4} end))

-- The native menu can finish its close animation after the lobby has gone away.
for _, already_closed in ipairs({false,true}) do
    fixture(); start()
    state.isTitleMenuOpened,state.isBusyMenuMain=not already_closed,not already_closed
    controller:poll(false,function() error('lost lobby must never finalize') end)
    assert(loader.phase=='failed' and loader.error=='new_game_lobby_changed')
    assert(#calls==5 and calls[5][1]=='goResetGameToTitle','lost lobby left the native title without a menu')
    poll(); assert(#calls==5,'recovery must be issued only once')
    assert(not controller:reset_failed(),'pending menu closure or a still-empty title must not admit a retry')
    state.isTitleMenuOpened,state.isBusyMenuMain=false,false
    assert(not controller:recoverable())
    state.isBusyMenuMain=true
    assert(controller:recoverable() and loader.phase=='failed' and loader.request_id=='attempt')
    assert(not controller:start(selected(),'unrequested',binding),'old request must stay consumed')
    assert(controller:reset_failed() and loader.phase=='idle' and loader.request_id==nil and loader.new_game==nil)
    assert(controller:start(selected(),'explicit-retry',binding) and loader.request_id=='explicit-retry')
end
fixture(); state.throws='setupNewGame'
assert(not controller:start(selected(),'attempt',binding) and #calls==2,'failure before closing must leave the native title alone')
fixture(); start(); state.get_StateValue=29
controller:poll(false,function() return false end); assert(#calls==4,'another title transition owns the screen')
fixture(); start(); state.get_IsInTitle=false
controller:poll(false,function() return false end); assert(#calls==4,'must never send gameplay back to the title')
fixture(); start(); guard.active=false
poll(); assert(loader.error=='new_game_protection_lost' and #calls==4,'title reset requires the native save hooks')
fixture(); start(); guard.allowed_load_calls=1
poll(); assert(loader.error=='new_game_protection_lost' and #calls==4,'must never reset over an admitted load')
fixture(); start(); title={get_address=function() return 99 end}
controller:poll(false,function() return false end); assert(#calls==4,'must never reset a replaced title')
fixture(); start(); state.isTitleMenuOpened,state.isBusyMenuMain=false,false
poll(); assert(loader.phase=='loading')
controller:poll(false,function() return false end)
assert(loader.phase=='failed' and #calls==5 and calls[5][2]==29,'finalization transfers title ownership to the game')
assert(not controller:reset_failed(),'post-finalize failure cannot be replayed')
fixture(); start(); state.throws='goResetGameToTitle'
controller:poll(false,function() return false end)
assert(loader.error=='new_game_lobby_changed' and not controller:reset_failed(),'a throwing native reset must not admit a retry')
fixture(); guard.policy={slot_id=4}; assert(not controller:ready(selected(),binding) and #calls==0)
fixture(); state.player_manager_absent=true; assert(controller:ready(selected(),binding))
fixture(); assert(not controller:ready({scenario='LEON_B',difficulty='NORMAL'},binding))
fixture(); start(); now=109; poll(); assert(loader.phase=='failed' and calls[5][1]=='goResetGameToTitle')
fixture(); start(); binding=nil; poll(); assert(loader.phase=='failed' and calls[5][1]=='goResetGameToTitle')
fixture(); start(); title={get_address=function() return 99 end}; poll(); assert(loader.phase=='failed')
fixture(); start(); state.isBusyMenuMain,state.isTitleMenuOpened=false,false
controller:poll(true,function() return false end); poll()
assert(loader.phase=='failed' and #calls==5 and calls[5][1]=='goResetGameToTitle' and not controller:start(selected(),'retry',binding))
print('Native fresh campaign validates selection, setup order, menu ownership, no replay and fresh world readback')
fixture()
local scope = string.rep('a',32)
binding.campaign_namespace = scope
guard.campaign_mode = true
local mounted = false
function guard:campaign_ready(receipt) return mounted and receipt.campaign_namespace == scope end
assert(not controller:ready(selected(),binding),'direct campaign started before readback')
mounted=true; start()
state.isBusyMenuMain,state.isTitleMenuOpened=false,false
poll()
assert(loader.phase=='loading','namespace was lost after stage')
mounted=false
poll()
assert(loader.phase=='failed' and loader.error=='new_game_protection_lost')

fixture()
binding.local_role='G'
local role_installed=false
function guard:local_ready(v) return role_installed and v.local_role=='G' end
assert(not controller:ready(selected(),binding),'fresh local receipt admitted before role installation')
role_installed=true;start()
state.isBusyMenuMain,state.isTitleMenuOpened=false,false
poll();assert(loader.phase=='loading','local role dropped on copied binding')
role_installed=false
poll();assert(loader.phase=='failed')

local function install_role(role)
    binding.local_role=role
    function guard:local_ready(receipt)
        return binding and receipt.run_id==binding.run_id and receipt.local_role==binding.local_role
    end
end

for _,case in ipairs({{'LEON_A',0,1,1000},{'CLAIRE_A',1,0,0}}) do
    fixture(); install_role('G')
    assert(controller:start({scenario=case[1],difficulty='HARD'},'guest',binding))
    assert(#calls==5 and calls[5][1]=='set_LoadSurvivorType' and calls[5][2]==case[3],
        'paired guest must select the opposite survivor after requesting menu close')
    assert(state.get_CurrentScenarioType==case[2] and state.get_CurrentDifficulty==2)
    poll(); assert(#calls==5)
    state.isBusyMenuMain,state.isTitleMenuOpened=false,false
    poll(); assert(loader.phase=='loading' and calls[6][1]=='set_StateValue')
    player={get_address=function() return 14 end}
    state.get_IsInTitle=false
    poll(); assert(loader.phase=='loading' and not state.guest_reads)
    state.get_IsFinishedLoadScene=true
    poll(); assert(loader.phase=='scene_loaded' and not state.guest_reads)
    local function world() return controller:world(function() return {scenario=case[2],map=347,area=0} end) end
    state.get_CurrentPlayerType=case[4]
    assert(not world(),'missing guest condition published a world')
    local own_type,native_controller=case[4],nil
    local function component(method)
        if method=='get_Controller' then return native_controller end
        assert(method=='get_OwnType'); return own_type
    end
    state.condition={call=function(_,method) return component(method) end}
    assert(not world(),'missing guest controller published a world')
    native_controller={}
    own_type=1000-case[4]
    assert(not world(),'wrong native owner published a world')
    own_type=case[4]; assert(world().scenario==case[2])
    state.get_CurrentPlayerType=1000-case[4]
    assert(not world(),'incorrect registered player type published a world')
    state.get_CurrentPlayerType=case[4]
    assert(world().scenario==case[2] and world().difficulty==2)
    native_controller=nil
    assert(not world(),'same player address retained a lost controller')
    now=now+4; assert(not world() and loader.phase=='scene_loaded','pending native controller failed the attempt')
    native_controller={}; own_type=1000-case[4]; assert(not world() and loader.phase=='scene_loaded')
    assert(not world() and loader.phase=='scene_loaded' and loader.error=='',
        'two world reads in the same native tick permanently failed a transient owner')
    own_type=case[4]
    assert(world().scenario==case[2],'a subsequently initialized native owner could no longer be released')
end

fixture(); install_role('G'); start()
assert(state.get_LoadSurvivorType==0)
binding=nil; poll()
assert(loader.phase=='failed' and loader.error=='new_game_protection_lost' and state.get_LoadSurvivorType==1)
assert(calls[#calls-1][1]=='set_LoadSurvivorType' and calls[#calls][1]=='goResetGameToTitle')
state.isBusyMenuMain,state.isTitleMenuOpened=false,false
assert(not controller:recoverable())
state.isTitleMenuOpened=true; assert(controller:reset_failed())
binding={game_pid=10,run_id='host',local_role='H'}; local count=#calls
start(); assert(#calls==count+3 and state.get_LoadSurvivorType==1,'host retry inherited guest selection')

fixture(); install_role('G'); start()
state.get_StateValue=29
controller:poll(false,function() return false end)
assert(#calls==5,'another native title transition owns the selection')
fixture(); install_role('G'); state.title_state_after_close=29
assert(not controller:start(selected(),'guest',binding) and #calls==4,'guest setter crossed a finalized title')
fixture(); install_role('G'); state.survivor_throws_after_write=true
assert(not controller:start(selected(),'guest',binding) and state.get_LoadSurvivorType==1
    and calls[#calls][1]=='goResetGameToTitle','partial native writes left the restored title closed')
fixture(); install_role('G'); start()
state.isBusyMenuMain,state.isTitleMenuOpened,state.get_StateValue=false,false,29
poll(); assert(loader.phase=='failed' and #calls==5,'admission finalized a title owned by another transition')
fixture(); install_role('G'); start()
state.isBusyMenuMain,state.isTitleMenuOpened=false,false
state.get_LoadSurvivorType=1
poll(); assert(loader.phase=='failed' and calls[#calls][1]=='goResetGameToTitle', 'replaced selection finalized')
fixture(); install_role('H'); start()
assert(#calls==4 and state.get_LoadSurvivorType==1 and not state.guest_reads)
print('Guest selection, title rollback and native controller ownership covered for both first-run stories')
