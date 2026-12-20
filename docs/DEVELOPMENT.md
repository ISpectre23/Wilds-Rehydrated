# Development

## Project layout

```text
reframework/     Lua script, modules and title font
natives/         Custom LUT folder instructions
tests/           Test runner, Lua behavior suites and packager tests
tools/           Packager, comparison viewer and reference LUT converter
docs/            Development notes and logos
modinfo.ini      Fluffy Mod Manager metadata
thumbnail.png    Image referenced by modinfo.ini
dist/            Generated packages, ignored by Git
archive/         Local research and historical files, ignored by Git
```

Keep the runtime folders in this layout: REFramework's `require` paths, the title font path and the custom LUT folder depend on it. Settings, presets and the LUT catalog aren't source files. The mod creates them in the game's `reframework/data/WildsRehydrated/` folder: `settings.json`, `presets.json`, `lut_catalog.json` and the `shared_presets/` folder.

## How the script runs

REFramework only runs Lua files placed directly in `autorun`. `WildsRehydrated.lua` is the only one there, and it loads the files in `autorun/WildsRehydrated/` with `require`, so keep that entry filename. A helper file that a newer version renamed stays on disk after an overwrite install, but nothing loads it. See REFramework's [script loader](https://github.com/praydog/REFramework/blob/master/src/mods/ScriptRunner.cpp#L1354-L1381).

At startup, `WildsRehydrated.lua` loads the settings, the presets and the LUT catalog, loads the title font, and then creates the LUT adapter inside `pcall`. If the adapter can't be created, for example because a game type is missing, LUT replacement becomes unavailable, the menu says so and shows the error under Error details, and the menu, settings and presets keep working. Load new feature modules the same way. The effects live in the modules; the main script coordinates them and handles menu actions.

The work is split between three callbacks:

- **`re.on_frame`** runs file and resource work, in this order:
  1. Process pending shared preset requests: an import, an export and a refresh of the shared preset list. An import reads its file before an export in the same frame can overwrite it.
  2. Scan the custom LUT folder on the first frame and on Refresh custom LUTs. A successful scan replaces the index and its cached checks. A failed scan leaves the previous index intact. Refresh preset files only lists shared presets.
  3. Starting on the next frame, check one selected custom file per frame, even with replacement or the mod off. Check the global selection first, then the distinct files in the saved overrides. A new selection or preset rebuilds the queue from the same index. Enabling replacement waits for pending checks before loading resources. Turning it off never waits.
  4. Pass a Read active LUT request to the adapter, and rebuild the Diagnostics text only when its values change.
  5. Rebuild the catalog view only when the catalog changed, write the settings if a delayed save is due and save the catalog, at most once per second, when it changed.
- **`BeginRendering`** clears the shared inventory flag. It skips module updates when no effect, diagnostic read or restoration needs work. Otherwise it runs `lut.tick`, `exposure.tick`, `display.tick` and `render_properties.tick` in order. Then `visibility.tick`, `shadows.tick` and `materials.tick` share the scene inventory budget. It never reads files or loads resources.
- **`re.on_draw_ui`** draws the menu. Menu actions change the settings in memory. Saving and deleting a preset write `presets.json` at once; other file and resource work is queued for the frame callback.

If `json.load_file` throws, the mod logs the operation and uses the defaults for that file. A nil return, including a missing file on first use, still selects the defaults without a second log message from the mod.

Saving the configuration from REFramework processes pending preset requests, writes pending settings and saves the catalog.

When scripts are reset, the LUT adapter restores the game's LUTs first. If that fails, LUT replacement is saved off and the log says to restart the game. Exposure, display, render properties, visibility, shadows and materials restore their changes next, in that order. Then pending presets, settings and the catalog are written, and the log says so if the settings still can't be saved. Keep this order when changing the lifecycle.

## Modules

