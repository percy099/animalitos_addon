-- Mini planner: a small movable window with the next step of the Planner
-- route (how to get there, the instance, its mounts, Go / Done) and the
-- step after it. Same static order as the Planner; no OnUpdate, it
-- refreshes with the rest of the addon (lockouts, marks, roster).
local _, ns = ...
local L = ns.L

local Mini = {}
ns.PlannerMini = Mini

local W = 280
local PAD = 10
local INNER = W - PAD * 2
local MAX_TRAVEL = 4 -- travel lines shown per step (the rest as "+n")

local function db() return ns.Storage.db.ui end

-- What "Ask" says in the group chat, and how many times (asked by the player).
local ASK_MESSAGE = "portal mago de mrd"
local ASK_TIMES = 2
local ASK_COOLDOWN = 3 -- seconds the button stays disabled after a click
local ASK_PING = "assist" -- ping type put on the mage ("Assist")

Mini.undoStack = {} -- jids marked with Done in this session, newest last
local hideSecure -- defined with the travel buttons below; used by create()

-- Drops entries that are no longer marked (unticked in the Planner, reset).
local function pruneUndo()
    local s = Mini.undoStack
    for i = #s, 1, -1 do
        if not ns.Planner:IsManuallyDone(s[i]) then table.remove(s, i) end
    end
end

-- Font strings are reused from a small pool, laid out top to bottom.
local function line(f, font, color)
    f.used = f.used + 1
    local t = f.lines[f.used]
    if not t then
        t = ns.UI.fs(f, font)
        t:SetWordWrap(true)
        f.lines[f.used] = t
    end
    t:SetFontObject(ns.UI.FONTS[font] or ns.UI.FONTS.body)
    local c = color or ns.UI.COLORS.text
    t:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    t:SetWidth(INNER)
    t:ClearAllPoints()
    t:Show()
    return t
end

local function place(f, t, text, gap)
    t:SetText(text)
    t:SetPoint("TOPLEFT", PAD, -(f.y + (gap or 0)))
    f.y = f.y + (gap or 0) + t:GetStringHeight()
end

