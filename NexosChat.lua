local events = CreateFrame("Frame")
local skins, seen, pending = {}, {}, {}
local whisperMode = "popout"
local defaultOpacity = 55
local hiddenWhispers, combatWhispers = {}, {}
local knownClasses = {}
local timestampFormat = "%H:%M "
local art = "Interface\\AddOns\\NexosChat\\Art\\"
local accent = {0.92, 0.71, 0.46}
local dialog

local function isWhisper(frame)
    return frame.isTemporary and frame.inUse
        and (frame.chatType == "WHISPER" or frame.chatType == "BN_WHISPER")
end

local function makeTexture(frame, layer, sublevel, r, g, b, a)
    local texture = frame:CreateTexture(nil, layer, nil, sublevel)
    texture:SetColorTexture(r, g, b, a)
    return texture
end

local function editorFor(frame)
    return frame.editBox or _G[frame:GetName() .. "EditBox"]
end

local function makeButton(parent, label, width, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 21)
    local fill = makeTexture(button, "BACKGROUND", 0, 0.14, 0.088, 0.08, 0.99)
    fill:SetAllPoints()
    for _, edge in ipairs({"TOP", "BOTTOM", "LEFT", "RIGHT"}) do
        local trim = makeTexture(button, "ARTWORK", 0, 0.82, 0.55, 0.30, 0.96)
        if edge == "TOP" or edge == "BOTTOM" then
            trim:SetPoint(edge .. "LEFT")
            trim:SetPoint(edge .. "RIGHT")
            trim:SetHeight(1)
        else
            trim:SetPoint("TOP" .. edge)
            trim:SetPoint("BOTTOM" .. edge)
            trim:SetWidth(1)
        end
    end
    local highlight = makeTexture(button, "HIGHLIGHT", 0, 0.92, 0.71, 0.46, 0.24)
    highlight:SetAllPoints()
    local text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    text:SetText(label)
    button:SetFontString(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function openImageLink(frame)
    if not dialog then
        dialog = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        dialog:SetSize(370, 116)
        dialog:SetPoint("CENTER")
        dialog:SetFrameStrata("DIALOG")
        dialog:EnableMouse(true)
        dialog:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        dialog:SetBackdropColor(0.10, 0.065, 0.066, 0.99)
        dialog:SetBackdropBorderColor(unpack(accent))
        local title = dialog:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 16, -14)
        title:SetTextColor(unpack(accent))
        title:SetText("Share an image link")
        local input = CreateFrame("EditBox", nil, dialog, "InputBoxTemplate")
        input:SetPoint("TOPLEFT", 19, -37)
        input:SetSize(332, 24)
        input:SetAutoFocus(false)
        input:SetMaxBytes(255)
        dialog.input = input
        local status = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        status:SetPoint("BOTTOMLEFT", 16, 15)
        local insert = function()
            local url = input:GetText():match("^%s*(https?://[^%s|%c]+)%s*$")
            if not url then
                status:SetText("Paste an HTTP or HTTPS link.")
                return
            end
            local target = dialog.target
            if target.isTemporary and (not target.inUse or target.chatTarget ~= dialog.recipient) then
                status:SetText("This conversation has closed.")
                return
            end
            local editor = editorFor(target)
            local activate = ChatFrameUtil and ChatFrameUtil.ActivateChat or ChatEdit_ActivateChat
            if not editor or not activate then
                status:SetText("Chat input is unavailable.")
                return
            end
            local draft = editor:GetText() or ""
            local separator = draft ~= "" and " " or ""
            if #draft + #separator + #url > 255 then
                status:SetText("Chat draft is too long.")
                return
            end
            activate(editor)
            editor:SetText(draft .. separator .. url)
            editor:SetCursorPosition(#draft + #separator + #url)
            dialog:Hide()
            editor:SetFocus()
        end
        makeButton(dialog, "Cancel", 55, function() dialog:Hide() end):SetPoint("BOTTOMRIGHT", -14, 11)
        makeButton(dialog, "Insert link", 74, insert):SetPoint("BOTTOMRIGHT", -75, 11)
        input:SetScript("OnEnterPressed", insert)
        input:SetScript("OnEscapePressed", function() dialog:Hide() end)
        dialog:SetScript("OnHide", function() input:ClearFocus() end)
        dialog.status = status
    end
    dialog.target = frame
    dialog.recipient = frame.chatTarget
    dialog.input:SetText("")
    dialog.status:SetText("")
    dialog:Show()
    dialog.input:SetFocus()
end

local function placeWhisper(frame, x, y)
    local scale = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    local halfWidth = UIParent:GetWidth() * scale / 2
    local halfHeight = UIParent:GetHeight() * scale / 2
    local windowWidth = frame:GetWidth() / 2
    local windowHeight = frame:GetHeight() / 2
    x = math.max(-halfWidth + windowWidth + 8, math.min(halfWidth - windowWidth - 8, x))
    y = math.max(-halfHeight + windowHeight + 30, math.min(halfHeight - windowHeight - 78, y))
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", x, y)
    return x, y
end

local function detach(frame, compact)
    if not FCF_UnDockFrame or not frame.isDocked then return end
    FCF_UnDockFrame(frame)
    if frame.isDocked then return end
    frame:SetClampedToScreen(true)
    if compact then
        local slot = 0
        for other in pairs(skins) do
            if other ~= frame and isWhisper(other) and not other.isDocked and other:IsShown() then
                slot = slot + 1
            end
        end
        local offset = (slot % 5) * 24
        local position = NexosChatDB.whisperPosition
        frame:SetSize(310, 142)
        placeWhisper(frame, (position and position.x or 0) - offset,
            (position and position.y or -75) - offset)
    end
end

local function toggleDock(frame)
    if InCombatLockdown() or not isWhisper(frame) then return end
    if frame.isDocked then
        detach(frame, true)
    elseif FCF_DockFrame and FCFDock_GetChatFrames and GENERAL_CHAT_DOCK then
        FCF_DockFrame(frame, #FCFDock_GetChatFrames(GENERAL_CHAT_DOCK) + 1, true)
    end
end

local function artTexture(frame, layer, sublevel, name)
    local texture = frame:CreateTexture(nil, layer, nil, sublevel)
    texture:SetTexture(art .. name .. ".tga")
    return texture
end

local function applyFrameArt(frame)
    local nativeBackground = frame.Background or _G[frame:GetName() .. "Background"]
    if nativeBackground and nativeBackground.SetTexture then
        nativeBackground:SetTexture(nil)
    end
    local backdrop = artTexture(frame, "BACKGROUND", 2, "Blackridge")
    backdrop:SetPoint("TOPLEFT", -7, 7)
    backdrop:SetPoint("BOTTOMRIGHT", 7, -7)
    for _, side in ipairs({"TOP", "BOTTOM", "LEFT", "RIGHT"}) do
        local rail = artTexture(frame, "ARTWORK", 0, "Bronze")
        if side == "TOP" or side == "BOTTOM" then
            rail:SetPoint("LEFT", backdrop, side .. "LEFT")
            rail:SetPoint("RIGHT", backdrop, side .. "RIGHT")
            rail:SetHeight(5)
            if side == "BOTTOM" then rail:SetTexCoord(0, 1, 1, 0) end
        else
            rail:SetPoint("TOP", backdrop, "TOP" .. side)
            rail:SetPoint("BOTTOM", backdrop, "BOTTOM" .. side)
            rail:SetWidth(5)
            if side == "LEFT" then
                rail:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1)
            else
                rail:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0)
            end
        end
    end
    for _, point in ipairs({"TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT"}) do
        local clasp = artTexture(frame, "OVERLAY", 1, "Clasp")
        local right = point:find("RIGHT") ~= nil
        local bottom = point:find("BOTTOM") ~= nil
        clasp:SetSize(22, 22)
        clasp:SetPoint(point, backdrop, point, right and 2 or -2, bottom and -2 or 2)
        clasp:SetTexCoord(right and 1 or 0, right and 0 or 1,
            bottom and 1 or 0, bottom and 0 or 1)
    end
    local editBox = editorFor(frame)
    local editFill
    if editBox then
        editFill = artTexture(editBox, "BACKGROUND", 2, "Blackridge")
        editFill:SetPoint("TOPLEFT", 3, -3)
        editFill:SetPoint("BOTTOMRIGHT", -3, 3)
    end
    local tab = _G[frame:GetName() .. "Tab"]
    if tab then
        local tabFill = makeTexture(tab, "BACKGROUND", 2, 0.15, 0.09, 0.08, 0.98)
        tabFill:SetPoint("TOPLEFT", 2, -3)
        tabFill:SetPoint("BOTTOMRIGHT", -2, 2)
    end
    return backdrop, editFill