| Module | What it does |
| --- | --- |
| `exposure.lua` | Exposure controller, camera ownership and the EV offset. |
| `display.lua` | DisplaySettings, SDR/HDR status and SDR output. |
| `render_properties.lua` | Per-component overrides for tone, render settings, bloom and fog. |
| `visibility.lua` | Scenery fade, character transparency, camera collision, and gathering highlights. |
| `shadows.lua` | Global shadow variance, light discovery and cascade blending. |
| `materials.lua` | Deferred mesh discovery and ownership of temporal dithering values. |
| `settings.lua` | Defaults, validation, LUT path and custom LUT rules, and presets. |
| `preset_files.lua` | Shared preset filenames, validation, discovery and missing LUT checks. |
| `persistence.lua` | Loading and saving data files, and delayed settings writes. |
| `menu.lua` | Menu layout, theme, title font, view state and actions. |
| `scene_protection.lua` | Detects the title screen and cutscenes. |
| `lut.lua` | LUT replacement, resource ownership, restoration and Diagnostics reads. |
| `lut_catalog.lua` | The game's original LUT paths, grouped for LUT overrides. |
| `custom_luts.lua` | Finding custom LUT files and checking them. |
| `interval.lua` | Time-based schedules, with a frame-count fallback when the clock is unavailable. |
| `hooks.lua` | Registering hooks on first use and tracking whether they're active. |
| `managed.lua` | Cached managed-object functions. |

### Menu controls and their owners

`menu.lua` draws each control and its reset button. `settings.lua` defines defaults and limits. `WildsRehydrated.lua` dispatches changes and saves them through `persistence.lua`. The table lists where to follow each change.

| Section | Controls | File |
|---|---|---|
| Main | Enable mod | `WildsRehydrated.lua` |
| Presets | Vanilla, Slot, Load, Clear, Name, Save custom preset, Overwrite custom preset | `WildsRehydrated.lua`, `settings.lua` |
| Presets | Export preset, Preset file, Refresh preset files, Import to slot, Overwrite slot | `preset_files.lua`, `WildsRehydrated.lua` |
| LUT Manager | LUT replacement, Replacement LUT | `lut.lua`, `custom_luts.lua` |
| LUT Manager | Disable LUT replacement on title screen and cutscenes | `lut.lua`, `scene_protection.lua` |
| LUT Manager | Refresh custom LUTs | `custom_luts.lua`, `WildsRehydrated.lua` |
| LUT Manager | Use LUT overrides and the replacement for each path | `lut_catalog.lua`, `lut.lua` |
| LUT Manager | Search LUTs, Show, Slot filter, Clear filters | `menu.lua` |
| Image | Custom contrast, Disable FXAA, Disable lens distortion | `render_properties.lua` |
| Image | Disable vignette, Custom vignette strength, Global vignette strength, Situation overrides | `render_properties.lua`, `scene_protection.lua` |
| Image | Custom film grain, Grain amount, Grain strength, Color noise, Grain density, Grain contrast, Grain size | `render_properties.lua` |
| Image | Custom exposure (EV), Disable Custom exposure on title screen and cutscenes | `exposure.lua`, `scene_protection.lua` |
| Image | Custom local exposure, Method, Local detail | `render_properties.lua` |
| Image | Custom SDR gamma, Custom SDR brightness (Min and Max) | `display.lua` |
| Bloom & Fog | Custom bloom intensity, Custom bloom threshold | `render_properties.lua` |
| Bloom & Fog | Disable volumetric fog, Custom volumetric fog density, Custom volumetric fog brightness, Custom volumetric fog start distance, Custom volumetric fog draw distance | `render_properties.lua` |
| Bloom & Fog | Disable height fog, Custom height fog density, Custom height fog opacity, Custom height fog start distance | `render_properties.lua` |
| Visibility & Glow | Disable scenery fade, Allow fade in combat, Disable hunter fade, Apply only to your hunter, Disable buddy fade, Disable NPC fade, Disable monster fade, Disable gathering glow | `visibility.lua` |
| Visibility & Glow | Disable hair dithering, Disable fur and feather dithering, Fur density, Feather density | `materials.lua` |
| Visibility & Glow | Custom shadow variance, Custom cascade blend | `shadows.lua` |
| Experimental | Disable tonemapping | `render_properties.lua` |
| Diagnostics | Read active LUT, Observed LUT paths | `lut.lua`, `WildsRehydrated.lua` |

## Rules for changing game values

These rules apply to every module that writes to the game. The tests enforce most of them, and REFramework's [best practices](https://refdocs.praydog.com/api/general/best-practices.html) explain why they matter.