local function create()
    local C = ns.UI.COLORS
    local a = C.accent
    local f = CreateFrame("Frame", "AnimalitosPlannerMini", UIParent, "BackdropTemplate")
    f:SetSize(W, 120)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    ns.UI.StylePanel(f, C.background, { border = { a[1], a[2], a[3], 0.45 }, noSheen = true })
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then hideSecure() end -- they do not follow the drag
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Mini:Refresh() -- puts the travel buttons back over their lines
        local point, _, relPoint, x, y = self:GetPoint()
        db().miniPoint = { point, relPoint, x, y }
    end)
    local p = db().miniPoint
    if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("RIGHT", -60, 120) end
    f:SetScale(ns.UI:GetScale())

    f.head = ns.UI.fs(f, "caps", C.accent)
    f.head:SetPoint("TOPLEFT", PAD, -9)
    local close = ns.UI.CloseButton(f)
    close:SetPoint("TOPRIGHT", -4, -3)
    close:SetScript("OnClick", function() Mini:SetShown(false) end)
    -- Opens the full Planner; closes the window if it already shows it.
    local function togglePlanner()
        local main = ns.UI.frame
        if main and main:IsShown() and ns.Storage.db.ui.tab == "planner" then
            main:Hide()
        else
            ns.UI:Open("planner")
        end
    end
    -- Planner icon next to the close button (same glyph as the sidebar).
    local planner = CreateFrame("Button", nil, f)
    planner:SetSize(22, 22)
    planner:SetPoint("RIGHT", close, "LEFT", -2, 0)
    local icon = planner:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\AddOns\\AnimalitosPlanner\\Media\\nav-planner")
    icon:SetSize(14, 14)
    icon:SetPoint("CENTER")
    icon:SetVertexColor(1, 1, 1, 0.55)
    planner:SetScript("OnClick", togglePlanner)
    planner:SetScript("OnEnter", function(self)
        icon:SetVertexColor(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["MINI_OPEN_PLANNER"], 1, 1, 1)
        GameTooltip:Show()
    end)
    planner:SetScript("OnLeave", function()
        icon:SetVertexColor(1, 1, 1, 0.55)
        GameTooltip:Hide()
    end)
    -- Click the header to open the full Planner too.
    local open = CreateFrame("Button", nil, f)
    open:SetPoint("TOPLEFT", 0, 0)
    open:SetPoint("TOPRIGHT", planner, "TOPLEFT", -4, 0)
    open:SetHeight(26)
    open:RegisterForDrag("LeftButton")
    open:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
    open:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
    open:SetScript("OnClick", togglePlanner)
    open:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["MINI_TIP"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    open:SetScript("OnLeave", function() GameTooltip:Hide() end)

    f.go = ns.UI.Button(f, "primary")
    ns.UI.SetButtonText(f.go, L["BTN_GO"], 48)
    f.done = ns.UI.Button(f, "secondary")
    ns.UI.SetButtonText(f.done, L["MINI_DONE"], 60)
    -- Undo: unticks the last steps marked with Done here (a stack, so a
    -- few accidental clicks can be undone one by one).
    f.undo = ns.UI.Button(f, "secondary")
    ns.UI.SetButtonText(f.undo, L["MINI_UNDO"], 56)
    f.undo:SetScript("OnClick", function()
        local jid = table.remove(Mini.undoStack)
        if jid then
            ns.Planner:SetManuallyDone(jid, nil, false)
            Mini:Refresh()
            ns.UI:Refresh()
        end
    end)
    f.undo:SetScript("OnEnter", function(self)
        local jid = Mini.undoStack[#Mini.undoStack]
        if not jid then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["MINI_UNDO_TIP"]:format(ns.FarmList:InstanceName(jid)), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.undo:SetScript("OnLeave", function() GameTooltip:Hide() end)


    -- Instance helper: sets the difficulty the mounts drop on.
    f.diff = ns.UI.Button(f, "primary")
    f.diff:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns:On("PLAYER_DIFFICULTY_CHANGED", function()
        if f:IsShown() then ns:Debounce("mini-diff", 0.3, function() Mini:Refresh() end) end
    end)
    f.sep = f:CreateTexture(nil, "ARTWORK")
    f.sep:SetHeight(1)
    f.sep:SetColorTexture(1, 1, 1, 0.08)

    f.lines, f.mountBtns = {}, {}
    f:SetScript("OnHide", function()
        ns.MountPreview:HidePopup()
        if not InCombatLockdown() then hideSecure() end
    end)
    -- "Ask": the group's mage is asked for the portal in the group chat.
    f.ask = ns.UI.Button(f, "secondary")
    f.ask:SetHeight(18)
    ns.UI.SetButtonText(f.ask, L["MINI_ASK"], 40)
    f.ask:SetScript("OnClick", function(self) Mini:AskPortal(self) end)
    f.ask:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["MINI_ASK_TIP"]:format(ASK_MESSAGE), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.ask:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f.ask:Hide()
    -- Secure travel buttons: away during combat, back after it.
    ns:On("PLAYER_REGEN_DISABLED", hideSecure)
    ns:On("PLAYER_REGEN_ENABLED", function()
        if f:IsShown() then Mini:Refresh() end
    end)
    -- A mage joining / leaving changes the travel steps.
    ns:On("GROUP_ROSTER_UPDATE", function()
        if f:IsShown() then ns:Debounce("mini-roster", 0.5, function() Mini:Refresh() end) end
    end)
    return f
end

local function mountButton(f, i)
    local b = f.mountBtns[i]
    if not b then
        b = CreateFrame("Button", nil, f)
        b:SetSize(INNER, 16)
        b.text = ns.UI.fs(b, "small")
        b.text:SetAllPoints()
        b.text:SetWordWrap(false)
        b:SetScript("OnEnter", function(self)
            self.text:SetAlpha(0.75)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(L["MINI_MOUNT_TIP"], 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self)
            self.text:SetAlpha(1)
            GameTooltip:Hide()
        end)
        b:SetScript("OnClick", function(self)
            if self.mountID then ns.MountPreview:TogglePopup(self.mountID, f) end
        end)
        f.mountBtns[i] = b
    end
    b:ClearAllPoints()
    b:Show()
    return b
end

-- Clickable travel lines (teleport, portal, hearthstone, travel toys):
-- casting needs secure buttons. They live on UIParent, not on the mini
-- window, so the window never becomes protected; when combat starts they
-- are hidden and unanchored (still allowed in PLAYER_REGEN_DISABLED) and
-- they come back with the refresh after combat.
local secure = {}
local askSecure -- the secure overlay of the "Ask" button (see placeAsk)
function hideSecure() -- the local declared at the top
    for _, b in ipairs(secure) do
        b:Hide()
        b:ClearAllPoints()
    end
    if askSecure then
        askSecure:Hide()
        askSecure:ClearAllPoints()
    end
end

local function secureButton(i)
    local b = secure[i]
    if not b then
        b = CreateFrame("Button", "AnimalitosPlannerTravel" .. i, UIParent, "SecureActionButtonTemplate")
        b:RegisterForClicks("AnyUp", "AnyDown")
        -- Outlined, so it is clear it can be clicked (the player preferred
        -- a border to a tinted pill with a cursor glyph).
        ns.UI.Clickable(b)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(L["MINI_TRAVEL_TIP"]:format(self.actionName or "?"), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- Say so when a click did not start the cast (instead of nothing).
        b:HookScript("PostClick", function(self, _, down)
            if down then return end
            local name = self.actionName
            C_Timer.After(0.4, function()
                if UnitCastingInfo("player") or UnitChannelInfo("player") then return end
                ns:Print(L["MINI_TRAVEL_FAIL"]:format(name or "?"))
            end)
        end)
        secure[i] = b
    end
    return b
end

-- A secure button over a travel line. Placed by screen position on
-- UIParent (not anchored to the line: a protected button anchored to the
-- window would make the window protected too); moved again after a drag.
local function placeSecure(f, t, action)
    local left, top, right, bottom = t:GetLeft(), t:GetTop(), t:GetRight(), t:GetBottom()
    if not (left and top and right and bottom) then
        -- Not laid out yet (first open): try once more a moment later.
        if not f.secureRetry then
            f.secureRetry = true
            C_Timer.After(0.1, function() Mini:Refresh() end)
        end
        return
    end
    local k = t:GetEffectiveScale() / UIParent:GetEffectiveScale()
    -- Just the text, not the whole line width.
    local width = math.min(t.GetUnboundedStringWidth and t:GetUnboundedStringWidth() or t:GetStringWidth(), right - left)
    f.secureUsed = f.secureUsed + 1
    local b = secureButton(f.secureUsed)
    -- Spells are cast by name ("/cast Portal: Oribos"), like by hand: a
    -- portal clicked by its ID did nothing from The Necrotic Wake.
    local spellName = action.type == "spell"
        and (tonumber(action.spell) and ns.Navigation:SpellName(tonumber(action.spell)) or action.spell)
    if spellName then
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", "/cast " .. spellName)
        b:SetAttribute("spell", nil)
        b:SetAttribute("toy", nil)
        b:SetAttribute("item", nil)
    else
        b:SetAttribute("type", action.type)
        b:SetAttribute("macrotext", nil)
        b:SetAttribute("spell", action.spell)
        b:SetAttribute("toy", action.toy)
        b:SetAttribute("item", action.item)
    end
    b.actionName = spellName or action.name
    b:SetFrameStrata(f:GetFrameStrata())
    b:SetFrameLevel(f:GetFrameLevel() + 20)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * k - 4, top * k + 2)
    b:SetSize(width * k + 10, (top - bottom) * k + 4)
    b:Show()
end
-- Group chat slash command for the current group: instance (LFG), raid or party.
local function groupSlash()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and not IsInGroup(LE_PARTY_CATEGORY_HOME) then return "/i" end
    if IsInRaid() then return "/raid" end
    if IsInGroup() then return "/p" end
    return nil
end

-- "Ask" out of combat: a secure macro over the visible button that says
-- ASK_MESSAGE ASK_TIMES times in the group chat and pings the mage
-- (pinging is protected, only a secure button can do it). The visible
-- button stays underneath for combat, where it only sends the chat.
local function placeAsk(f)
    local left, top, right, bottom = f.ask:GetLeft(), f.ask:GetTop(), f.ask:GetRight(), f.ask:GetBottom()
    local slash = groupSlash()
    if not (left and top and right and bottom and slash) then return end
    if not askSecure then
        askSecure = CreateFrame("Button", "AnimalitosPlannerAsk", UIParent, "SecureActionButtonTemplate")
        askSecure:RegisterForClicks("AnyUp", "AnyDown")
        askSecure:SetAttribute("type", "macro")
        -- Hover and tooltip of the visible button.
        local function forward(script)
            if ExecuteFrameScript then ExecuteFrameScript(f.ask, script) return end
            local h = f.ask:GetScript(script)
            if h then h(f.ask) end
        end
        askSecure:SetScript("OnEnter", function() forward("OnEnter") end)
        askSecure:SetScript("OnLeave", function() forward("OnLeave") end)
        -- A few seconds without a macro, so a double click does not spam.
        askSecure:HookScript("PostClick", function(self, _, down)
            if down or InCombatLockdown() then return end
            self:SetAttribute("type", nil)
            f.ask:Disable()
            C_Timer.After(ASK_COOLDOWN, function()
                f.ask:Enable()
                if not InCombatLockdown() then self:SetAttribute("type", "macro") end
            end)
        end)
    end
    local lines = {}
    for i = 1, ASK_TIMES do lines[i] = slash .. " " .. ASK_MESSAGE end
    local _, unit = ns.Navigation:GroupMage()
    if unit then lines[#lines + 1] = "/ping [@" .. unit .. "] " .. ASK_PING end
    askSecure:SetAttribute("macrotext", table.concat(lines, "\n"))
    if f.ask:IsEnabled() then askSecure:SetAttribute("type", "macro") end
    local k = f.ask:GetEffectiveScale() / UIParent:GetEffectiveScale()
    askSecure:SetFrameStrata(f:GetFrameStrata())
    askSecure:SetFrameLevel(f:GetFrameLevel() + 20)
    askSecure:ClearAllPoints()
    askSecure:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * k, top * k)
    askSecure:SetSize((right - left) * k, (top - bottom) * k)
    askSecure:Show()
end

-- clickable: true for the current step (its first hop is where you are).
local function travelLines(f, travel, color, clickable)
    for i, text in ipairs(travel) do
        if i > MAX_TRAVEL then
            place(f, line(f, "tiny", color), ("   +%d"):format(#travel - MAX_TRAVEL), 1)
            break
        end
        local action = clickable and not InCombatLockdown() and ns.Planner:TravelAction(text)
        local ask = clickable and not f.ask:IsShown() and ns.Planner:IsAskPortal(text)
        local t = line(f, "small", action and ns.UI.COLORS.text or color)
        if ask then t:SetWidth(INNER - f.ask:GetWidth() - 6) end
        place(f, t, ("|T%s:14:14:0:0:64:64:5:59:5:59|t  %s"):format(ns.Planner:TravelIcon(text), text), 2)
        if ask then
            f.ask:ClearAllPoints()
            f.ask:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(f.y - t:GetStringHeight()) + 1)
            f.ask:Show()
        end
        if action then
            -- Placed once the window has its final height (it is anchored
            -- by its middle, so a later resize moves every line).
            f.pendingSecure[#f.pendingSecure + 1] = { t, action }
        end
    end
end

local function runTitle(s)
    return ns.PlannerPanel.StepTitle(s)
end

-- Bosses killed in this run, from ENCOUNTER_END: legacy Normal dungeons
-- have no lockout, so the lockout alone cannot tell. Kept per instance and
-- difficulty; cleared when you leave the instance (a reset run starts with
-- every boss alive).
local run = { mapID = nil, difficulty = nil, kills = {} }
ns:On("ENCOUNTER_END", function(_, encounterID, _, _, _, success)
    if success ~= 1 and success ~= true then return end
    local _, instanceType, difficultyID, _, _, _, _, mapID = GetInstanceInfo()
    if instanceType == "none" then return end
    if run.mapID ~= mapID or run.difficulty ~= difficultyID then
        run.mapID, run.difficulty, run.kills = mapID, difficultyID, {}
    end
    run.kills[encounterID] = true
    if Mini.frame and Mini.frame:IsShown() then ns:Debounce("mini-kill", 0.5, function() Mini:Refresh() end) end
end)
ns:On("PLAYER_ENTERING_WORLD", function()
    if not IsInInstance() then run.mapID, run.difficulty, run.kills = nil, nil, {} end
end)

local function killedNow(src, d)
    local _, _, difficultyID, _, _, _, _, mapID = GetInstanceInfo()
    return src.dungeonEncounterID and run.mapID == mapID and run.difficulty == d
        and difficultyID == d and run.kills[src.dungeonEncounterID] or false
end

-- True when every boss that drops this mount is dead in the current run:
-- killed this run (ENCOUNTER_END), or the lockout of the difficulty you
-- are in says so (a heroic kill keeps the mount "Ready" overall when
-- Normal has no lockout). Only the bosses that drop it on this difficulty
-- count: G.M.O.D. is Mekkatorque's on N/H/M but Jaina's on LFR, so a
-- living Jaina must not keep it "not killed" in Mythic.
local function dropsOn(src, d)
    for _, x in ipairs(src.difficulties or {}) do
        if x == d then return true end
    end
    return false
end
local function killedThisRun(m, d)
    local S = ns.Eligibility.STATES
    local any = false
    for _, src in ipairs(m.sources or { m.source }) do
        if dropsOn(src, d) then
            any = true
            if not killedNow(src, d) and ns.Eligibility:Evaluate(src, d) ~= S.LOCKED_OUT then return false end
        end
    end
    return any
end
-- Difficulty line (and its button) for a step at its entrance or inside.
local DIFF_BLOCKED = { combat = "JOURNAL_COMBAT", leader = "MINI_DIFF_LEADER" }
local function helper(f, e)
    local C = ns.UI.COLORS
    local D = ns.Difficulty
    local want = D:Pick(e)
    if not want then return end
    local inside = D:Inside(e)
    if inside then
        if D:Drops(e, inside) and not D:Best(e, inside) then
            -- Something drops here, but another difficulty drops more.
            place(f, line(f, "small", C.warning), L["MINI_DIFF_PARTIAL"]:format(D:Name(inside), D:Name(want)), 6)
        elseif D:Drops(e, inside) then
            place(f, line(f, "small", C.success), "|A:common-icon-checkmark:12:12|a  " .. L["MINI_DIFF_OK"]:format(D:Name(inside)), 6)
        else
            place(f, line(f, "small", C.warning), L["MINI_DIFF_WRONG"]:format(D:Name(inside), D:Name(want)), 6)
        end
        return
    end
    local reapply = false
    if D:IsSet(want) then
        place(f, line(f, "small", C.success), "|A:common-icon-checkmark:12:12|a  " .. L["MINI_DIFF_SET"]:format(D:Name(want)), 6)
        -- Legacy raids: the game may still put you in 10 Normal (no skull
        -- on the portal); solo or leader can apply it again.
        if not (D:IsLegacy(want) and D:Blocked() == nil) then return end
        reapply = true
    end
    -- Not the leader: no button (it could not be used); say who sets it.
    if not reapply and D:Blocked() == "leader" then
        place(f, line(f, "small", C.text), L["MINI_DIFF_BY_LEADER"]:format(D:Name(want)), 6)
        return
    end
    if not reapply then
        place(f, line(f, "small", C.text), L["MINI_DIFF_NEED"]:format(D:Name(want)), 6)
    end
    if not D:Settable(want) then return end
    local blocked = D:Blocked()
    ns.UI.SetButtonText(f.diff, reapply and L["MINI_DIFF_REAPPLY"]
        or L["MINI_DIFF_BTN"]:format(ns.FarmList:DifficultyName(want)), 90)
    f.diff:ClearAllPoints()
    f.diff:SetPoint("TOPLEFT", PAD, -(f.y + 4))
    f.diff:SetEnabled(blocked == nil)
    f.diff:SetScript("OnClick", function()
        if not D:Set(want) then ns:Print(L[DIFF_BLOCKED[D:Blocked()] or "MINI_DIFF_LEADER"]) end
    end)
    f.diff:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(blocked and L[DIFF_BLOCKED[blocked] or "MINI_DIFF_LEADER"]
            or (reapply and L["MINI_DIFF_REAPPLY_TIP"]) or L["MINI_DIFF_TIP"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.diff:Show()
    f.y = f.y + 4 + 22
end
function Mini:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local C = ns.UI.COLORS
    for _, t in ipairs(f.lines) do t:Hide() end
    for _, b in ipairs(f.mountBtns) do b:Hide() end
    f.ask:Hide()
    f.used = 0
    f.secureUsed = 0
    f.pendingSecure = {}
    if not InCombatLockdown() then hideSecure() end
    f.y = 30

    local entries = ns.FarmList:Build()
    local cur, after, sum = ns.Planner:Upcoming(entries)
    -- Header: progress only (the whole-route time estimate confused the
    -- player here; the Planner shows it with its meaning spelled out).
    f.head:SetText(ns.UI.Upper(L["MINI_NEXT"]) .. ("   |cffffffff%d / %d|r"):format(sum.done, sum.total))

    if not cur then
        place(f, line(f, "small", C.muted),
            ns.Lockouts.loaded and L["PLAN_EMPTY"] or L["NOW_LOCKOUTS_LOADING"], 0)
        f.go:Hide()
        f.done:Hide()
        -- Everything done: Undo stays reachable for the last click.
        pruneUndo()
        f.undo:ClearAllPoints()
        f.undo:SetPoint("TOPLEFT", PAD, -(f.y + 6))
        f.undo:SetShown(#Mini.undoStack > 0)
        if #Mini.undoStack > 0 then f.y = f.y + 30 end

        f.sep:Hide()
        f:SetHeight(f.y + PAD + 4)
        return
    end

    -- Current step: how to get there, the instance, its mounts.
    local s = cur.run
    -- Already inside the instance: the way there is no longer needed.
    local inside = not s.event and s.e and ns.Difficulty:Inside(s.e) ~= nil
    local travel = inside and {} or cur.travel
    travelLines(f, travel, C.dim, true)
    place(f, line(f, "title", C.text), runTitle(s), #travel > 0 and 6 or 0)
    local rows, detail, note = ns.PlannerPanel.Describe(s)
    place(f, line(f, "tiny", C.muted), detail, 2)
    -- At the entrance or inside: the difficulty the mounts drop on, and the
    -- boss in front of each mount.
    local here = not s.event and s.e and (s.e.near == 2 or ns.Difficulty:Inside(s.e) ~= nil)
    local insideDiff = here and ns.Difficulty:Inside(s.e) or nil
    f.diff:Hide()
    if here then helper(f, s.e) end
    -- One clickable line per mount: click shows its 3D model beside the window.
    local seen, n = {}, 0
    for _, r in ipairs(rows) do
        -- Inside, a mount whose boss died this run stays listed (greyed),
        -- also when that kill locked its last difficulty (Normal after Heroic).
        local km = insideDiff and s.e.mounts[r.id]
        local killed = km and killedThisRun(km, insideDiff)
        if (r.state == "ready" or r.state == "peer" or killed) and not seen[r.id] then
            seen[r.id] = true
            n = n + 1
            local b = mountButton(f, n)
            b.mountID = r.id
            local label = r.mount
            local m = here and s.e.mounts[r.id]
            if m then label = ("%s  |cff999999%s|r"):format(r.mount, ns.FarmList:BossName(m.source)) end
            -- Inside: its boss already died in this run (this difficulty's
            -- lockout): greyed out with a check.
            if m and insideDiff and killedThisRun(m, insideDiff) then
                label = ("|cff707070%s  %s|r  |A:common-icon-checkmark:12:12|a"):format(r.mount, ns.FarmList:BossName(m.source))
            end
            b.text:SetText(("|T%s:14:14:0:0|t %s"):format(r.icon, label))
            b:SetPoint("TOPLEFT", PAD, -(f.y + 3))
            f.y = f.y + 3 + 16
        end
    end
    if note ~= "" then place(f, line(f, "tiny", C.dim), note, 2) end

    -- Buttons
    f.y = f.y + 8
    local jid, isRaid = s.jid, s.inst.isRaid
    f.go:ClearAllPoints()
    f.go:SetPoint("TOPLEFT", PAD, -f.y)
    if s.event then
        -- World event boss: no travel, Queue opens the Dungeon Finder.
        local lfgID = s.event.h.lfgDungeonID
        ns.UI.SetButtonText(f.go, L["BTN_QUEUE"], 48)
        f.go:SetEnabled(true)
        f.go:SetScript("OnClick", function()
            if not ns.Holidays:OpenQueue(lfgID) then ns:Print(L["JOURNAL_COMBAT"]) end
        end)
    else
        ns.UI.SetButtonText(f.go, L["BTN_GO"], 48)
        f.go:SetEnabled(s.inst.entrance ~= nil)
        f.go:SetScript("OnClick", function() ns.Navigation:GoToInstance(jid) end)
    end
    f.go:Show()
    f.done:ClearAllPoints()
    f.done:SetPoint("LEFT", f.go, "RIGHT", 6, 0)
    f.done:SetScript("OnClick", function()
        ns.Planner:SetManuallyDone(jid, isRaid, true)
        table.insert(Mini.undoStack, jid)
        Mini:Refresh()
        ns.UI:Refresh()
    end)
    f.done:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["PLAN_TIP_MANUAL"], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.done:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.done:Show()
    pruneUndo()
    f.undo:ClearAllPoints()
    f.undo:SetPoint("LEFT", f.done, "RIGHT", 6, 0)
    f.undo:SetShown(#Mini.undoStack > 0)

    f.y = f.y + 22

    -- The step after it, dimmer.
    if after then
        f.y = f.y + 8
        f.sep:ClearAllPoints()
        f.sep:SetPoint("TOPLEFT", PAD, -f.y)
        f.sep:SetPoint("TOPRIGHT", -PAD, -f.y)
        f.sep:Show()
        f.y = f.y + 6
        place(f, line(f, "caps", C.muted), ns.UI.Upper(L["MINI_AFTER"]), 0)
        travelLines(f, after.travel, C.muted)
        place(f, line(f, "body", C.dim), runTitle(after.run), #after.travel > 0 and 4 or 2)
    else
        f.sep:Hide()
    end
    f:SetHeight(f.y + PAD)
    if f.ask:IsShown() and not InCombatLockdown() then
        local ok, err = pcall(placeAsk, f)
        if not ok and not f.secureError then
            f.secureError = true
            ns:Print("ask button: " .. tostring(err))
        end
    end
    for _, p in ipairs(f.pendingSecure) do
        -- Never let a failure here stop the window from drawing; say why.
        local ok, err = pcall(placeSecure, f, p[1], p[2])
        if not ok and not f.secureError then
            f.secureError = true
            ns:Print("travel button: " .. tostring(err))
        end
    end
end

-- Group chat for the current group: instance (LFG), raid or party.
local function groupChannel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and not IsInGroup(LE_PARTY_CATEGORY_HOME) then
        return "INSTANCE_CHAT"
    end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

--- "Ask" in combat (the secure overlay is hidden then): only the chat,
--- ASK_MESSAGE ASK_TIMES times; the ping needs the secure button. Both go
--- out inside the click (chat sent later, outside a click, can be blocked).
function Mini:AskPortal(button)
    local channel = groupChannel()
    if not channel then
        ns:Print(L["MINI_ASK_NO_GROUP"])
        return
    end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    for _ = 1, ASK_TIMES do send(ASK_MESSAGE, channel) end
    if button then
        button:Disable()
        C_Timer.After(ASK_COOLDOWN, function() button:Enable() end)
    end
end

--- Shows or hides the mini window; remembered across sessions.
function Mini:SetShown(show)
    db().miniShown = show or nil
    if show then
        self.frame = self.frame or create()
        self.frame:Show()
        self:Refresh()
    elseif self.frame then
        self.frame:Hide()
    end
end

function Mini:Toggle()
    self:SetShown(not (self.frame and self.frame:IsShown()))
end

function Mini:Restore()
    if db().miniShown then self:SetShown(true) end
end
