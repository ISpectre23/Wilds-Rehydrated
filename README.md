<p align="center">
  <img alt="Wilds Rehydrated" src="docs/images/logos/monhun/wilds-rehydrated-monhun-animated.svg" width="890">
</p>

<p align="center"><i>The game finally looks alive.</i></p>

Wilds Rehydrated is a native visual customization mod for Monster Hunter Wilds. It's built on [Rise Rehydrated](https://github.com/ISpectre23/Rise-Rehydrated) and gives you direct control over the game's own visuals, starting with color grading.

Everything runs through [REFramework](https://github.com/praydog/REFramework) and the game's own rendering. No ReShade, no external shaders. It replaces the ReShade preset of the same name, which is no longer developed.

## Status

Wilds Rehydrated is in early development and there's no release yet. More of Rise Rehydrated's controls will follow as they're adapted to Wilds.

## What you can change

- **Color grading:** replace the game's LUTs with Neutral or your own, everywhere or one game LUT at a time. You can also keep the game's own grading on the title screen and during cutscenes.
- **Presets:** five slots for your own looks, which you can export and share one by one.

Hovering over a control in game shows a short description.

## Installation

You need [REFramework](https://github.com/praydog/REFramework-nightly/releases) for Monster Hunter Wilds.

Copy the `reframework` and `natives` folders into your Monster Hunter Wilds folder, next to the game's executable (`...\steamapps\common\MonsterHunterWilds`). Overwrite files if asked, then launch the game.

Then, in game:

1. To use your own LUTs, open **REFramework > LooseFileLoader** and turn on **Enable Loose File Loader**.
2. Open **REFramework > Script Generated UI > Wilds Rehydrated**.

Your settings and presets are saved in `reframework\data\WildsRehydrated\`. To uninstall, remove `reframework\autorun\WildsRehydrated.lua` and the `WildsRehydrated` folders in `reframework\autorun`, `reframework\fonts` and `reframework\data`. Your custom LUTs are in `natives\STM\wilds_rehydrated\`, so keep a copy before you remove that folder too.

## Custom LUTs

Create a compatible `.tex.241106027` LUT, for example by exporting **Monster Hunter Wilds** in [ReShade LUT Baker](https://github.com/ISpectre23/ReShade-LUT-Baker), drop it into `natives\STM\wilds_rehydrated\custom_lut\` and pick it in the LUT Manager. Baker's [Monster Hunter Wilds guide](https://github.com/ISpectre23/ReShade-LUT-Baker/blob/main/docs/MONSTER_HUNTER_WILDS.md) explains how to grade over Neutral and which game settings to use.

**Refresh custom LUTs** finds new files, but the game doesn't reload a file it has already loaded. Restart Wilds after replacing one.

## Compatibility

- Custom LUTs are made for SDR. In HDR they may look different.
- Other mods that change the game's color grading at the same time will fight over it. If something looks wrong, test without other graphics or post-processing mods.
- When you turn something off, the mod hands the game's own LUTs back. Your save data is never touched.

## Development

The source folders follow the installation layout. `reframework/` holds the Lua script, its modules and the title font, and `natives/` the custom LUT folder. `tests/` contains the behavior suite, and `tools/` the packager and the reference converter that turns a ReShade CUBE into a Wilds LUT payload.

Create a Python environment, install `requirements-dev.txt` and run, from the repository root:

```powershell
python tests/run_tests.py --fixture <Wilds LUT>
python tools/package_mod.py
```

The tests need at least one `.tex.241106027` LUT exported by ReShade LUT Baker; `--fixture` can be repeated. The packager compiles the Lua files with a Lua 5.4 `luac`; [DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how to set it up, how to build previews, how the script runs and the rules the code follows. Builds go to `dist/`. Local research and reference files live in `archive/`. Both folders stay out of Git.

## How it's made

Wilds Rehydrated is developed with the assistance of AI coding tools (Claude and Codex) under my direct supervision.

I direct research into the game's rendering systems, design the features, and guide how they're implemented. I personally review the code, test changes in-game, and decide what makes it into each release. AI assists with research and coding, but the creative vision, technical direction, quality standards, and final decisions remain mine.

A considerable amount of work has gone into understanding how the game works under the hood, troubleshooting issues, and refining the implementation through extensive in-game testing.

## Credits

Built with [REFramework](https://github.com/praydog/REFramework) and its [official documentation](https://refdocs.praydog.com/), on the foundations of [Rise Rehydrated](https://github.com/ISpectre23/Rise-Rehydrated). The title uses Cinzel Decorative, distributed with its [SIL Open Font License](reframework/fonts/WildsRehydrated/OFL.txt).

## License

Wilds Rehydrated is source-available under the [MIT License with the Commons Clause](LICENSE). You can use, modify and share it for free, but you can't sell it, or a product or service whose value comes substantially from it. The title font keeps its own license. The Wilds Rehydrated name and logos aren't covered: you can use them to talk about the mod or link to it, and that's it.