- **Own only what you change.** Record the original value before the first write and restore only values the mod wrote. If the game, or another mod, writes a newer value in the meantime, that value wins and stays. That includes a value equal to the mod's: when a controller hook sees the game apply it, it becomes the original to restore, even though nothing needs editing. Otherwise turning off a Disable option would turn back on what the game itself had turned off. A readback alone can't tell an equal game value from the mod's, which is one more reason to catch the game's writes at the source.
- **Check by reading back where the game can reject a value.** The LUT adapter reads each slot back after every write and restoration, and a write only counts once the slot holds what was written. There's one exception, described under LUT replacement: rewriting a replacement the adapter already verified over the same original.
- **Retry failed restorations.** If a restoration fails, the LUT adapter stops and retries it every second until it succeeds. A restoration that fails during a script reset can't be retried, because the script's state is gone, so it's logged; if the value stays modified, restarting the game restores it.
- **Off means idle.** A feature that's off, with nothing left to restore or read, does no work. While it's on, read the game's values on every update, because the game can change them at any time, and only write when a value differs from the target.
- **Keep game objects only where needed, and check them.** The LUT adapter keeps the primary camera, its `via.render.LDRPostProcess` component, the component's color corrector and the original texture holders between frames. Before using them, it checks that the camera and component are still valid and that the component still returns the same corrector. Exposure, display and render properties retain validated camera components and global fog volumes while tracking overrides. Visibility pins the current camera and collision settings, pending camera requests and changed character controllers. Shadows tracks known lights. Materials pins the scan array temporarily, queued sources until inspection or invalidation, and changed meshes until restoration or unload. Other caches only hold type metadata, values derived from settings and resources the mod created itself, such as a loaded custom LUT.
- **Avoid per-frame garbage.** Tables, closures and strings created every frame are the main performance cost in active paths. Reuse handlers and pass current values as arguments.
- **Scan on a schedule.** The camera's `LDRPostProcess` component is searched at most every 0.25 seconds until found, the HDR mode is read every 0.5 seconds while LUT replacement is on, and failed restorations retry every second. A Read active LUT request searches at once. After startup only Refresh custom LUTs rescans the folder.

### Managed objects

Pin holders and other owned REManagedObject values with `add_ref()`, and never call `release()` on them. Drop the Lua reference when finished, and REFramework releases it. Match each `REResource:add_ref()` with `release()`, including on failure.

In the LUT adapter, that means:

- an original holder read from a slot is pinned when its slot is recorded and dropped once the slot is restored or forgotten;
- a replacement holder is pinned when it's created from its resource and dropped with it;
- a resource from `sdk.create_resource` gets `add_ref()` when it loads and `release()` when the selection stops using it, when creating its holder fails and when the adapter stops.

Calling `get_field`, `set_field` and similar functions as methods on each object makes REFramework look them up every time, which allocates. Use the versions cached in `managed.lua` and pass the object as the first argument. If a REFramework build doesn't expose one of them, `managed.lua` falls back to the per-object call for that function. They're for managed objects only, and `managed.lua` never caches scene objects, field values or resource pointers.

To match an exact game type, compare the object's type definition with the stored one, as `scene_protection.lua` does with the game state. Use `is_a` only where derived types are allowed.

## Hooks

