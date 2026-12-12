CUSTOM LUTS FOR WILDS REHYDRATED

Create a compatible .tex.241106027 LUT, for example by exporting Monster
Hunter Wilds in ReShade LUT Baker:
https://github.com/ISpectre23/ReShade-LUT-Baker

Step-by-step guide, including the game settings to grade with:
https://github.com/ISpectre23/ReShade-LUT-Baker/blob/main/docs/MONSTER_HUNTER_WILDS.md

Grade over Neutral: in LUT Manager, turn on LUT replacement and select
Neutral as the Replacement LUT.

Copy the file to this folder. Subfolders are supported.
Make sure Enable Loose File Loader is on in REFramework > LooseFileLoader.
Turn on LUT replacement, then choose Custom - <filename> globally or for an
individual game LUT.

Custom LUT library > Refresh custom LUTs discovers added or removed files.
Restart Wilds after replacing a file that has already been loaded: refresh
does not clear the engine's texture cache. A new filename can be discovered
during the current session.

PNG, CUBE and incompatible TEX formats are not loaded directly. The mod
validates requested files before native loading and uses Neutral with a
warning if a file is unavailable or incompatible. Unused files are not read.

Turn off the original ReShade color techniques when using their baked LUT
in the game, so the grading is applied once.
