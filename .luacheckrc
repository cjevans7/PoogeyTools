-- luacheck config for Poogey Tools (WoW addon, Lua 5.1).
-- Run from the addon folder:  luacheck .
--
-- Any global not listed here is reported. That catches typos and accidental
-- globals. When code starts using a new Blizzard API, check it really exists
-- on this client, then add it to read_globals below.

std = "lua51"
max_line_length = false
exclude_files = { ".claude/**", ".git/**" }

-- Globals the addon is allowed to create or change.
globals = {
    "PoogeyToolsDB",
    "SLASH_POOGEYTOOLS1", "SLASH_POOGEYTOOLS2", "SLASH_POOGEYTOOLS3",
    "SLASH_POOGEYTOOLSTRADE1",
    "SlashCmdList",
    "StaticPopupDialogs",
    "UISpecialFrames",
    -- Key Bindings screen names for Bindings.xml
    "BINDING_HEADER_POOGEYTOOLS", "BINDING_NAME_POOGEYTOOLS_BRB", "BINDING_NAME_POOGEYTOOLS_CHATSMIN", "BINDING_NAME_POOGEYTOOLS_THANKS",
}

-- WoW API, frames and constants the addon reads.
read_globals = {
    -- Lua extensions in the WoW client
    "date", "time", "wipe", "strtrim", "geterrorhandler", "hooksecurefunc",
    "issecretvalue",   -- newer engines only; always existence-checked
    -- Errors.lua: the error handler and !BugGrabber (BugSack), all existence-checked
    "seterrorhandler", "debugstack", "BugGrabber", "EventRegistry",
    "GetTradeSkillListLink",   -- may not exist here; only called via api.TradeSkillListLink, existence-checked
    -- Recipe links: may not all exist here; only called via api.EnchantRecipeLinks, existence-checked
    "GetCraftRecipeLink", "GetCraftItemLink", "GetTradeSkillRecipeLink", "GetSpellLink",
    -- Recipe effect text (recipe search): only called via api.EnchantRecipeEffects, existence-checked
    "GetCraftDescription", "GetTradeSkillDescription",
    -- UIParent.lua's window layout (MoveFrames.lua): type-checked before use
    "UpdateUIPanelPositions",
    -- Region and ruleset for armory links: only via api.Region / api.Ruleset, existence-checked
    "IsInInstance", "ERR_DECLINE_GROUP_S",   -- existence-checked (Compat.lua, AutoInvite.lua)
    "GetCurrentRegion", "GetCVar", "SetCVar", "C_CVar", "C_GameRules", "Enum",
    -- Heading fonts (Skin.lua): existence-checked
    "CreateFont",
    -- Profession skill (Recipes view): classic APIs, only called via api.ProfessionRank, existence-checked
    "GetCraftDisplaySkillLine", "GetTradeSkillLine", "GetNumSkillLines", "GetSkillLineInfo",
    "GetProfessions", "GetProfessionInfo", "C_SpellBook",   -- only via api.ProfessionSkills and api.KnowsRecipe, existence-checked

    -- C_ namespaces
    "C_AddOns", "C_ChatInfo", "C_Container", "C_Item", "C_PartyInfo",
    "C_Reputation", "C_Spell", "C_Timer", "C_TradeSkillUI",
    "C_TooltipInfo",   -- newer engines only; existence-checked in Compat.lua (api.LinkEffectText)

    -- Functions
    "C_DamageMeter", "UnitHealthPercent", "CurveConstants",   -- the game's own meter and boss health: only via api.Meter* / api.SetHealthPercent, existence-checked
    "C_DeathRecap", "UnitIsFeignDeath",   -- only via api.DeathRecap / api.IsFeigning, existence-checked
    "AbbreviateNumbers", "CreateAbbreviateConfig",   -- RaidFight.lua, existence-checked and tested before use
    "GetNumSavedInstances", "GetSavedInstanceInfo", "RequestRaidInfo", "GetInstanceInfo",   -- lockouts (Cooldowns.lua), existence-checked
    "C_UnitAuras", "C_Secrets", "GetWeaponEnchantInfo",   -- your own buffs: only via api.PlayerBuff / api.WeaponEnchantLeft, existence-checked
    "Ambiguate", "ChatFrame_AddMessageEventFilter", "ChatFrame_OpenChat",
    "ChatFrame_SendTell", "ChatFrameUtil", "ChatEdit_InsertLink", "CollapseFactionHeader", "CreateFrame",
    "ExpandFactionHeader", "GetAddOnMetadata", "GetBuildInfo", "GetFactionInfo",
    "GetBindingKey", "GetBindingText",
    -- Key bindings (Keybinds.lua, existence-checked in Compat.lua)
    "GetBindingAction", "GetNumBindings", "GetBinding", "SetBinding", "SaveBindings",
    "LoadBindings", "GetCurrentBindingSet", "InCombatLockdown", "SettingsPanel", "KeyBindingFrame",
    "GetChannelList", "GetChannelName", "GetCraftInfo", "GetNumCrafts", "GetRealZoneText", "GetZoneText",
    "IsShiftKeyDown", "IsMouseButtonDown", "IsTradeSkillLinked", "MAX_WOW_CHAT_CHANNELS",
    -- Groups and raid markers (all existence-checked in Compat.lua)
    "IsControlKeyDown", "IsAltKeyDown", "IsInGroup", "GetNumGroupMembers", "GetNumPartyMembers",
    "GetNumRaidMembers", "GetRaidTargetIndex",
    "C_FriendList", "IsInRaid", "IsInGuild", "GetNumGuildMembers", "GetGuildRosterInfo", "C_GuildInfo",   -- guild roster (vanilla API; C_GuildInfo existence-checked)
    "UnitIsGroupLeader", "UnitIsGroupAssistant", "IsRaidLeader", "IsRaidOfficer",
    "SetRaidSubgroup", "SwapRaidSubgroup",   -- raid groups (vanilla API; existence-checked, see RaidGroups.lua)
    "IsPartyLeader", "UnitInParty", "UnitInRaid", "DeclineGroup", "StaticPopup_Hide",
    "GetNextPendingInviteConfirmation", "GetInviteConfirmationInfo",
    -- Recipe reagents and the trade window (existence-checked)
    "GetCraftNumReagents", "GetCraftReagentInfo", "GetCraftReagentItemLink",
    "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "GetTradeSkillReagentItemLink",
    "GetTradeTargetItemInfo", "GetTradeTargetItemLink", "GetTradePlayerItemInfo", "GetTradePlayerItemLink",
    "GetItemInfo",
    -- The Leveling arrow (existence-checked in Compat.lua)
    "UnitPosition", "GetPlayerFacing", "C_Map",
    "TradeFrame", "TRADE_ENCHANT_SLOT",
    -- Opening a trade from a row click (existence-checked in Compat.lua)
    "InitiateTrade", "CheckInteractDistance", "UnitIsPlayer", "UnitIsAFK", "UnitIsDND", "GetGameTime",
    -- Enchant popup: secure click-to-cast buttons (existence-checked)
    "InCombatLockdown", "GetItemInfoInstant", "GetCVarBool",
    "DoCraft", "DoTradeSkill", "ClickTargetTradeButton", "SpellIsTargeting", "AcceptTrade", "UnitCastingInfo", "StaticPopup_Visible",
    "ReplaceTradeEnchant", "ReplaceEnchant", "ReplaceTradeskillEnchant", "StaticPopup_FindVisible",
    "GetItemCooldown", "GetItemCount", "GetMoney", "GetNormalizedRealmName",
    "GetNumFactions", "GetNumTradeSkills", "GetPlayerInfoByGUID", "GetRealmName",
    "GetSpellCooldown", "GetSpellInfo", "GetTime", "GetCursorPosition", "GetTradeSkillCooldown",
    "GetTradeSkillInfo", "InterfaceOptions_AddCategory",
    "InterfaceOptionsFrame_OpenToCategory", "InviteUnit", "PlaySound", "Sound_ToggleSound", "ActionStatus", "SetItemRef",
    "RaidNotice_AddMessage", "RegisterAddonMessagePrefix", "SendAddonMessage",
    "SendChatMessage", "StaticPopup_Show", "UnitClass", "UnitFactionGroup",
    "UnitFullName", "UnitGUID", "UnitLevel", "UnitName", "UnitExists", "UnitIsUnit", "UnitIsConnected", "GetRaidRosterInfo", "UNKNOWNOBJECT",
    -- Bags, loot, equipment sets (Disenchant.lua, existence-checked in Compat.lua)
    -- Carrot on a Stick (Carrot.lua): only via api.Riding / EquipItem / TakeOff / HandsBusy / DeadOrGhost, existence-checked
    "IsMounted", "UnitOnTaxi", "UnitIsDeadOrGhost", "CursorHasItem", "ClearCursor", "PickupInventoryItem", "PickupContainerItem",
    "C_EquipmentSet", "GetContainerNumSlots", "GetContainerItemLink", "GetContainerItemInfo",
    "GetContainerItemEquipmentSetInfo", "IsPlayerSpell", "IsSpellKnown", "UnitChannelInfo",
    "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo", "GetLootSourceInfo",
    "GetContainerNumFreeSlots", "ContainerIDToInventoryID", "GetInventoryItemID", "ItemLocation", "GetNumBankSlots", "BANK_CONTAINER", "NUM_BAG_SLOTS", "NUM_BANKBAGSLOTS",
    "HandleModifiedItemClick", "ITEM_QUALITY_COLORS",
    "UninviteUnit", "LeaveParty", "CLASS_ICON_TCOORDS", "LOCALIZED_CLASS_NAMES_MALE",

    -- Frames, mixins and tables
    "BackdropTemplateMixin", "ChatFontNormal", "ChatTypeInfo", "DEFAULT_CHAT_FRAME",
    "FACTION_BAR_COLORS", "GameTooltip", "RAID_CLASS_COLORS", "RaidWarningFrame",
    "ReputationFrame", "Settings", "SOUNDKIT", "UIParent",

    -- Localized strings
    "ACCEPT", "DECLINE", "DELETE", "NO", "YES",
    "ERR_CHAT_PLAYER_NOT_FOUND_S", "RANDOM_ROLL_RESULT", "ERR_TRADE_COMPLETE",
}

-- PoogeyRaid/: the raid-only addon (its own saved variables and slash
-- command). Its Crew.lua is copied in from the root by the release.
files["PoogeyRaid/**"] = {
    globals = { "PoogeyRaidDB", "SLASH_POOGEYRAID1" },
    read_globals = { "IsAddOnLoaded" },
}