- Types, methods and fields are resolved when the LUT adapter is created, and game methods are called through bindings made once.
- The LUT hook is a post-hook on `ace.PostEffect.cBaseColorCorrectController.applyToComponent(ace.PostEffect.cBaseColorCorrectParam)`. It registers through `hooks.lua` the first time LUT replacement turns on. It only marks the slots for a check; the writes happen in `lut.tick`.
- A registration request isn't proof that a hook works. `hooks.lua` marks a hook active only once its callback has actually run. Registration completes after two frames, through a frame callback that removes itself with `CallbackNextAction.STOP` when REFramework supports it and stays idle otherwise. LUT replacement waits for it before its first write.
- Options stay editable while hooks install. The menu shows installation errors, but no "waiting" notes.
- Once registered, a hook stays registered until scripts are reset; turning its option off doesn't remove it. Resetting scripts removes the Lua callbacks, but REFramework can keep the native detour until the game restarts.
- When a pre-hook passes state to its post-hook, that state lives in REFramework's [thread hook storage](https://refdocs.praydog.com/api/thread.html), never in frame caches or shared pools, so nested calls get their own. Exposure, camera property observers, volumetric fog and character registration use paired callbacks.
- The first request for Custom exposure registers a hook on `ace.PostEffect.cExposureController.applyToComponent`. Only a single target matching the main camera qualifies. The pre-hook records the target and offset. The post-hook adds EV to the controller result. Neither hook edits the input. A frame without a controller call adds nothing.
- Volumetric controls register hooks on `ace.PostEffect.cVolumetricFogControlController.applyToComponent` and `ace.PostEffect.cVolumetricFogController.applyToComponent` on demand. Only a single matching camera control or enabled global volume qualifies for a source edit. For multiple targets, release owned values on the recipients before the call, leave the shared input alone and reconcile the components at render time. The pre-hook saves the source values and applies the selection. The post-hook restores the source and records verified component changes. A failed source restoration retries on update.
- Disable vignette sets type 2 and suspends the strength control. Strength scales the live darkness (1 minus brightness) by the selected strength divided by the usual value for that setting. Global uses 0.30, Tent uses 0.70, and Title screen and cutscenes uses 0.45. Vanilla uses a ratio of one. Global inherits the global ratio or one when disabled. Fade between ratios over half a second on situation changes. Limit the result to 2.00 (black at full strength). Check both fields on each controller application, camera change and edit. During quiet periods check every 0.25 seconds. Check the situation and its current owner in the render update every 0.25 seconds and immediately on a camera, component or settings change. Hide the situation label when the owner is unknown. Only interpolate while a fade is running. If an external writer changes the type or brightness, release owned values and show the conflict instead of fighting the writer.
- The vignette controller copies its source to the destination. For a single matching destination, change only the selected source field during the call. Verify both writes the first time each field is changed at a new parameter address. On every call, check ownership before restoring the source, preserve newer inputs and verify the component result. Check component validity on entry and its generation on return. Keep the edit record in thread hook storage. The next update also checks for an interrupted call. Keep wrappers only while watching the camera and compare argument addresses before reuse. Check list membership every time. Multiple destinations and unavailable fields use the component handoff below.
- Film grain belongs to the LDR post-process component. Track the child object separately from its parent and restore each field independently. Keep the integer size and the game's random offset. Resolve the child on parent changes, edits, graphics events and controller calls. Otherwise check the parent each frame and refresh the child every 0.25 seconds. Use the parent for component validity checks.
- Tonemap, ToneMapping, LocalExposure, Vignette, FilmGrain, SoftBloom and Fog can go quiet for a whole scene. Apply the selection on activation, edits and camera changes. For a component handoff on the current camera, return only the overrides we still own before the controller runs. The controller can read the original or leave a property untouched. After the call, read the result and reapply the selection. Even a result equal to the old override is a new game value. Each handoff stores an integer in thread hook storage. The low byte marks the properties it entered. The next 28 bits identify the current component and the top 28 bits identify the generation of nested calls. Changing the camera or replacing a component invalidates that component's identifier. Nested calls wait for the outermost writer of each property. The next render reconciles any interrupted handoffs. Late returns cannot decrement a newer call's counters or modify a previous camera. Fog covers the enabled flag as well as density, opacity and start distance. If an observer is missing, check its properties during render updates.
- Scan for global fog volumes when density turns on and after a scene load. The sky can bypass camera registration, so `app.EnvironmentManager.evSceneLoadEnd()` requests a new inventory for the next render update. Also track volumes registered through `cVolumetricFogController.registerComponent` and targets of the controller itself. The sky refreshes its density independently of that controller. Check only enabled global volumes each render update and write only when necessary. Reuse an edit record only after the matching post-hook has finished with it. Use the plain parameter fields for volumetric fog when available, falling back to their setters. Read back through the getter, and restore only a value still owned by the mod. Near fade changes the first coordinate and preserves the current falloff.
- The exposure hook, LUT adapter, exposure update and vignette share a scene check through the render properties update. Unknown state keeps protected controls suspended.
- SDR and graphics controls respond to `app.GUIOptionBrightness.onClose` and `app.GraphicsManager.setGraphicsSettingInGame`, respectively. While active they also check every 0.25 seconds for previews, display mode changes and edits that bypass those events. The menu can request fresh status independently.
- Diagnostics retains each operation's latest error until that operation succeeds. The log still reports only the first failure per key.
- Custom local exposure owns only the value selected by Method. Blurred luminance changes Local detail, Legacy changes the method and Off disables local exposure. Changing methods restores the previous override.
- Disable scenery fade checks `_IsRequestedDisable` on the camera's dither controller each active frame. It only raises a missing request. The camera consumes the request. When available, the camera's requestDisable method tells the mod to relinquish its own request on that controller, even if the flag was already set. With Allow fade in combat enabled, the mod checks the current camera owner and reads `get_IsCombatBoss` on activation, when the camera manager changes and every 0.25 seconds while active. Between checks it reuses the result. Only a confirmed fight with a large monster gives control back to the game. Missing detection, a missing owner or a failed read leaves scenery visible. A new owner can take over the same camera controller. On disable or reset, clear an outstanding request only if it still belongs to the same controller and the mod set it.
- Character switches query root objects by the selected Player, Otomo, Porter, NPC and Enemy tags on selection changes. Check up to ten roots per update for a valid overlap controller. Fall back to the component list if tag metadata or the query method is unavailable. Keep the array until the pass finishes or the selection changes. Separate initial character, light and mesh queries across updates. The first selection registers the common `CameraOverlapTransparencyControllerBase.start()` hook. Its pre-hook stores the controller and the post-hook checks the initialized family and local hunter flag. Only the plain controller with an EnemyCharacter component qualifies as a small monster. A failed registration schedules an inventory retry after the timer allows it. Later starts also trigger pruning of invalid references. Keep selected controllers unchanged and restore only transparency settings the mod disabled.
- Disable gathering glow raises `_IsRequestDisableCustomFilter` on CameraManager only when it is false. This is the one-frame flag set by `requestDrawOffGimmickGlow()`. Leave an existing request alone. Check each write and only clear a pending request on the same manager. The particle path stays active.
- Custom shadow variance scales the renderer's global value on edits. Keep the original until the game replaces it. Before the shadow controller applies its settings, hand back the global scale and its light's owned blend border. The next update uses the game result as the new baseline.
- Custom cascade blend registers a hook on `app.ShadowDistanceController.start()` before taking an indexed inventory of directional lights. The post-hook adds the initialized controller's `_Light`. If registration cannot read the light, request another inventory. Check known lights every 0.75 seconds and when a new one arrives. Retry failed variance and blend changes at that interval. Edits and script reset bypass the delay. Enabled lights get the selected blend border. Zero removes the transition. Keep disabled lights for later activation, restore only an unchanged override, retry failed restorations and drop invalid objects.
- Camera collision checks the master player camera every 0.75 seconds while active. Unpack its value-type holder only when the camera changes or the collision controller is missing. Read the setting block from that controller each check. Restore the old block before taking over a different one. Near and far alpha have separate originals.
- Hair and fur controls search the whole scene only on activation or a group change. The `app.MeshSetting.doAwakeBefore` hook queues each waking component once. Resolve its GameObject and Mesh during the update. Allow five attempts per queued source, 0.75 seconds apart, admitting at most eight due retries per frame. Disabling both groups discards discovery work. Failed restorations have a separate retry path with no attempt limit. Cache classifications by material name, including misses.
- Hair materials turn off `UseTempDither` and scale their own `AlphaAdjust` by 1.36 when present. Keep the two originals separately. Fur density changes the cutoff only on the outer ear mesh `ch00_800_2000.mesh` with `AirouFace`. The inner ear and face share the name. Outside ch07, leave fur with a stock AlphaTest_Ref of 0.50 or higher untouched except for that outer ear. Check each slot before changing the dither flag. Materials without a cutoff variable keep their usual dither handling. On Seikrets, match the body name, resource and layer together. Body_000, Body_001 and Body_500 use mesh 0000. Bodies 003 through 007 use meshes 0020 through 0060 in steps of ten. Both feather layers use the same calibration. Only Body_016 with mesh 0150 adds a third layer. Both density sliders interpolate linearly on either side of 1. At 0, 1 and 2, the ear cutoffs are 0.55, 0.35 and 0.20. The feather cutoffs are 0.65, the untouched game value (normally 0.10) and 0.03. For Body_016 only, the thin end is 0.55 on feather and feather3, and 0.50 on feather2. Menu edits and preset loads notify the material module. During a drag, apply changes at most once every 100 ms. Apply the last edit on release and reset buttons on the next render update. New meshes use that selection during discovery. Track the original `AlphaTest_Ref` independently of `UseTempDither`. Direct input can extend the density curves until each cutoff reaches zero or excludes even opaque tips. Refresh the layers independently when their endpoints differ. Compare the cutoff at single precision and restore each value only if the material still holds the mod's write.
- On registration, check a cached variable index against the current count and name. Search by name on a miss. Density edits reuse the verified index for each slot after checking mesh validity and material count. Process at most 12 discovery items per update and stop after the first item that reaches the millisecond budget. A single item can run over. The scene query, writes on a setting change and restoration are separate costs. Check validity, readiness, resource path, slot, material name and variable before restoring. Drop unloaded meshes and retry temporarily unreadable slots. On shutdown, release up to eight meshes and 16 actors per frame. Script reset drains both groups immediately.
- Exposure, bloom and fog use the effective settings table, currently the live settings. Camera changes invalidate cached lookups. Each override tracks the original and last write, accepts a newer game value and retries failed restorations on update. SDR controls suspend in HDR or when detection fails. The overlay uses independent settings. Write the upper limit first if the new lower limit would cross it. The two brightness endpoints must stay ordered at single precision. Ignore a crossed edit and reset an invalid pair on load. The renderer also limits the absolute volumetric fog draw distance after scaling.

