# AGENTS.md

Instructions for AI coding agents working in this repository. People are welcome to read it too.

Wilds Rehydrated is a REFramework Lua mod for Monster Hunter Wilds. It replaces the ReShade preset of the same name with a native mod that changes the game's own visuals at runtime, and it's built on Rise Rehydrated, the same author's mod for Monster Hunter Rise, adapted to Wilds. It's in preview. For now it replaces the game's color grading with custom 3D LUTs. The maintainer directs the work and reviews every change from the files themselves, so report exactly what you did.

Your task brief comes first. Briefs are in `archive/handoffs/` and earlier results in `archive/analysis/`. Read the ones your brief points to.

## Ground rules

- Don't commit, push, create branches or tags, or rewrite Git history. The maintainer commits by hand. Leave your changes in the working tree and list them in your report.
- Change only what the task asks for, one feature or fix at a time. If you spot something else worth fixing, report it instead of fixing it.
- Don't delete or move files the task doesn't cover.
- Don't change the mod's name or the description in `modinfo.ini` unless you're asked to.
- Keep each file's line endings. Lua and Python files use LF.
- Tracked files never contain absolute local paths, usernames, machine-specific values, game dumps or files from other mods.
- `archive/` is local and ignored by Git. Reports, measurements, captures, probes, harnesses and scratch scripts go in `archive/analysis/<topic>_<yyyymmdd>/`.

## Building on Rise Rehydrated

