return function(bind, managed, shared)
    local ingame_type = assert(sdk.find_type_definition("app.GameStateType.cIngame"))
    local current = bind("ace.GameFlowManagerBase", "get_CurrentGameStateType()")
    local event = bind("app.CameraManager", "get_IsEventCamera()")
    local singleton = sdk.get_managed_singleton
    local previous_state, ingame

    local function detect()
        local camera_manager = singleton("app.CameraManager")
        if not camera_manager then return "Using the game's color grading outside gameplay." end
        local is_event = event(camera_manager)
        if is_event == true then return "Using the game's color grading in this cutscene." end
        local flow = singleton("app.GameFlowManager")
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