## Title screen and cutscenes

`scene_protection.lua` decides whether the game is in gameplay: `app.CameraManager` exists, `get_IsEventCamera()` returns false and `ace.GameFlowManagerBase.get_CurrentGameStateType()` returns exactly `app.GameStateType.cIngame`. It checks on every update while it's needed, so cuts and skips need no polling. A missing manager, an unknown state or a failed read counts as "not gameplay", so the paused setting stays paused instead of leaking into cutscenes.

- **Disable LUT replacement on title screen and cutscenes** (off by default) gives the game back its own LUTs there. Back in gameplay, the replacement applies again at once.
- If the detection can't be created, only this option becomes unavailable. While it's on, LUT replacement stays paused everywhere, and the option stays editable with a warning, so players can turn it off.

## LUT replacement

- The mod replaces the two base slots, ColorCube 0 and 1, of the primary camera's `via.render.LDRColorCorrect`, which it reaches through the camera's `LDRPostProcess` component. The game's blend weight between them stays as it is. Slot 2 is only read for Diagnostics.
- It only writes while `LDRPostProcess` and its color grading are enabled. Otherwise, and whenever the camera or corrector changes, it restores what it wrote, as long as the old corrector still exists.
- **Choices.** Global replacement sets one Replacement LUT, Neutral or a custom LUT, for every slot. With Use LUT overrides on, each of the game's LUT paths can have its own choice: Follow global, Vanilla (the game's own LUT), Neutral or a custom LUT. Settings store `vanilla`, `neutral` or `custom:<relative path>.tex`.
- **Matching.** Each slot's choice comes from the path of the game's LUT in that slot, so an override follows that LUT across zones and slots. Paths are normalized to lowercase with forward slashes, without the `natives/stm/` prefix or the TEX version suffix.
- **Neutral** is the game's CommonHDR LUT, loaded from its game path, so it doesn't need Enable Loose File Loader.
- **Custom LUTs** are `.tex.241106027` files in `natives/STM/wilds_rehydrated/custom_lut/`, subfolders included. `custom_luts.lua` checks each selected file before the engine loads it: the header, the file length and the compressed block boundaries. It doesn't decode the data. Each entry keeps its result, including failures, until the next successful scan. Unused files are not read. A first selection of an unchecked custom file is the only selection click that can cause a TEX header read. It runs in `re.on_frame`, never while drawing the menu. Toggling replacement reuses the result. A custom LUT that's missing, fails the check or fails to load is replaced by Neutral for those grades and listed under Unavailable LUTs, and the selection is kept. If Neutral can't load, LUT replacement reports an error.
- **Loading.** LUTs load when the adapter is configured, during `re.on_frame`, and only the ones the selection uses. The engine keeps a loaded file, so replacing a custom LUT on disk takes effect after restarting the game.
- **Identity.** The getters can return different holder objects for the same texture, so the adapter compares the native resource pointer stored in each holder, not the holder itself.
- **Fast path.** When the game puts the same original back into a slot of the same corrector, the adapter rewrites the replacement it already verified there without reading it back. A new original, a new corrector and every restoration are still read back. Diagnostics count these rewrites as "Repeated writes/s".
- **Restoration** puts the original back only while the slot still holds the mod's texture, and reads it back.
- **Catalog.** While LUT replacement is on, every original path the adapter sees is added to the catalog, with the slots it appeared in. On load, the catalog sorts file keys before keeping up to 512 valid paths. It combines slot flags for paths that normalize to the same key. LUT Manager reports load and save errors. Failed writes stay pending until a retry succeeds. Map paths are grouped by map and season, with the game's seasons named Plenty, Fallow and Inclemency; event paths go under Events, library paths under Shared and the rest under Other resources.
- **Diagnostics.** Read active LUT reads the base slots, their blend weight, slot 2, its weight and the corrector's color cube element count, whether LUT replacement is on or not.
- **HDR.** Custom LUTs are made for SDR. While a custom LUT is active in HDR, the menu shows a caution.

