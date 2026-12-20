return function(bind, managed, shared)
    local ingame_type = assert(sdk.find_type_definition("app.GameStateType.cIngame"))
    local current = bind("ace.GameFlowManagerBase", "get_CurrentGameStateType()")
    local event = bind("app.CameraManager", "get_IsEventCamera()")
    local singleton = sdk.get_managed_singleton
    local previous_state, ingame, previous_flow

    local function detect()
        local camera_manager = singleton("app.CameraManager")
        if shared then shared.camera_manager=camera_manager end
        if not camera_manager then return "Using the game's color grading outside gameplay." end
        local is_event = event(camera_manager)
        if is_event == true then return "Using the game's color grading in this cutscene." end
        local flow = singleton("app.GameFlowManager")
        -- Keep the wrapper alive between checks, but resolve the singleton
        -- every time so a replacement is visible on the next render.
        if flow ~= previous_flow then previous_flow = flow end
        local state = flow and current(flow)
        if state ~= previous_state then
            previous_state = state
            ingame = state and managed.get_type_definition(state) == ingame_type
        end
        -- An unknown camera state must keep protected settings suspended.
        if is_event ~= false or not ingame then return "Using the game's color grading outside gameplay." end
    end
    if not shared then return detect end
    return function()
        if not shared.checked then
            shared.reason = detect()
            shared.checked = true
        end
        return shared.reason
    end
end