[Rise Rehydrated](https://github.com/ISpectre23/Rise-Rehydrated) already solves most of what this mod needs. Adapt its code instead of building the mod from scratch, so the work goes faster and both mods behave the same. If it's checked out next to this repository, it's at `../Rise-Rehydrated`. It's the same author's mod, so its code can be copied freely; the limits on reference mods below don't apply to it.

- Before you write new code, find the same part in Rise Rehydrated: a module, helper, setting, save logic, menu control, catalog, test or tool. Start from it and keep its structure, names and behavior.
- Change only what Wilds needs. That's usually the part that touches the game: types, methods, fields, timing and how the engine handles resources. Verify those in Wilds, as described under Facts and research.
- Write new code only where Rise has nothing to reuse, or where Wilds measurably works differently, and say which in your report.
- If you find a bug in code that came from Rise, report whether Rise has it too.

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
- Never write to the game's memory from outside or work around its protections. Everything goes through REFramework's API, as the mod does.
- Other mods in `archive/reference_mods/` are for research only. Study how they reach the engine, but don't copy their code or files, and check their license before borrowing a distinctive idea. If a feature uses another mod's values or data, say so in your report so it can be credited.

## REFramework documentation

Always check REFramework's documentation (https://refdocs.praydog.com) before you write or change code that touches the game, and follow it. It's the reference for both how to implement a feature and how to keep it fast.

- Read the pages for every API you use. Start with [best practices](https://refdocs.praydog.com/api/general/best-practices.html), which covers performance and hooks. The mod also relies on [sdk](https://refdocs.praydog.com/api/sdk.html), [re](https://refdocs.praydog.com/api/re.html), [REManagedObject](https://refdocs.praydog.com/api/types/REManagedObject.html), [RETypeDefinition](https://refdocs.praydog.com/api/types/RETypeDefinition.html), [REMethodDefinition](https://refdocs.praydog.com/api/types/REMethodDefinition.html), [REResource](https://refdocs.praydog.com/api/types/REResource.html) for resource ownership, [json](https://refdocs.praydog.com/api/json.html), [fs](https://refdocs.praydog.com/api/fs.html), [log](https://refdocs.praydog.com/api/log.html), [reframework](https://refdocs.praydog.com/api/reframework.html) and [imgui](https://refdocs.praydog.com/api/imgui.html). A hook that passes state from its pre-hook to its post-hook also needs [thread](https://refdocs.praydog.com/api/thread.html) for hook storage.
- Prefer the approach the documentation recommends over one that only seems to work.
- If existing code doesn't follow the documentation, report it instead of changing it, unless your task covers that code.
- If the documentation doesn't cover a case, check REFramework's source (https://github.com/praydog/REFramework) and say in your report what you based your choice on.

## Runtime code

- The mod runs on REFramework's Lua 5.4. Only `reframework/autorun/WildsRehydrated.lua` sits directly in `autorun`. The modules live in `autorun/WildsRehydrated/` and load with `require`.
- Keep these names: `reframework/autorun/WildsRehydrated.lua`, `reframework/autorun/WildsRehydrated/custom_luts.lua` and the custom LUT folder `natives/STM/wilds_rehydrated/custom_lut`. [ReShade LUT Baker](https://github.com/ISpectre23/ReShade-LUT-Baker) finds the mod by them, and its guides send users there. If a task needs to rename one, stop and say so.
- Rules for changing game values:
  - own only what you change, and let newer values from the game win;
  - read the value back after writing wherever the game can reject or overwrite it, and restore only while the game still holds the mod's value. The LUT adapter has one approved exception: when the game puts the same original back into a slot of the same corrector, it rewrites the replacement it already verified there without reading it back. Keep that fast path. A new original, a new corrector and every restoration are still read back;
  - never drop a failed restoration: keep what you need to retry it, and retry it while the script runs, from a queue, on the next scan or when the option changes. One that fails during a script reset can't be retried, because the script's state is gone. Report it, so the log says to restart the game if the value stays modified;
  - when a feature is off and nothing is pending, do no work;
  - read game values fresh on every update, and check that a game object kept between frames is still the same one before using it.
- Choosing Vanilla, turning an option off and resetting scripts all give the game back its own values. Resetting scripts restores the game's LUTs before the script unloads but keeps the selected LUT, so it applies again after the reload. If that restoration fails, the selection is saved as Vanilla and the log says to restart the game.
- If a type, method or field is missing, only the features that need it become unavailable, and the menu hides them or says so. The rest keeps working.
- Pin game holders and other managed objects you keep with `add_ref()`, and never call `release()` on them: drop the Lua reference when you're done, and REFramework releases it. Match each `REResource:add_ref()` with `release()`, including on failure.
- Register hooks through `hooks.lua`. A hook only counts as active once its effect has run. When a pre-hook passes state to its post-hook, keep it in REFramework's thread hook storage, so nested calls get their own.
- Saved settings and the LUT catalog load once at startup. Finding, checking and loading LUT files happen on demand in the `re.on_frame` callback, never in the `BeginRendering` callback where `lut.tick` runs, or while the menu draws.
- Match the surrounding code style.

## Performance

The mod runs inside every frame the game renders and shares REFramework's Lua state with the player's other scripts, so performance is part of correctness. The goal is the lowest possible cost without changing what the player sees. Follow REFramework's best practices and these rules:

- **Per-frame garbage is the main cost.** With its default settings, REFramework runs garbage collection after every rendered frame, so tables, closures and strings created in per-frame paths and hooks add collection work every frame, while a large heap that stays alive costs little. Reuse tables and handlers, pass current values as arguments, and build menu and status text only when it changes.
- **Every hooked call has a cost,** even when the callback returns at once. Hook only what a feature needs, register the hook the first time the feature is used, leave out a pre- or post-callback you don't need and return early when there's nothing to do. Prefer a method that runs once per frame over one that runs for every object. A hook stays in place until scripts are reset, so a feature that's off must leave its hook idle.
- **Look things up once.** Resolve types, methods and fields when the module loads and keep them. Never look them up by name in a per-frame path. Call the generic managed-object functions, such as `get_field`, `set_field` and `get_type_definition`, through `managed.lua`, because looking them up on each object allocates. Call game methods through bindings resolved once, as `lut.lua` does with `bind`.
- **Calls into the game cost more than Lua.** Read each value once per update and write only when it differs from the target.
- **Limit scene searches.** Never search the scene every frame. Periodic discovery runs on a timer (`interval.lua`). A one-off search runs only when a setting change, a scene change, a script reset or a diagnostic request, such as Read active LUT, needs a fresh inventory.
- **Bound the work per frame,** such as retries of failed restorations, and write settings after a short delay, not on every edit.
- **Collapsed menu sections do no drawing work.** This rule only covers the menu: the code that draws a section's controls, text and tooltips runs only while the section is expanded. The features in that section keep running at runtime whether the section is open or not. The header, and a warning that must stay visible while the section is folded, are the only exceptions.
- **Measure.** A change made for performance needs a measurement before and after, in game, in the same scene, camera position and settings, with several repeats: Lua time per frame and memory allocated per frame, with their spread. Put the numbers in your report. Less garbage per frame counts as a gain even when the time doesn't move. If the gain is within the noise, revert the change, and without a measured gain keep the existing cached lookups, bounded work and idle paths. Allocation counts on the simulated host help catch regressions, but they don't replace measuring in game.
- **Don't trade safety for speed.** Readback checks, restorations and error handling stay, and behavior and visuals don't change, unless the task says otherwise.

## Color grading

These decisions are settled. Don't change them unless you're asked to.

- Custom LUTs are Wilds TEX files: `.tex.241106027`, 33 × 33 × 33, RGBA16F, GDeflate. Before the engine loads the selected file, `custom_luts.lua` checks its container: the header, the file length and the compressed block boundaries. It doesn't decode the data or check the colors; the engine decodes it.
- ReShade LUT Baker exports them. It's the maintainer's own project, in its own repository, so don't change it from here.
- A custom LUT replaces the two base slots, 0 and 1, and keeps the game's blend weight between them.
- Slot 2 is the game's conditional layer, seen so far in cutscenes and events. For now the mod only reads it for Diagnostics and leaves its texture and weight to the game. Never put Neutral (CommonHDR) in slot 2, because its curve would apply twice. A future option that removes slot 2 sets its weight to 0 and gives the game's weight back afterwards.
- The selected LUT applies everywhere by default, title screen and cutscenes included. Using the game's color grading there instead is opt-in.
- Neutral is the game's CommonHDR LUT, the base every grade is made over. Grades are made in SDR with minimum brightness 0/20, maximum brightness 20/20 and middle brightness 10/20, the settings ReShade LUT Baker's guide asks of authors. The game's brightness sliders act after the LUT, so players can use any brightness in SDR. HDR hasn't been measured.
- An intensity slider for the base slots and LUTs made for HDR are planned for later. Don't add them unless you're asked to.
- `tools/wilds_lut/` is the reference converter. It turns a baked ReShade CUBE into the 33³ RGBA16F payload of a Wilds LUT; it doesn't write the TEX file. ReShade LUT Baker ships the same `wilds_lut.cpp` and wraps the payload in its own TEX writer. Don't change it unless the task asks, and report any change so Baker can follow.

## Settings

- Defaults and validation live in `settings.lua`. Every new setting gets a default, validation and a test.
- New settings start with the game's own behavior unless the task says otherwise.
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

## Menu design

`menu.lua` draws the menu. For now it's one tree of plain ImGui controls. As the mod grows, it takes the menu design of [Rise Rehydrated](https://github.com/ISpectre23/Rise-Rehydrated), so the two mods look and behave the same. Apply the rules below to new menu work and to the controls your task changes. Leave the rest of the current menu as it is unless the task asks for it.

- **Reference.** Rise Rehydrated's `menu.lua` is the model for structure, helpers, tooltips and status lines. When Wilds needs something Rise already has, such as its `toggle`, `hint`, `heading`, `subsection`, `caption`, `text`, `note`, `warning`, `caution` or `error_message` helpers, port the same behavior instead of inventing another.
- **Sections.** Top-level sections are in Title Case and start collapsed. Put a new option in the section it belongs to. Adding, reordering or nesting sections is the maintainer's call. Diagnostics stays last and collapsed.
- **Headings.** Group options under headings. Use subheadings only where a group needs nesting.
- **Order inside a section.** What concerns the whole section comes first: its intro note, its master switch and its warnings. Then come the option groups under their headings, each with its own status lines right below the heading. An option that pauses others sits right below the option it affects, or at the top of the section when it covers all of it.
- **Labels.** Follow Rise's patterns, in sentence case: "Custom <setting>" for a value the mod overrides, "Disable <effect>" to remove a game effect, "Use <mode>" for an alternative behavior, and "Enable <name>" only for master switches. Add a unit in parentheses where it helps, as in "Custom exposure (EV)". Buttons start with a verb, such as "Refresh custom LUTs" or "Read active LUT".
- **Options.** A checkbox with its tooltip, and its controls indented below it only while it's on.
- **Blocked options.** Grey out an option while another setting or the display mode blocks it. When the block is another option in the same section, such as its master switch, the blocking option's tooltip says what it governs, unless a label already makes it clear. Otherwise say why in a warning at the top of the section or group. An option that the game's state suspends stays editable, so players can set it up before it resumes, and a status line explains why it isn't active. Pausing on the title screen and in cutscenes doesn't grey anything out.
- **Sliders and fields.** Sliders fill the width and have no label of their own: the checkbox above names them, or a caption goes over the field. Ranges come from `settings.lua`. Show the unit in the format, such as EV, deg or s. A value that multiplies the game's own value ends in "x" (1.00x keeps the game's value); a value the mod sets directly shows just the number.
- **Tooltips.** Every option has one, with the option's label as its title. Start with a verb, such as Adjust, Set, Use or Suspend, and say what the option does and what it costs, one paragraph per idea. Give the range when it isn't obvious and what the ends do. Name other options by their exact label. A control with two values gets a tooltip on each. A requirement the mod can't check, such as Enable Loose File Loader, goes in a requirement line. A tooltip can say that the option needs a game setting, but warnings about the game's current settings, such as HDR being on, go in the section's status lines.
- **Status lines.** Keep neutral status, warnings the player has to fix, cautions for requirements the mod can't check and errors apart, with error details folded under Error details. A warning that matters while its section is folded also shows under the folded header.
- **Drawing text.** All text wraps to the window. `imgui.text` doesn't wrap, so don't use it for anything longer than a short line; port Rise's wrapping text helpers when the menu needs them. Don't draw separators of your own, and keep spacing like the surrounding code.
- **Folded blocks.** Long or secondary content goes in a subsection that starts folded, like Diagnostics and Observed LUT paths.
- **Text colors.** The menu has no color theme yet. When it gets one, use Rise Rehydrated's color meanings, never color as decoration:
  - default: option labels, values and tooltip text;
  - accent: the title, headings, tooltip titles, confirmation notices, and whatever applies right now, such as the active LUT;
  - gray: notes, captions, column labels and secondary details that apply;
  - dim gray: subheadings and details that don't apply right now, such as an option that's off;
  - red: warnings and failure notices;
  - amber: requirements the mod can't check;
  - disabled controls: greyed out by ImGui, never colored by hand.
- **Narrow windows.** The layout must still work when the REFramework window is narrow: long text wraps, rows of buttons fall back to one per line and columns to a caption above each field.
- **Unavailable features.** Hide their controls and show a note. A switch that other options depend on stays visible instead, greyed out, with a warning that says why. An unavailable option that's on and keeps something else from working stays editable, so players can turn it off, with a warning that says so. Don't show "waiting" notes while hooks install.
- **Colors and fonts.** Pop every style you push before leaving the menu, so other scripts keep their look. Don't add colors, fonts or images unless you're asked to.
- **Existing layout and text.** Moving, renaming or regrouping options, and rewording existing labels, tooltips and notes, is the maintainer's call. Propose it in your report instead.

## Scope

- Don't add what the game's options or REFramework already do. That includes the game's HDR settings, such as peak brightness and paper white.
- Don't add a feature just because Rise Rehydrated has it. The brief says what to port.
- REFramework logs an `[error] [JSON]` line for each data file that doesn't exist yet. That's expected; don't try to silence it.

## In-game work

- Unless the brief says otherwise, test in SDR at native resolution, with frame generation off. Grade comparisons use minimum brightness 0/20, maximum brightness 20/20 and middle brightness 10/20.
- Record the game version, the REFramework build and the graphics and display settings with every measurement.
- Compare in the same scene, camera position and settings, on a still frame. Measure the game's own frame-to-frame noise first and report your results against it.
- Install builds from the ZIP and check that the installed files match it. Back up the player's saved data in `reframework/data/WildsRehydrated/` first and put it back afterwards.
- Remove anything else you installed for testing, such as probes, harnesses, capture add-ons or test LUTs, when you finish. Put back the approved mod files and the maintainer's ReShade setup, and list every installed file with its SHA-256 in your report.

## Tests and builds

- Use Python 3.10 or newer and install `requirements-dev.txt`. From the repository root, run `python tests/run_tests.py --fixture <file>`, where `<file>` is a valid Wilds TEX export. `--fixture` can be repeated. If Lupa is installed elsewhere, point to it with `--deps`. The suite must pass before you hand work back.
- Add or update tests for every behavior change, and check that each new test fails when you break the behavior it covers.
- The suite runs against a simulated REFramework, so it can't prove what the game does. List what still needs an in-game check, and never report in-game results you didn't see.
- Previews: give the build the next preview number in `modinfo.ini` (`x.y.z-preview.N`), create your `archive/analysis/<topic>_<yyyymmdd>/` folder and run `python tools/package_mod.py <zip>` with a new ZIP path inside it. The packager doesn't create folders and overwrites an existing file. It packs `modinfo.ini`, the entry script, every module, the title font, the custom LUT README and the repository `LICENSE` as `reframework/autorun/WildsRehydrated/LICENSE.txt`, checks the ZIP against the source and prints its SHA-256. Never put a ZIP in a tracked folder, and don't rebuild a version that's published or approved.
- Release builds, once they exist, are plain Lua bytecode that keeps line numbers. Don't add obfuscation, minification or stripping.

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