## Settings

### Validation

- Startup, preset loads and shared preset imports validate the whole settings object. A menu edit validates its own key.
- Collections that didn't change keep the same table, so code that compares them by identity, such as the LUT choice cache, sees no change.

### Presets

- There are five custom preset slots. A preset stores the whole settings object.
- Preset names drop control characters and `#`, are trimmed, and are cut to 32 bytes without splitting a character. An empty name becomes "Custom preset".
- Share presets exports a slot to `shared_presets/<name>.json`, with the format `WildsRehydrated.preset`, format version 1 and the mod version. Filenames avoid characters and names Windows doesn't allow.
- Imports reject files from other formats and from newer format versions. The list shows up to 200 files, sorted without regard to case. For the selected file, it names the custom LUTs the preset uses that aren't installed.
- Saving and deleting presets write `presets.json` in the menu action, and an import writes it on the next frame, not through the delayed settings write. If the write fails, the previous slots stay and the menu says so.

### Writes

- Settings are written 0.35 seconds after the last edit. The check runs every frame, even with the menu closed, but doesn't read the clock when nothing is pending.
- Saving the configuration from REFramework and resetting scripts write anything pending at once.
- A failed write stays pending and retries after one second. If the clock is unavailable, a frame count stands in for it.
- This only groups writes; JSON writes still aren't atomic.

