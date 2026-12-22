# AGENTS.md

Instructions for AI coding agents working in this repository. People are welcome to read it too.

Wilds Rehydrated is a REFramework Lua mod for Monster Hunter Wilds. It replaces the ReShade preset of the same name with a native mod that changes the game's own visuals at runtime, and it's built on Rise Rehydrated, the same author's mod for Monster Hunter Rise, adapted to Wilds. It's in preview. For now it replaces the game's color grading with custom 3D LUTs, adjusts the game's exposure, contrast, SDR output, bloom and fog, controls proximity fade, dithering and the gathering glow, and has custom presets you can share. The maintainer directs the work and reviews every change from the files themselves, so report exactly what you did.

Your task brief comes first. Briefs are in `archive/handoffs/` and earlier results in `archive/analysis/`. Read the ones your brief points to. Then read:

- `README.md`: what the mod does.
- `docs/DEVELOPMENT.md`: how the script runs and the rules for changing game values. Those rules are binding. Read it before you touch runtime code.
- `docs/MENU_DESIGN.md`: how the menu is built and the rules for its options, labels, tooltips and colors. Those rules are binding too. Read it before you add, move, rename or reword anything in the menu.
- [REFramework's documentation](https://refdocs.praydog.com/): the API the mod is built on. See the section below.

## Ground rules

- Don't commit, push, create branches or tags, or rewrite Git history. The maintainer commits by hand. Leave your changes in the working tree and list them in your report.
- Change only what the task asks for, one feature or fix at a time. If you spot something else worth fixing, report it instead of fixing it.
- Don't delete or move files the task doesn't cover.
- Don't change the mod's name or the description in `modinfo.ini` unless you're asked to.
- Keep each file's line endings. Lua and Python files use LF.
- Tracked files never contain absolute local paths, usernames, machine-specific values, game dumps or files from other mods.
- `archive/` is local and ignored by Git. Reports, measurements, captures, probes, harnesses and scratch scripts go in `archive/analysis/<topic>_<yyyymmdd>/`.
- Raw frames (`.rgb`, `.raw`, `.npy` and the like) are only for measuring. Capture just the region you measure, and once the numbers and the PNG or MP4 files that your report and the viewer use are written, delete the raw files.

## Building on Rise Rehydrated

[Rise Rehydrated](https://github.com/ISpectre23/Rise-Rehydrated) already solves most of what this mod needs. Adapt its code instead of building the mod from scratch, so the work goes faster and both mods behave the same. If it's checked out next to this repository, it's at `../Rise-Rehydrated`. It's the same author's mod, so its code can be copied freely; the limits on reference mods below don't apply to it.

- Before you write or change code, find the same part in Rise Rehydrated: a module, helper, setting, save logic, menu control, catalog, test or tool. Start from its current version and keep its structure, names and behavior.
- Change only what Wilds needs. That's usually the part that touches the game: types, methods, fields, timing and how the engine handles resources. Verify those in Wilds, as described under Facts and research.
- Write new code only where Rise has nothing to reuse, where Wilds measurably works differently, or where you find a better way than Rise's, and say which in your report.
- If you find a bug in code that came from Rise, or a better way than Rise's, say whether Rise should take the change too.

## Facts and research

- Only measured facts count as verified. Measure before you assume. What the maintainer sees in the game is a reliable observation, but its cause still has to be verified.
- Treat an observed behavior as evidence, not as proof of its cause. You can observe a behavior correctly and still be wrong about what produces it, which happens often in reverse engineering. Keep four things apart, in your notes and in your report:
  - observations: what you saw, and under which conditions;
  - verified facts: what a measurement, a test or a read-only probe confirmed;
  - hypotheses: explanations that fit the observations but haven't been verified;
  - conclusions: what you decided, and which verified facts it rests on.
- Wilds' engine isn't Rise's. When you port code from Rise Rehydrated, verify in Wilds the game behavior it relies on, and adapt only what differs.
- Check types, methods and fields in the game's IL2CPP dump (`archive/DumpWilds/`) or REFramework's Object Explorer.
- Before you write to something new, watch it with read-only probes in game: who writes it, how often and when.
- Don't hook the engine's native setters, such as those of `via.render.ToneMapping`, to count calls: a probe that did was followed by invalid exposure values, and the cause wasn't confirmed. Hook the game's own controller methods instead, such as the post-effect controllers' `applyToComponent`.
- Never write to the game's memory from outside or work around its protections. Everything goes through REFramework's API, as the mod does.
- Other mods in `archive/reference_mods/` are for research only. Study how they reach the engine, but don't copy their code or files, and check their license before borrowing a distinctive idea. If a feature uses another mod's values or data, say so in your report so it can be credited.

## REFramework documentation

Always check REFramework's documentation (https://refdocs.praydog.com) before you write or change code that touches the game, and follow it. It's the reference for both how to implement a feature and how to keep it fast.

- Read the pages for every API you use. Start with [best practices](https://refdocs.praydog.com/api/general/best-practices.html), which covers performance and hooks. The mod also relies on [sdk](https://refdocs.praydog.com/api/sdk.html), [re](https://refdocs.praydog.com/api/re.html), [REManagedObject](https://refdocs.praydog.com/api/types/REManagedObject.html), [RETypeDefinition](https://refdocs.praydog.com/api/types/RETypeDefinition.html), [REMethodDefinition](https://refdocs.praydog.com/api/types/REMethodDefinition.html), [REResource](https://refdocs.praydog.com/api/types/REResource.html) for resource ownership, [ValueType](https://refdocs.praydog.com/api/types/ValueType.html) for structs the game returns by value, [json](https://refdocs.praydog.com/api/json.html), [fs](https://refdocs.praydog.com/api/fs.html), [log](https://refdocs.praydog.com/api/log.html), [reframework](https://refdocs.praydog.com/api/reframework.html) and [imgui](https://refdocs.praydog.com/api/imgui.html). A hook that passes state from its pre-hook to its post-hook also needs [thread](https://refdocs.praydog.com/api/thread.html) for hook storage.
- Prefer the approach the documentation recommends over one that only seems to work.
- If existing code doesn't follow the documentation, report it instead of changing it, unless your task covers that code.
- If the documentation doesn't cover a case, check REFramework's source (https://github.com/praydog/REFramework) and say in your report what you based your choice on.

## Runtime code

- The mod runs on REFramework's Lua 5.4. Only `reframework/autorun/WildsRehydrated.lua` sits directly in `autorun`. The modules live in `autorun/WildsRehydrated/` and load with `require`.
- Create a new feature module inside `pcall`, as `WildsRehydrated.lua` does with `lut.lua`, so a missing game type only makes that feature unavailable. Shared helpers such as `managed.lua`, `hooks.lua` and `interval.lua` load with a plain `require`. Add every new runtime file to the list in `tools/package_mod.py` (the build fails if a Lua module is missing from it), and add new files other than Lua modules, such as a font, to the expected set in `tests/test_package_mod.py`.
- Name a file after what it controls in the game, not after a menu section or a generic word such as "overrides" or "effects". The menu gets reorganized; the game objects don't. Use the shortest name that says it: `exposure.lua`, not `auto_exposure.lua`. One game object driven by one mechanism stays in one file even when its controls sit under different menu sections, and controls under one heading go to different files when they touch different objects. `docs/DEVELOPMENT.md` keeps a table from each menu control to its file. A module's tests live in `tests/test_<module>.lua`. Rename a file when its contents change meaning, not for features nobody has scheduled.
- Keep these names: `reframework/autorun/WildsRehydrated.lua`, `reframework/autorun/WildsRehydrated/custom_luts.lua` and the custom LUT folder `natives/STM/wilds_rehydrated/custom_lut`. [ReShade LUT Baker](https://github.com/ISpectre23/ReShade-LUT-Baker) finds the mod by them, and its guides send users there. If a task needs to rename one, stop and say so.
- Rules for changing game values (details in `docs/DEVELOPMENT.md`):
  - own only what you change, and let newer values from the game win, even one equal to the mod's: it becomes the value to restore;
  - read the value back after writing wherever the game can reject or overwrite it, and restore only while the game still holds the mod's value. The LUT adapter's fast path is the one approved exception; keep it as `docs/DEVELOPMENT.md` describes it;
  - never drop a failed restoration: keep what you need to retry it, and retry it while the script runs, from a queue, on the next scan or when the option changes;
  - when a feature is off and nothing is pending, do no work;
  - read game values fresh on every update, and check that a game object kept between frames is still the same one before using it.
- Turning an option off, turning off **Enable mod** and resetting scripts all give the game back its own values. Resetting scripts keeps the LUT selection, so it applies again after the reload. A restoration that fails during a script reset can't be retried, because the script's state is gone. Log the failure; if the value stays modified, restarting the game restores it. A failed LUT restoration also saves LUT replacement off.
- If a type, method or field is missing, only the features that need it become unavailable, and the menu hides them or says so. The rest keeps working.
- If the game state can't be read, fail closed: settings that pause on the title screen and in cutscenes stay paused.
- A new feature that can stay off registers its hooks through `hooks.lua` the first time it's needed, and a hook only counts as active once its effect has run. When a pre-hook passes state to its post-hook, keep it in REFramework's thread hook storage, so nested calls get their own.
- Saved settings, presets and the LUT catalog load once at startup. Read files and load resources on demand in the `re.on_frame` callback, never in the `BeginRendering` callback where the modules' `tick` functions run, or while the menu draws.
- Log errors through `fail` in `WildsRehydrated.lua`. It only logs the first failure for each operation key, so give each operation its own key. Put the message in the view or the module's status too, so the menu shows it.
- Match the surrounding code style.

## Performance

The mod runs inside every frame the game renders and shares REFramework's Lua state with the player's other scripts, so performance is part of correctness. The goal is the lowest possible cost without changing what the player sees. Follow REFramework's best practices and these rules:

- **Working is not enough: pick the cheapest design.** Before you write a feature, find every way the engine offers to reach the effect and choose the cheapest one that's correct, in this order: a persistent value written once and checked rarely; a hook on a method that runs once per object, such as its start, or once per frame; and a hook on a method that runs many times per frame, only when nothing cheaper reaches the effect. In your report, list the candidates you checked, what each costs and why the one you chose is the cheapest that works. If you ship a costlier one, say what blocked the cheaper ones.
- **Per-frame garbage is the main cost.** With its default settings, REFramework runs garbage collection after every rendered frame, so tables, closures and strings created in per-frame paths and hooks add collection work every frame, while a large heap that stays alive costs little. Reuse tables and handlers, pass current values as arguments, and build menu and status text only when it changes.
- **Every hooked call has a cost,** even when the callback returns at once. Hook only what a feature needs, register the hook the first time the feature is used, leave out a pre- or post-callback you don't need and return early when there's nothing to do. Prefer a method that runs once per frame over one that runs for every object. A hook stays in place until scripts are reset, so a feature that's off must leave its hook idle.
- **Look things up once.** Resolve types, methods and fields when the module loads and keep them. Never look them up by name in a per-frame path. Call the generic managed-object functions, such as `get_field`, `set_field` and `get_type_definition`, through `managed.lua`, because looking them up on each object allocates. Call game methods through bindings resolved once, as `lut.lua` does with `bind`.
- **Calls into the game cost more than Lua.** Read each value once per update and write only when it differs from the target.
- **Find new objects through events, not by searching.** Never search the scene every frame. To catch objects that appear later, hook a method each object runs once, such as its start or awake, instead of searching the scene again. Search periodically only when no such event exists, on a timer (`interval.lua`), and spread the work across frames. A one-off search runs only when a setting change, a scene change, a script reset or a diagnostic request, such as Read active LUT, needs a fresh inventory.
- **Bound the work per frame,** such as retries of failed restorations, and write settings after a short delay, not on every edit.
- **Off costs nothing.** With the mod disabled or a feature turned off, its per-frame path only checks its own setting and returns: no calls into the game, no garbage, no searches and no timers. A Vanilla choice writes nothing, and a feature whose choices all resolve to Vanilla costs the same as off. Measure the cost with everything off and report it; anything above the noise needs a reason. Turning a feature on or off spreads its inventory and its restorations across frames, so neither the click nor the restore causes a frame over 1 ms.
- **Collapsed menu sections do no drawing work.** This rule only covers the menu: the code that draws a section's controls, text and tooltips runs only while the section is expanded. The features in that section keep running at runtime whether the section is open or not. The header, and a warning that must stay visible while the section is folded, are the only exceptions.
- **Measure.** A change made for performance needs a measurement before and after, in game, in the same scene, camera position and settings, with several repeats: Lua time per frame and memory allocated per frame, with their spread, and the peak and the frames over 1 ms for each feature on its own. A periodic spike is a stutter even when the average is low. Put the numbers in your report. Less garbage per frame counts as a gain even when the time doesn't move. If the gain is within the noise, revert the change, and without a measured gain keep the existing cached lookups, bounded work and idle paths. Allocation counts on the simulated host help catch regressions, but they don't replace measuring in game.
- **Don't trade safety for speed.** Readback checks, restorations and error handling stay, and behavior and visuals don't change, unless the task says otherwise.

## Color grading

These decisions are settled. Don't change them unless you're asked to.

- Custom LUTs are Wilds TEX files: `.tex.241106027`, 33 × 33 × 33, RGBA16F, GDeflate. Before the engine loads the selected file, `custom_luts.lua` checks its container: the header, the file length and the compressed block boundaries. It doesn't decode the data or check the colors; the engine decodes it.
- ReShade LUT Baker exports them. It's the maintainer's own project, in its own repository, so don't change it from here.
- LUT replacement works on the two base slots, 0 and 1, and keeps the game's blend weight between them. Global replacement sets one Replacement LUT for every slot, and LUT overrides set one for each of the game's LUT paths: Follow global, Vanilla (the game's own LUT), Neutral or a custom LUT.
- Slot 2 is the game's conditional layer, seen so far in cutscenes and events. For now the mod only reads it for Diagnostics and leaves its texture and weight to the game. Never put Neutral (CommonHDR) in slot 2, because its curve would apply twice. A future option that removes slot 2 sets its weight to 0 and gives the game's weight back afterwards.
- The selected LUT applies everywhere by default, title screen and cutscenes included. Disable LUT replacement on title screen and cutscenes is opt-in.
- Neutral is the game's CommonHDR LUT, the base every grade is made over. Grades are made in SDR with minimum brightness 0/20, maximum brightness 20/20 and middle brightness 10/20, the settings ReShade LUT Baker's guide asks of authors. The game's brightness sliders act after the LUT, so players can use any brightness in SDR. HDR hasn't been measured.
- An intensity slider for the base slots and LUTs made for HDR are planned for later. Don't add them unless you're asked to.
- `tools/wilds_lut/` is the reference converter. It turns a baked ReShade CUBE into the 33³ RGBA16F payload of a Wilds LUT; it doesn't write the TEX file. ReShade LUT Baker ships the same `wilds_lut.cpp` and wraps the payload in its own TEX writer. Don't change it unless the task asks, and report any change so Baker can follow.

## Settings and presets

- Defaults and validation live in `settings.lua`. Every new setting gets a default, validation and a test.
- A setting key repeats the words of its menu label in snake_case: `custom_<x>` or `disable_<x>` for the checkbox and `<x>` for its value. Add the family when the word alone is ambiguous, as in `height_fog_density`, `volumetric_fog_density` or `sdr_gamma`. An option that turns a control off on the title screen and in cutscenes is `preserve_cinematic_<x>`, as in Rise Rehydrated. Internal ids, such as groups, capabilities and error keys, use the same words.
- New settings start with the game's own behavior unless the task says otherwise.
- A preset stores the whole settings object, so new settings go in presets too. Keeping one out of presets is the maintainer's call.
- Don't write migration code for settings that only existed in preview builds. If a change affects settings from a public release, say so in your report.

## Comments and text

Code comments:

- Write them in plain English and explain why, not what.
- A developer who never followed the project must understand them. No preview or version numbers, task names, agent names, tickets, TODOs, archive paths, measurements or team decisions.

Menu text:

- Use American English.
- Write for players: what an option does and what it costs, without engine internals.
- Menu section names are in Title Case. Everything inside a section is in sentence case, apart from names like LUT Manager.
- Before you add or rename an option, check whether the sibling mod, Rise Rehydrated, has the same one. If it does, use its exact label, such as LUT Manager, LUT replacement, Replacement LUT, Neutral or Refresh custom LUTs. ReShade LUT Baker's guides use these labels too.
- "Vanilla" means the game's stock value. Use "Game value" where the game's own options change the value.
- User documentation is written separately. Don't create or rewrite README, guides, changelogs or Nexus texts unless you're asked to. Report every label or behavior change so they can follow.
- When a rule or the lifecycle changes, update `docs/DEVELOPMENT.md` in the same plain style.

## Scope

- Don't add what the game's options or REFramework already do. The exception is a setting that shapes the look of a place, such as vignette, because the mod can change it per place with Environment Profiles and keep it in presets. Never duplicate the game's HDR settings, such as peak brightness and paper white.
- Environment Profiles only take settings that shape the look of a place: tone and color, exposure, bloom, fog and vignette. Lens and technical preferences, such as lens distortion, FXAA, dithering, proximity fades and the gathering glow, stay global. Add a setting to them only when the brief asks for it.
- Don't add a feature just because Rise Rehydrated has it. The brief says what to port.
- REFramework logs an `[error] [JSON]` line for each data file that doesn't exist yet. That's expected; don't try to silence it.

## In-game work

- Unless the brief says otherwise, test in SDR at native resolution, with frame generation off. Grade comparisons use minimum brightness 0/20, maximum brightness 20/20 and middle brightness 10/20.
- Record the game version, the REFramework build and the graphics and display settings with every measurement.
- Compare in the same scene, camera position and settings, on a still frame. Measure the game's own frame-to-frame noise first and report your results against it.
- Install builds from the ZIP and check that the installed files match it. Back up the player's saved data in `reframework/data/WildsRehydrated/` first and put it back afterwards.
- When a value is a matter of taste, such as a cutoff, a density or a curve, don't pick it yourself. Before preparing anything, ask the maintainer whether to judge it in game or in the comparison viewer, weighing which is quicker to build and to compare: the viewer suits still comparisons with many candidates, such as feather or fur cutoffs, and the game suits values that need motion or a search for limits, such as film grain. For the viewer, use `tools/comparison_viewer/`: write its JSON list next to your frames in the analysis folder and build the page there. Use full frames at native resolution, the game's own look first and each candidate numbered, so the maintainer can flip between them in place, zoom and pick. Don't make composite sheets of small tiles to choose from. Judge what the eye perceives, such as fullness, shape and how far tips reach, not mean brightness or coverage, unless a metric has first been shown to match the maintainer's pick.
- Remove anything else you installed for testing, such as probes, harnesses, capture add-ons or test LUTs, when you finish. Put back the approved mod files and the maintainer's ReShade setup, and list every installed file with its SHA-256 in your report.

## Tests and builds

- Use Python 3.10 or newer and install `requirements-dev.txt`. From the repository root, run `python tests/run_tests.py --fixture <file>`, where `<file>` is a valid Wilds TEX export. `--fixture` can be repeated. If Lupa is installed elsewhere, point to it with `--deps`. The suite must pass before you hand work back.
- Add or update tests for every behavior change, and check that each new test fails when you break the behavior it covers.
- When the code relies on how the game behaves, also test the behavior it doesn't expect: a call that writes nothing, a call that writes the mod's own value, and a writer the mod doesn't watch.
- The suite runs against a simulated REFramework, so it can't prove what the game does. List what still needs an in-game check, and never report in-game results you didn't see.
- Previews: give the build the next preview number in `VERSION` in `WildsRehydrated.lua` (`x.y.z-preview.N`) and run `python tools/package_mod.py --preview`. Until the first release, `modinfo.ini` carries the same version; after it, `modinfo.ini` stays at the last release. Its name stays "Wilds Rehydrated": only the copy inside the preview ZIP gets the preview name and version.
- Releases: `VERSION` and `modinfo.ini` match, and `python tools/package_mod.py` builds the ZIP (see Packaging in `docs/DEVELOPMENT.md`). A build overwrites a ZIP with the same name, so never rebuild a version that's published or approved.
- Every build ships the readable Lua source. Don't add bytecode, obfuscation, minification or stripping.

## Report

When you finish, write a short report in `archive/analysis/<topic>_<yyyymmdd>/REPORT.md` with:

- what changed, file by file;
- what you ported from Rise Rehydrated, by file and function, and what you wrote new and why;
- your findings, with observations, verified facts, hypotheses and conclusions kept apart;
- the tests you ran and their result;
- the REFramework documentation pages you followed;
- before-and-after measurements, if the change can affect performance;
- the package path and its SHA-256, if you built one;
- the files you installed in the game and their SHA-256, if any;
- what you verified in game and what you couldn't, including what still needs an in-game check;
- anything you noticed but didn't change.

If the brief splits the work into steps, stop at the report of the current step.