end

local function readCharacter(value)
    if issecretvalue and issecretvalue(value) then return end
    if type(value) == "string" and value ~= "" then return value end
end

local function qualifiedName(name, realm)
    if name:find("-", 1, true) then return name:lower() end
    realm = realm or GetNormalizedRealmName()
    if not realm or realm == "" then return name:lower() end
    return (name .. "-" .. realm:gsub("%s", "")):lower()
end

local function conversationKey(chatType, target)
    local name = readCharacter(target)
    if not name then return end
    if chatType == "WHISPER" then return chatType .. ":" .. qualifiedName(name) end
    if chatType == "BN_WHISPER" then return chatType .. ":" .. name:lower() end
end

local function recordWhisper(event, text, sender, guid)
    local message, name = readCharacter(text), readCharacter(sender)
    if not message or not name then return end
    local battleNet = event == "CHAT_MSG_BN_WHISPER" or event == "CHAT_MSG_BN_WHISPER_INFORM"
    local outgoing = event == "CHAT_MSG_WHISPER_INFORM" or event == "CHAT_MSG_BN_WHISPER_INFORM"
    local key = conversationKey(battleNet and "BN_WHISPER" or "WHISPER", name)
    local class
    if not outgoing and not battleNet and GetPlayerInfoByGUID and readCharacter(guid) then
        class = readCharacter(select(2, GetPlayerInfoByGUID(guid)))
    end
    local timestamp = time()
    -- Let the native chat handler display the live line before adding it to the archive.
    C_Timer.After(0, function()
        local history = NexosChatDB.whisperHistory
        local conversation = history[key]
        if not conversation then
            local count, oldestKey, oldestTime = 0, nil, nil
            for otherKey, other in pairs(history) do
                count = count + 1
                if not oldestTime or other.updated < oldestTime then
                    oldestKey, oldestTime = otherKey, other.updated
                end
            end
            if count >= 50 then history[oldestKey] = nil end
            conversation = {lines = {}}
            history[key] = conversation
        end
        conversation.updated = timestamp
        if class then conversation.class = class end
        local lines = conversation.lines
        lines[#lines + 1] = {text = message, outgoing = outgoing, time = timestamp}
        if #lines > 100 then table.remove(lines, 1) end
        for frame, skin in pairs(skins) do
            if not InCombatLockdown() and skin.toolbar and isWhisper(frame)
                and conversationKey(frame.chatType, frame.chatTarget) == key then
                skin.updateIdentity()
            end
        end
    end)
end

local function plainChatText(text)
    return (text:gsub("|H[^|]*|h(.-)|h", "%1")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("|T.-|t", ""):gsub("|A.-|a", ""))
end

local function restoreWhispers(frame, chatType, target)
    local name = readCharacter(target)
    local history = NexosChatDB.whisperHistory[conversationKey(chatType, name)]
    if not history then return end
    for _, line in ipairs(history.lines) do
        local sender = line.outgoing and "You" or name
        local formatTime = TimeUtil and TimeUtil.BetterDate or date
        local text = formatTime(timestampFormat, line.time) .. sender .. ": " .. plainChatText(line.text)
        frame:AddMessage(text:gsub("|", "||"), 0.79, 0.61, 0.77)
    end
end

local function classForUnit(unit, wanted)
    local name, realm = UnitFullName(unit)
    name, realm = readCharacter(name), readCharacter(realm)
    if name and qualifiedName(name, realm) == wanted then
        return readCharacter(select(2, UnitClass(unit)))
    end
end

local function recipientClass(frame, name)
    if frame.chatType ~= "WHISPER" then return end
    local wanted = qualifiedName(name)
    if knownClasses[wanted] then return knownClasses[wanted] end
    local current = NexosChatDB.whisperHistory[conversationKey("WHISPER", name)]
    if current and current.class then return current.class end
    for _, unit in ipairs({"target", "mouseover", "focus"}) do
        local class = classForUnit(unit, wanted)
        if class then return class end
    end
    local prefix = IsInRaid() and "raid" or "party"
    for index = 1, GetNumGroupMembers() do
        local class = classForUnit(prefix .. index, wanted)
        if class then return class end
    end
    local friend = C_FriendList and C_FriendList.GetFriendInfoByName
    local info = friend and friend(name)
    local localizedClass = info and readCharacter(info.className)
    if localizedClass then
        for class, label in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do
            if label == localizedClass or (LOCALIZED_CLASS_NAMES_FEMALE or {})[class] == localizedClass then
                return class
            end
        end
    end
end

local function classFromChat(frame, wanted)
    if not frame or not frame.GetNumMessages or not frame.GetMessageInfo or not GetPlayerInfoByGUID then return end
    local count = frame:GetNumMessages()
    if (issecretvalue and issecretvalue(count)) or type(count) ~= "number" then return end
    for index = count, math.max(1, count - 199), -1 do
        local _, _, _, _, _, _, _, _, args = frame:GetMessageInfo(index)
        if (not issecretvalue or not issecretvalue(args)) and type(args) == "table"
            and (not canaccesstable or canaccesstable(args)) then
            local name, guid = readCharacter(args[2]), readCharacter(args[12])
            if name and guid and qualifiedName(name) == wanted then
                local class = readCharacter(select(2, GetPlayerInfoByGUID(guid)))
                if class then return class end
            end
        end
    end
end

local function runCharacterAction(frame, action)
    if not isWhisper(frame) or frame.chatType ~= "WHISPER" then return end
    local recipient = readCharacter(frame.chatTarget)
    if not recipient then return end
    local status = skins[frame].status
    if action == "invite" then
        local invite = C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
        if invite then invite(recipient) end
    elseif action == "trade" then
        local name, realm = UnitFullName("target")
        name, realm = readCharacter(name), readCharacter(realm)
        if not name or not UnitIsPlayer("target")
            or qualifiedName(name, realm) ~= qualifiedName(recipient) then
            status:SetText("Target this player to trade.")
        elseif InitiateTrade then
            status:SetText("")
            InitiateTrade("target")
        else
            status:SetText("Use Trade on the target menu.")
        end
    else
        StaticPopup_Show("NEXOSCHAT_IGNORE", recipient, nil, recipient)
    end
end

local function hideChatEditor(frame, keepDraft)
    local editor = editorFor(frame)
    if not editor or (editor.IsForbidden and editor:IsForbidden())
        or (InCombatLockdown() and editor.IsProtected and editor:IsProtected())
        or not editor:IsShown() then return end
    local draft = keepDraft and readCharacter(editor:GetText())
    local deactivate = ChatFrameUtil and ChatFrameUtil.DeactivateChat or ChatEdit_DeactivateChat
    if deactivate then
        deactivate(editor)
    else
        editor:ClearFocus()
    end
    if draft then editor:SetText(draft) end
    editor:Hide()
end

local copyDialog

local function copyChat(frame)
    if not frame or not frame.GetNumMessages or not frame.GetMessageInfo then return end
    local count = frame:GetNumMessages()
    if (issecretvalue and issecretvalue(count)) or type(count) ~= "number" then return end
    local lines = {}
    for index = 1, count do
        local text = frame:GetMessageInfo(index)
        if (not issecretvalue or not issecretvalue(text)) and type(text) == "string" then
            lines[#lines + 1] = plainChatText(text)
        end
    end

    if not copyDialog then
        local panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        panel:SetSize(476, 300)
        panel:SetPoint("CENTER")
        panel:SetFrameStrata("DIALOG")
        panel:EnableMouse(true)
        panel:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        panel:SetBackdropColor(0.10, 0.065, 0.066, 0.99)
        panel:SetBackdropBorderColor(unpack(accent))
        local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 14, -14)
        title:SetText("Copy chat")
        local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("BOTTOMLEFT", 14, 14)
        hint:SetText("Press Ctrl+C or Command+C to copy.")
        local close = makeButton(panel, "X", 24, function() panel:Hide() end)
        close:SetPoint("TOPRIGHT", -8, -8)
        local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -40)
        scroll:SetPoint("BOTTOMRIGHT", -32, 35)
        local input = CreateFrame("EditBox", nil, scroll)
        input:SetSize(426, 225)
        input:SetFontObject(ChatFontNormal or GameFontHighlight)
        input:SetMultiLine(true)
        input:SetAutoFocus(false)
        scroll:SetScrollChild(input)
        input:SetScript("OnEscapePressed", function() panel:Hide() end)
        panel:SetScript("OnHide", function() input:ClearFocus() end)
        panel.input = input
        panel.scroll = scroll
        copyDialog = panel
    end
    copyDialog.input:SetText(#lines > 0 and table.concat(lines, "\n") or "No copyable messages in this window.")
    hideChatEditor(frame, true)
    copyDialog:Show()
    copyDialog.input:SetFocus()
    copyDialog.input:SetCursorPosition(0)
    copyDialog.input:HighlightText()
    copyDialog.scroll:SetVerticalScroll(0)
end

local function addDragHandle(frame, toolbar)
    local handle = makeButton(toolbar, "Drag", 35)
    handle:RegisterForDrag("LeftButton")

    local moving
    local function stopMoving()
        if not moving then return end
        moving = false
        frame:StopMovingOrSizing()
        if frame.isDocked or InCombatLockdown() then return end
        local x, y = frame:GetCenter()
        local uiX, uiY = UIParent:GetCenter()
        if not x or not y or not uiX or not uiY then return end
        local scale = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
        x, y = placeWhisper(frame, x - uiX * scale, y - uiY * scale)
        NexosChatDB.whisperPosition = {x = x, y = y}
    end

    handle:SetScript("OnDragStart", function()
        if frame.isDocked or not isWhisper(frame) or InCombatLockdown() then return end
        frame:SetMovable(true)
        frame:StartMoving()
        moving = true
    end)
    handle:SetScript("OnDragStop", stopMoving)
    handle:SetScript("OnHide", stopMoving)
    return handle
end

local function addWhisperControls(frame, skin)
    local toolbar = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    toolbar:SetHeight(46)
    toolbar:SetFrameLevel(frame:GetFrameLevel() + 8)
    toolbar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    toolbar:SetBackdropColor(0.105, 0.063, 0.060, 0.98)
    toolbar:SetBackdropBorderColor(0.68, 0.45, 0.26)
    skin.toolbar = toolbar
    local icon = toolbar:CreateTexture(nil, "ARTWORK")
    icon:SetSize(15, 15)
    icon:SetPoint("TOPLEFT", 6, -4)
    local title = toolbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("LEFT", icon, "RIGHT", 5, 0)
    title:SetPoint("RIGHT", toolbar, "RIGHT", -8, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    skin.updateIdentity = function()
        local name = readCharacter(frame.chatTarget)
        local class = name and recipientClass(frame, name)
        local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
        local color = class and ((C_ClassColor and C_ClassColor.GetClassColor
            and C_ClassColor.GetClassColor(class)) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
        if coords then
            icon:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
            icon:SetTexCoord(unpack(coords))
        else
            icon:SetTexture("Interface\\ChatFrame\\UI-ChatWhisperIcon")
            icon:SetTexCoord(0, 1, 0, 1)
        end
        if color then title:SetTextColor(color.r, color.g, color.b) else title:SetTextColor(unpack(accent)) end
        title:SetText(name or "Whisper")
    end
    skin.drag = addDragHandle(frame, toolbar)
    skin.invite = makeButton(toolbar, "Invite", 35, function() runCharacterAction(frame, "invite") end)
    skin.trade = makeButton(toolbar, "Trade", 35, function() runCharacterAction(frame, "trade") end)
    skin.ignore = makeButton(toolbar, "Ignore", 36, function() runCharacterAction(frame, "ignore") end)
    skin.link = makeButton(toolbar, "Share URL", 57, function() openImageLink(frame) end)
    skin.copy = makeButton(toolbar, "Copy", 35, function() copyChat(frame) end)
    skin.dock = makeButton(toolbar, "Dock", 48, function() toggleDock(frame) end)
    skin.close = makeButton(toolbar, "X", 19, function()
        if not InCombatLockdown() and isWhisper(frame) and FCF_Close then FCF_Close(frame) end
    end)
    skin.status = toolbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    skin.status:SetPoint("BOTTOMRIGHT", toolbar, "TOPRIGHT", -3, 3)
    skin.status:SetTextColor(unpack(accent))
end

local function layoutWhisperToolbar(frame, skin)
    local whisper = isWhisper(frame)
    skin.toolbar:SetShown(whisper)
    if not whisper then
        skin.status:SetText("")
        return
    end
    skin.updateIdentity()
    local docked = frame.isDocked
    local gap = docked and 30 or 6
    skin.toolbar:ClearAllPoints()
    skin.toolbar:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", -7, gap)
    skin.toolbar:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 7, gap)
    local character = frame.chatType == "WHISPER"
    local visible = {}
    for _, entry in ipairs({
        {skin.drag, not docked}, {skin.invite, character}, {skin.trade, character},
        {skin.ignore, character}, {skin.link, true}, {skin.copy, true},
        {skin.dock, true}, {skin.close, true},
    }) do
        local button, show = entry[1], entry[2]
        button:SetShown(show)
        if show then visible[#visible + 1] = button end
    end
    local previous
    for _, button in ipairs(visible) do
        button:ClearAllPoints()
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 2, 0)
        else
            button:SetPoint("BOTTOMLEFT", skin.toolbar, "BOTTOMLEFT", 4, 2)
        end
        previous = button
    end
    skin.dock:SetText(docked and "Pop out" or "Dock")
end

local function skinFrame(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    local skin = skins[frame]
    if not skin then
        local backdrop, editFill = applyFrameArt(frame)
        skin = {backdrop = backdrop, editFill = editFill}
        skins[frame] = skin
    end
    local opacity = (NexosChatDB.opacity or defaultOpacity) / 100
    skin.backdrop:SetAlpha(opacity)
    if skin.editFill then skin.editFill:SetAlpha(opacity) end
    local whisper = isWhisper(frame)
    if whisper and not skin.dock then addWhisperControls(frame, skin) end
    if skin.toolbar then layoutWhisperToolbar(frame, skin) end
end

local function refresh(frame)
    if not InCombatLockdown() then skinFrame(frame) end
end

local function canToggleVisibility(region)
    return region and (not region.IsForbidden or not region:IsForbidden())
        and (not region.IsProtected or not region:IsProtected())
end

local function hideCombatWhisper(frame)
    if hiddenWhispers[frame] or not isWhisper(frame) or frame.isDocked
        or not canToggleVisibility(frame) or not frame:IsShown() then return end
    local regions = {frame}
    local tab = _G[frame:GetName() .. "Tab"]
    local editor = editorFor(frame)
    for _, region in pairs({tab = tab, editor = editor}) do
        if canToggleVisibility(region) and region:IsShown() then
            regions[#regions + 1] = region
        end
    end
    hiddenWhispers[frame] = regions
    for _, region in ipairs(regions) do region:Hide() end
end

local function findWhisper(chatType, target)
    local key = conversationKey(chatType, target)
    if not key then return end
    for _, name in ipairs(CHAT_FRAMES or {}) do
        local frame = _G[name]
        if frame and isWhisper(frame) and conversationKey(frame.chatType, frame.chatTarget) == key then
            return frame
        end
    end
end

local function restoreCombatWhispers()
    for frame, regions in pairs(hiddenWhispers) do
        hiddenWhispers[frame] = nil
        if isWhisper(frame) and not frame.isDocked then
            for _, region in ipairs(regions) do
                if canToggleVisibility(region) then region:Show() end
            end
        end
    end
    for key, request in pairs(combatWhispers) do
        combatWhispers[key] = nil
        if NexosChatDB.popups then
            local frame = findWhisper(request.chatType, request.target)
            if not frame and FCF_OpenTemporaryWindow then
                frame = FCF_OpenTemporaryWindow(request.chatType, request.target, nil, false)
            end
            if frame then
                pending[frame] = nil
                detach(frame, true)
            end
        end
    end
end

local function firstDock(frame)
    if not frame or not isWhisper(frame) or seen[frame] then return end
    seen[frame] = true
    if not NexosChatDB.popups then return end
    pending[frame] = true
    C_Timer.After(0, function()
        if InCombatLockdown() or not pending[frame] then return end
        pending[frame] = nil
        if NexosChatDB.popups and isWhisper(frame) then detach(frame, true) end
        refresh(frame)
    end)
end

local function refreshAll()
    for _, name in ipairs(CHAT_FRAMES or {}) do refresh(_G[name]) end
end

local function setPopups(enabled)
    local get = C_CVar and C_CVar.GetCVar
    local set = C_CVar and C_CVar.SetCVar
    NexosChatDB.popups = enabled
    if not get or not set then return end
    if enabled then
        local current = get("whisperMode")
        if current and current ~= whisperMode then
            NexosChatDB.previousWhisperMode = current
            set("whisperMode", whisperMode)
        end
    elseif NexosChatDB.previousWhisperMode then
        if get("whisperMode") == whisperMode then
            set("whisperMode", NexosChatDB.previousWhisperMode)
        end
        NexosChatDB.previousWhisperMode = nil
    end
end

local function openCharacterWhisper(name, source)
    local recipient = readCharacter(name)
    local activate = ChatFrameUtil and ChatFrameUtil.ActivateChat or ChatEdit_ActivateChat
    if not recipient or not NexosChatDB.popups or InCombatLockdown()
        or not activate or not FCF_OpenTemporaryWindow or not FCF_UnDockFrame then
        return
    end

    local wanted = qualifiedName(recipient)
    local frame = findWhisper("WHISPER", recipient)
    local class = recipientClass(frame or {chatType = "WHISPER"}, recipient)
        or classFromChat(source, wanted)
    if not class and source ~= DEFAULT_CHAT_FRAME then
        class = classFromChat(DEFAULT_CHAT_FRAME, wanted)
    end
    if class then knownClasses[wanted] = class end

    local active = ChatFrameUtil and ChatFrameUtil.GetActiveWindow or ChatEdit_GetActiveWindow
    local previousEditor = active and active()
    local draft = previousEditor and previousEditor:GetText()
    frame = frame or FCF_OpenTemporaryWindow("WHISPER", recipient, source or DEFAULT_CHAT_FRAME, false)
    local editor = frame and editorFor(frame)
    if not editor then return end

    seen[frame], pending[frame] = true, nil
    detach(frame, true)
    refresh(frame)
    if frame.minimized or not frame:IsShown() then return end
    if previousEditor == editor then return end
    if editor.SetChatType and editor.SetTellTarget then
        editor:SetChatType("WHISPER")
        editor:SetTellTarget(frame.chatTarget or recipient)
    else
        editor:SetAttribute("chatType", "WHISPER")
        editor:SetAttribute("tellTarget", frame.chatTarget or recipient)
        if ChatEdit_UpdateHeader then ChatEdit_UpdateHeader(editor) end
    end
    if draft and (not issecretvalue or not issecretvalue(draft)) and draft ~= "" then
        editor:SetText(draft)
        editor:SetCursorPosition(#draft)
    end
    if not (ChatFrameUtil and ChatFrameUtil.ActivateChat) and previousEditor and ChatEdit_DeactivateChat then
        ChatEdit_DeactivateChat(previousEditor)
    end
    activate(editor)
end

local function initialize()
    NexosChatDB = NexosChatDB or {}
    NexosChatDB.whisperHistory = NexosChatDB.whisperHistory or {}
    if Settings and Settings.GetSetting and Settings.GetSetting("showTimestamps") and Settings.SetValue then
        Settings.SetValue("showTimestamps", timestampFormat)
    else
        local set = C_CVar and C_CVar.SetCVar or SetCVar
        if set then set("showTimestamps", timestampFormat) end
    end
    setPopups(NexosChatDB.popups ~= false)
    StaticPopupDialogs.NEXOSCHAT_IGNORE = {
        text = "Ignore %s?",
        button1 = YES,
        button2 = CANCEL,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        OnAccept = function(_, recipient)
            local ignore = C_FriendList and C_FriendList.AddIgnore or AddIgnore
            if ignore then ignore(recipient) end
        end,
    }
    local function hook(name, callback)
        if type(_G[name]) == "function" then hooksecurefunc(name, callback) end
    end
    if ChatFrameUtil and type(ChatFrameUtil.SendTell) == "function" then
        hooksecurefunc(ChatFrameUtil, "SendTell", openCharacterWhisper)
    end
    hook("ChatFrame_SendTell", openCharacterWhisper)
    hook("FCF_DockFrame", function(frame)
        refresh(frame)
        firstDock(frame)
    end)
    hook("FCF_UnDockFrame", refresh)
    hook("FCF_Close", function(frame)
        if not frame then return end
        if frame.isTemporary and not frame.inUse then hideChatEditor(frame, false) end
        seen[frame], pending[frame], hiddenWhispers[frame] = nil, nil, nil
        refresh(frame)
    end)
    hook("FCF_SetTemporaryWindowType", function(frame, chatType, target)
        if not frame or seen[frame] then return end
        restoreWhispers(frame, chatType, target)
        C_Timer.After(0, function()
            refresh(frame)
            if frame.isDocked then firstDock(frame) end
        end)
    end)
    refreshAll()
    SLASH_NEXOSCHAT1 = "/nchat"
    SlashCmdList.NEXOSCHAT = function(message)
        local command, argument = message:match("^%s*(%S*)%s*(.-)%s*$")
        if command == "image" or command == "copy" then
            local frame = FCFDock_GetSelectedWindow and GENERAL_CHAT_DOCK
                and FCFDock_GetSelectedWindow(GENERAL_CHAT_DOCK)
            local selected = frame or DEFAULT_CHAT_FRAME
            if command == "copy" then copyChat(selected) else openImageLink(selected) end
        elseif command == "opacity" then
            local opacity = argument == "reset" and defaultOpacity or tonumber(argument)
            if not opacity or opacity ~= opacity or opacity < 0 or opacity > 100 then
                DEFAULT_CHAT_FRAME:AddMessage("Nexos Chat: use /nchat opacity 0-100 or /nchat opacity reset.")
                return
            end
            NexosChatDB.opacity = math.floor(opacity + 0.5)
            refreshAll()
            DEFAULT_CHAT_FRAME:AddMessage("Nexos Chat: background opacity " .. NexosChatDB.opacity .. "%.")
        elseif command == "popups" then
            setPopups(not NexosChatDB.popups)
            DEFAULT_CHAT_FRAME:AddMessage("Nexos Chat: automatic whisper popups "
                .. (NexosChatDB.popups and "on." or "off."))
        else
            DEFAULT_CHAT_FRAME:AddMessage("Nexos Chat: /nchat opacity 0-100 to set the background, /nchat copy to copy chat, /nchat image for a hosted image URL, /nchat popups to toggle automatic whisper popups.")
        end
    end
end

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
events:RegisterEvent("CHAT_MSG_BN_WHISPER")
events:RegisterEvent("CHAT_MSG_BN_WHISPER_INFORM")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        initialize()
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        for _, name in ipairs(CHAT_FRAMES or {}) do
            local frame = _G[name]
            if frame then hideCombatWhisper(frame) end
        end
        return
    end
    if event == "PLAYER_TARGET_CHANGED" or event == "UPDATE_MOUSEOVER_UNIT" or event == "GROUP_ROSTER_UPDATE" then
        if not InCombatLockdown() then
            for frame, skin in pairs(skins) do
                if skin.updateIdentity and isWhisper(frame) then skin.updateIdentity() end
            end
        end
        return
    end
    if event ~= "PLAYER_REGEN_ENABLED" then
        if NexosChatDB and NexosChatDB.whisperHistory then
            local message, sender = ...
            recordWhisper(event, message, sender, select(12, ...))
            if InCombatLockdown() and NexosChatDB.popups then
                local chatType = event == "CHAT_MSG_WHISPER" and "WHISPER"
                    or event == "CHAT_MSG_BN_WHISPER" and "BN_WHISPER"
                local target = chatType and readCharacter(sender)
                if target then
                    combatWhispers[conversationKey(chatType, target)] = {chatType = chatType, target = target}
                end
            end
        end
        return
    end
    restoreCombatWhispers()
    for frame in pairs(pending) do
        pending[frame] = nil
        if NexosChatDB.popups and isWhisper(frame) then detach(frame, true) end
    end
    refreshAll()
end)