See REFramework's [JSON API](https://refdocs.praydog.com/api/json.html) and [file access rules](https://refdocs.praydog.com/api/fs.html).

## Menu

- The first two bounds of each setting are for dragging. Optional `min_limit` and `max_limit` extend the bounds independently for direct input, loading and presets. Apply the same clamp in the menu and in settings. Round integer controls after clamping.
- Vanilla applies the default visual settings. Slider reset uses the neutral multiplier, a fixed default, the live scene original or the game's display option. Reset is disabled without a valid target or when the displayed value already matches. It never changes the parent switch. A local value beyond the bar can still be restored if it fits the direct input limits and preserves the brightness interval. The draw list does not inherit ImGui's disabled tint. Use reset_ink for an enabled icon and faint for a disabled one because the Lua binding exposes no text color getter.
- The menu pushes its theme when its tree opens and pops every style it pushed before leaving, so other scripts keep their look. The accent colors only apply when the ImGui color layout is known, because REFramework exposes no color enum and the indices moved in newer ImGui versions.
- The title font loads once at startup from `reframework/fonts/WildsRehydrated/`. If it can't load, the title falls back to a larger size of the default font, then to the default font.
- A section's drawing code only runs while it's expanded. Its header, and a warning that must stay visible while it's folded, are drawn either way. This is only about the menu: the features in that section keep running whether it's open or not.
- The menu reuses its theme values, control functions and LUT choice lists instead of rebuilding them every frame.
- Text sizes and wrapped layouts are cached separately for the title and the body, cleared when the window size or the font size changes, and capped at 2048 sizes and 512 layouts. Tooltips wrap at a fixed width. These caches only hold UI data.

## Tests

