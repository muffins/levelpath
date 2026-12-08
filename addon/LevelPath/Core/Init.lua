-- Namespace setup. WoW passes (addonName, namespaceTable) to every file listed in the .toc;
-- the test loader does the same, so modules never rely on globals.
local addonName, LP = ...

LP.name = addonName or "LevelPath"
LP.version = "0.5.1"
