-- Sounds: plays an audio clip on game events. Rule for now: a mount drops
-- from a boss -> faraon.mp3. More conditions (only a mount the account is
-- missing, only some instances...) will be added as rules here.
local _, ns = ...

local Sounds = {}
ns.Sounds = Sounds

local MEDIA = "Interface\\AddOns\\AnimalitosPlanner\\Media\\Sounds\\"
-- "Master": still heard with the game's sound effects turned off.
local CHANNEL = "Master"

Sounds.MOUNT_DROP = MEDIA .. "faraon.mp3"

local BOSS_WINDOW = 600 -- seconds after a boss kill in which its loot counts
local REPEAT = 60       -- the same mount item sounds once in this time

--- Plays a clip; says so in the chat when the file cannot be played
--- (a file added while the game was open needs a full client restart).
function Sounds:Play(path)
    local ok = PlaySoundFile(path, CHANNEL)
    if not ok then ns:Print("could not play " .. path .. " (restart the game if the file is new)") end
    return ok
end

local lastBossKill -- GetTime() of the last boss killed (ENCOUNTER_END success)
local played = {}  -- itemID -> GetTime() it last sounded

-- The mount an item link teaches, or nil.
local function mountFromLink(link)
    if type(link) ~= "string" then return nil end
    local itemID = tonumber(link:match("item:(%d+)"))
    if not itemID then return nil end
    local mountID = C_MountJournal and C_MountJournal.GetMountFromItem and C_MountJournal.GetMountFromItem(itemID)
    if mountID and mountID > 0 then return mountID, itemID end
    return nil
end

-- Plays once per mount item (several events report the same drop).
local function mountDropped(link, fromBoss)
    local mountID, itemID = mountFromLink(link)
    if not mountID then return end
    if not fromBoss and not (lastBossKill and GetTime() - lastBossKill <= BOSS_WINDOW) then return end
    local now = GetTime()
    if played[itemID] and now - played[itemID] < REPEAT then return end
    played[itemID] = now
    Sounds:Play(Sounds.MOUNT_DROP)
end

-- ENCOUNTER_END(encounterID, name, difficultyID, groupSize, success).
ns:On("ENCOUNTER_END", function(_, _, _, _, _, success)
    if success == 1 then lastBossKill = GetTime() end
end)

-- Loot window of a corpse or chest (legacy raids; also with auto loot).
ns:On("LOOT_READY", function()
    for slot = 1, (GetNumLootItems() or 0) do
        mountDropped(GetLootSlotLink(slot), false)
    end
end)

-- Personal loot from an encounter, for anyone in the group.
-- ENCOUNTER_LOOT_RECEIVED(encounterID, itemID, itemLink, quantity, playerName, className).
ns:On("ENCOUNTER_LOOT_RECEIVED", function(_, _, _, itemLink)
    mountDropped(itemLink, true)
end)

-- "X receives loot: [mount]" in the chat (someone else looted it). In
-- pcall: chat text can be restricted inside instances.
ns:On("CHAT_MSG_LOOT", function(_, text)
    pcall(function() mountDropped(text, false) end)
end)