Use Python 3.10 or newer. The suite runs the Lua code in Lupa's Lua 5.4 runtime against a simulated REFramework, so it doesn't need the game or a game dump. It does need a valid Wilds TEX export from ReShade LUT Baker as a fixture, which the repository doesn't include.

On Windows, from the repository root:

```powershell
python -m venv .venv
.venv/Scripts/python.exe -m pip install -r requirements-dev.txt
.venv/Scripts/python.exe tests/run_tests.py --fixture path/to/export.tex.241106027
```

Run it from the repository root, because the suites open source files by relative path. `--fixture` can be repeated. If Lupa is installed somewhere else, point to it (the mod itself doesn't need this):

```powershell
python tests/run_tests.py --deps path/to/python-dependencies --fixture path/to/export.tex.241106027
```

What the tests cover:

- `test_package_mod.py` runs first and checks the packager with a simulated `luac`, so it doesn't need one installed.
- `test_comparison_viewer.py` checks the HTML build, catalog validation and escaping without a browser.
- The runner then checks each fixture with `custom_luts.check` and compiles every Lua file.
- Each Lua suite runs in a fresh host with a fixed `os.clock`. Advance time explicitly to test a deadline. `test_exposure.lua`, `test_display.lua` and `test_render_properties.lua` share `render_host.lua`. `test_visibility.lua`, `test_shadows.lua` and `test_materials.lua` share `visibility_host.lua`. `test_lut.lua` covers the adapter and `test_mod.lua` covers startup, preset actions and saves. Both use `lut_host.lua`. The remaining suites cover the menu, saved data and delayed writes, shared preset files and settings validation.

The tests run against a simulated host. They don't measure frame rate and don't prove what the game's renderer does.

## Packaging

The packager builds one ZIP per release, and that same ZIP goes to Nexus Mods and GitHub Releases:

```powershell
python tools/package_mod.py
```

It reads the version from `WildsRehydrated.lua`, which must match the one in `modinfo.ini`, and writes `dist/WildsRehydrated-v<version>.zip`. The Lua files are compiled to Lua 5.4 bytecode and keep their names, relative source paths and line numbers, so errors in the REFramework log still point to the right file and line.

Compiling needs a Lua 5.4 `luac` with 4-byte instructions, 64-bit integers and double-precision floats. The builds use Lua 5.4.3, the same as Rise Rehydrated's, and REFramework loads them in Wilds. Pass it with `--luac`, set `LUAC`, put it in `.local/lua54/` or on PATH.

Previews ship the Lua source instead:

```powershell
python tools/package_mod.py --preview
```

The version must contain `-preview.`. Before the first release, keep `Version` in the repository's `modinfo.ini` in sync with the script. The packager sets the preview name and version in the ZIP under `dist/previews/<base version>/` and leaves the source files untouched.

Both builds contain exactly the same files: the Lua script and its modules, the custom LUT folder's README, the title font and its license, `modinfo.ini`, `thumbnail.png` and the license, as `reframework/autorun/WildsRehydrated/LICENSE.txt`. Documentation (`README.md` and `docs/`), tests, tools, `archive/` and your own custom LUTs never go in.

Before anything reaches `dist/`, the packager checks that every Lua module is on its list, that no compiled file contains a local path, that every compiled file loads, and that every file in the ZIP matches the staged copy. If a check fails, nothing is written and existing ZIPs stay untouched. A successful build replaces a ZIP with the same name, so don't rebuild a version that's already published or approved.

## Reference LUT converter

`tools/wilds_lut/` turns a baked ReShade CUBE into the 33 x 33 x 33 RGBA16F payload of a Wilds LUT. It doesn't write the TEX file: ReShade LUT Baker ships the same `wilds_lut.cpp` and wraps the payload in its own TEX writer, so report any change to it. It builds with CMake as a static library, plus the `wilds_lut_cli` test driver unless `WILDS_LUT_BUILD_CLI` is off.

## REFramework references

Before changing anything that touches the game, read REFramework's [performance and hook guidance](https://refdocs.praydog.com/api/general/best-practices.html), [resource ownership API](https://refdocs.praydog.com/api/types/REResource.html) and [thread hook storage](https://refdocs.praydog.com/api/thread.html). Keep the existing cached lookups, bounded work, idle paths and restoration behavior unless there's evidence for changing them.
