local ADDON, FLM = ...

local window
local rows = {}
local professionTabs = {}
local sortDescending = true
local progressionOnly = false
local vendorValueOnly = false
local ROW_HEIGHT = 32
local PROFESSION_ICONS = {
    {"travail du cuir", "ui_profession_leatherworking"},
    {"forge", "ui_profession_blacksmithing"},
    {"ingénierie", "ui_profession_engineering"}, {"ingenierie", "ui_profession_engineering"},
    {"couture", "ui_profession_tailoring"},
    {"alchimie", "ui_profession_alchemy"},
    {"enchantement", "ui_profession_enchanting"},
    {"herboristerie", "ui_profession_herbalism"}, {"herborisme", "ui_profession_herbalism"},
    {"minage", "ui_profession_mining"},
    {"dépeçage", "ui_profession_skinning"}, {"depecage", "ui_profession_skinning"},
    {"joaillerie", "ui_profession_jewelcrafting"},
    {"calligraphie", "ui_profession_inscription"}, {"inscription", "ui_profession_inscription"},
    {"cuisine", "ui_profession_cooking"},
    {"pêche", "ui_profession_fishing"}, {"peche", "ui_profession_fishing"},
}
local function GetProfessionIcon(name)
    -- Utiliser en priorité l'icône retournée par l'API du client pour le métier appris.
    if GetProfessions and GetProfessionInfo then
        local professionIndices = { GetProfessions() }
        for _, index in ipairs(professionIndices) do
            if index then
                local professionName, icon = GetProfessionInfo(index)
                if professionName and icon then
                    local current = string.lower(tostring(name or ""))
                    local learned = string.lower(tostring(professionName))
                    if current == learned or string.find(current, learned, 1, true)
                        or string.find(learned, current, 1, true) then
                        return icon
                    end
                end
            end
        end
    end

    -- Fallback sur les textures UI Profession natives de WoW.
    local lower = string.lower(tostring(name or ""))
    for _, entry in ipairs(PROFESSION_ICONS) do
        if string.find(lower, entry[1], 1, true) then
            return "Interface\\\\Icons\\\\" .. entry[2]
        end
    end
    return "Interface\\\\Icons\\\\INV_Misc_QuestionMark"
end

local function MakeFont(parent, size, text, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    fs:SetFont("Fonts\\FRIZQT__.TTF", size or 12, "")
    fs:SetText(text or "")
    return fs
end

local function MakeButton(parent, label, width, callback)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 25)
    button:SetText(label)
    button:SetScript("OnClick", callback)
    local function StateTexture(r, g, b, a)
        local texture = button:CreateTexture(nil, "BACKGROUND")
        texture:SetAllPoints(button)
        texture:SetColorTexture(r, g, b, a or 1)
        return texture
    end
    button:SetNormalTexture(StateTexture(0.20, 0.12, 0.055, 1))
    button:SetHighlightTexture(StateTexture(0.48, 0.31, 0.10, 0.65))
    button:SetPushedTexture(StateTexture(0.12, 0.07, 0.03, 1))
    local font = button:GetFontString()
    if font then
        font:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
        font:SetTextColor(1, 0.84, 0.48)
    end
    return button
end

local function StyleEditBox(editBox)
    editBox:SetTextColor(0.95, 0.86, 0.68)
    editBox:SetTextInsets(7, 7, 0, 0)
    if editBox.SetBackdrop then
        editBox:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = false, edgeSize = 8,
            insets = {left = 2, right = 2, top = 2, bottom = 2},
        })
        editBox:SetBackdropColor(0.08, 0.045, 0.02, 1)
        editBox:SetBackdropBorderColor(0.62, 0.42, 0.14, 1)
    end
end

local function MakeColumn(parent, text, width, justify)
    local fs = MakeFont(parent, 11, text, "GameFontNormal")
    fs:SetWidth(width)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function OpenRecipe(recipeID)
    if not recipeID then return end
    if C_TradeSkillUI then
        if C_TradeSkillUI.OpenRecipe then
            C_TradeSkillUI.OpenRecipe(recipeID)
            return
        elseif C_TradeSkillUI.SelectRecipe then
            C_TradeSkillUI.SelectRecipe(recipeID)
            return
        end
    end
    FLM:Print("Sélection directe indisponible sur ce client. Ouvre le métier concerné et réessaie.")
end

local function MakeWindowMovable(frame)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetScript("OnMouseDown", function(self)
        self:SetToplevel(true)
        self:Raise()
    end)
    frame:SetScript("OnShow", function(self)
        self:SetToplevel(true)
        self:Raise()
    end)

    -- Zone de déplacement dédiée à la barre de titre, sans recouvrir le bouton Fermer.
    local dragBar = CreateFrame("Frame", nil, frame)
    dragBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -2)
    dragBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -38, -2)
    dragBar:SetHeight(24)
    dragBar:SetFrameLevel(frame:GetFrameLevel() + 5)
    dragBar:EnableMouse(true)
    dragBar:RegisterForDrag("LeftButton")
    dragBar:SetScript("OnMouseDown", function()
        frame:SetToplevel(true)
        frame:Raise()
    end)
    dragBar:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    dragBar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
    end)
    frame.dragBar = dragBar
end

local detailWindow
local historyWindow

local function ShowPriceHistory(itemID, itemName, days)
    itemID = tonumber(itemID)
    if not itemID then return end
    days = tonumber(days) or 90

    if not historyWindow then
        historyWindow = CreateFrame("Frame", "FCVPriceHistoryFrame", UIParent, "BasicFrameTemplateWithInset")
        historyWindow:SetSize(540, 350)
        historyWindow:SetPoint("CENTER")
        MakeWindowMovable(historyWindow)
        historyWindow.title = MakeFont(historyWindow, 13, "Historique du prix HDV")
        historyWindow.title:SetPoint("TOP", 0, -8)
        historyWindow.title:SetTextColor(1, 0.78, 0.22)
        historyWindow.subtitle = MakeFont(historyWindow, 10, "")
        historyWindow.subtitle:SetPoint("TOPLEFT", 18, -34)
        historyWindow.subtitle:SetWidth(300)
        historyWindow.canvas = CreateFrame("Frame", nil, historyWindow)
        historyWindow.canvas:SetPoint("TOPLEFT", 42, -76)
        historyWindow.canvas:SetSize(460, 205)
        historyWindow.canvas.lines = {}
        historyWindow.info = MakeFont(historyWindow, 10, "")
        historyWindow.info:SetPoint("BOTTOMLEFT", 18, 18)
        historyWindow.info:SetWidth(500)
        historyWindow.periodButtons = {}
        for _, period in ipairs({1, 7, 30, 90}) do
            local selectedDays = period
            local label = period == 1 and "24 h" or (period .. " j")
            local button = MakeButton(historyWindow, label, 44, function()
                ShowPriceHistory(historyWindow.itemID, historyWindow.itemName, selectedDays)
            end)
            historyWindow.periodButtons[period] = button
        end
        historyWindow.periodButtons[90]:SetPoint("TOPRIGHT", historyWindow, "TOPRIGHT", -18, -34)
        historyWindow.periodButtons[30]:SetPoint("RIGHT", historyWindow.periodButtons[90], "LEFT", -5, 0)
        historyWindow.periodButtons[7]:SetPoint("RIGHT", historyWindow.periodButtons[30], "LEFT", -5, 0)
        historyWindow.periodButtons[1]:SetPoint("RIGHT", historyWindow.periodButtons[7], "LEFT", -5, 0)
    end

    historyWindow.itemID = itemID
    historyWindow.itemName = itemName or ("Objet " .. itemID)
    historyWindow.title:SetText("Historique : " .. historyWindow.itemName)
    local history = FLM.DB and FLM.DB.priceHistory and FLM.DB.priceHistory[itemID] or {}
    local cutoff = time() - days * 86400
    local points = {}
    for _, point in ipairs(history) do
        if tonumber(point.time) and point.time >= cutoff and tonumber(point.price) and point.price > 0 then
            points[#points + 1] = point
        end
    end

    for _, texture in ipairs(historyWindow.canvas.lines) do texture:Hide() end
    historyWindow.canvas.lines = {}
    local canvas = historyWindow.canvas
    local width, height = 460, 205
    local minPrice, maxPrice
    for _, point in ipairs(points) do
        local price = tonumber(point.price)
        minPrice = not minPrice and price or math.min(minPrice, price)
        maxPrice = not maxPrice and price or math.max(maxPrice, price)
    end
    historyWindow.subtitle:SetText(string.format("%s • %d relevé(s) • prix unitaire",
        days == 1 and "Dernières 24 heures" or (days .. " derniers jours"), #points))

    local axisX = canvas:CreateTexture(nil, "ARTWORK")
    axisX:SetColorTexture(0.65, 0.55, 0.38, 0.9)
    axisX:SetPoint("BOTTOMLEFT", 0, 20)
    axisX:SetSize(width, 1)
    local axisY = canvas:CreateTexture(nil, "ARTWORK")
    axisY:SetColorTexture(0.65, 0.55, 0.38, 0.9)
    axisY:SetPoint("BOTTOMLEFT", 0, 20)
    axisY:SetSize(1, height - 20)
    canvas.lines[#canvas.lines + 1] = axisX
    canvas.lines[#canvas.lines + 1] = axisY

    if #points == 0 then
        historyWindow.info:SetText("Aucun historique pour cette période. Les relevés commenceront aux prochains scans HDV.")
    else
        local range = math.max(1, maxPrice - minPrice)
        local plotHeight = height - 38
        local previousX, previousY
        for index, point in ipairs(points) do
            local x = 8 + ((#points == 1) and 0 or ((index - 1) / (#points - 1)) * (width - 16))
            local y = 20 + ((tonumber(point.price) - minPrice) / range) * plotHeight
            if previousX then
                local dx, dy = x - previousX, y - previousY
                local segment = canvas:CreateTexture(nil, "ARTWORK")
                segment:SetColorTexture(0.25, 0.82, 0.95, 1)
                segment:SetSize(math.sqrt(dx * dx + dy * dy), 2)
                segment:SetPoint("CENTER", canvas, "BOTTOMLEFT", (x + previousX) / 2, (y + previousY) / 2)
                segment:SetRotation(math.atan2(dy, dx))
                canvas.lines[#canvas.lines + 1] = segment
            end
            local dot = canvas:CreateTexture(nil, "OVERLAY")
            dot:SetColorTexture(1, 0.78, 0.22, 1)
            dot:SetSize(5, 5)
            dot:SetPoint("CENTER", canvas, "BOTTOMLEFT", x, y)
            canvas.lines[#canvas.lines + 1] = dot
            previousX, previousY = x, y
        end
        historyWindow.info:SetText("Min : " .. FLM:FormatMoneyIcons(minPrice) ..
            "   Max : " .. FLM:FormatMoneyIcons(maxPrice) ..
            "   |   " .. date(days == 1 and "%H:%M" or "%d/%m", points[1].time) ..
            " → " .. date(days == 1 and "%H:%M" or "%d/%m", points[#points].time))
    end
    historyWindow:Show()
    historyWindow:Raise()
end

local function ShowRecipeDetails(deal)
    if not detailWindow then
        detailWindow = CreateFrame("Frame", "FCVRecipeDetailsFrame", UIParent, "BasicFrameTemplateWithInset")
        detailWindow:SetSize(540, 390)
        detailWindow:SetPoint("CENTER")
        MakeWindowMovable(detailWindow)
        detailWindow.title = MakeFont(detailWindow, 13, "Détail des composants")
        detailWindow.title:SetPoint("TOP", 0, -8)
        detailWindow.title:SetTextColor(1, 0.78, 0.22)

        detailWindow.summary = MakeFont(detailWindow, 11, "")
        detailWindow.summary:SetPoint("TOPLEFT", 16, -34)
        detailWindow.summary:SetWidth(420)
        detailWindow.summary:SetJustifyH("LEFT")
        detailWindow.vendorValue = MakeFont(detailWindow, 11, "")
        detailWindow.vendorValue:SetPoint("TOPLEFT", 16, -49)
        detailWindow.vendorValue:SetWidth(420)
        detailWindow.vendorValue:SetJustifyH("LEFT")
        detailWindow.vendorValue:SetTextColor(0.95, 0.82, 0.48)
        detailWindow.outputHistoryButton = MakeButton(detailWindow, "Courbe objet", 88, function()
            if detailWindow.outputItemID then
                ShowPriceHistory(detailWindow.outputItemID, detailWindow.outputItemName, 90)
            end
        end)
        detailWindow.outputHistoryButton:SetPoint("TOPRIGHT", detailWindow, "TOPRIGHT", -18, -32)

        detailWindow.scroll = CreateFrame("ScrollFrame", "FCVRecipeDetailsScroll", detailWindow, "UIPanelScrollFrameTemplate")
        detailWindow.scroll:SetPoint("TOPLEFT", 14, -68)
        detailWindow.scroll:SetPoint("BOTTOMRIGHT", -32, 14)
        detailWindow.scroll:SetClipsChildren(true)
        detailWindow.child = CreateFrame("Frame", nil, detailWindow.scroll)
        detailWindow.child:SetWidth(480)
        detailWindow.child:SetHeight(1)
        detailWindow.scroll:SetScrollChild(detailWindow.child)
        detailWindow.lines = {}
    end

    detailWindow.title:SetText(deal.name or "Détail des composants")
    detailWindow.summary:SetText("Coût total des composants : " ..
        (deal.materialCost and FLM:FormatMoneyIcons(deal.materialCost) or "incomplet"))
    if tonumber(deal.vendorPrice) and deal.vendorPrice > 0 then
        detailWindow.vendorValue:SetText("Prix marchand unitaire : " .. FLM:FormatMoneyIcons(deal.vendorPrice))
    elseif deal.vendorPrice == 0 then
        detailWindow.vendorValue:SetText("Prix marchand : aucune valeur de vente")
    else
        detailWindow.vendorValue:SetText("Prix marchand : indisponible (données de l'objet non chargées)")
    end
    detailWindow.outputItemID = tonumber(deal.outputItemID)
    detailWindow.outputItemName = deal.name or ("Objet " .. tostring(deal.outputItemID or ""))
    detailWindow.outputHistoryButton:SetEnabled(detailWindow.outputItemID ~= nil)
    detailWindow.outputHistoryButton:Show()

    local details = deal.materialDetails or {}
    for index, material in ipairs(details) do
        if not detailWindow.lines[index] then
            local line = MakeFont(detailWindow.child, 11, "", "GameFontHighlight")
            line:SetPoint("TOPLEFT", 4, -(index - 1) * 52)
            line:SetWidth(360)
            line:SetHeight(48)
            line:SetJustifyH("LEFT")
            line:SetJustifyV("MIDDLE")
            line:SetWordWrap(true)
            local historyButton
            historyButton = MakeButton(detailWindow.child, "Courbe", 62, function()
                if historyButton and historyButton.material then
                    ShowPriceHistory(historyButton.material.itemID, historyButton.material.name, 90)
                end
            end)
            historyButton:SetPoint("LEFT", line, "RIGHT", 8, 0)
            detailWindow.lines[index] = line
            detailWindow.lines[index].historyButton = historyButton
        end

        local line = detailWindow.lines[index]
        local name = material.name or ("Composant " .. tostring(material.itemID or "?"))
        local quantity = tonumber(material.count) or 0
        local unitPrice = material.unitCost and FLM:FormatMoneyIcons(material.unitCost) or "—"
        local totalPrice = material.totalCost and FLM:FormatMoneyIcons(material.totalCost) or "—"
        line:SetText(string.format("%s  x%s\nUnité : %s  |  Total : %s  |  Provenance : %s",
            name, tostring(quantity), unitPrice, totalPrice, material.source or "Prix inconnu"))
        line:SetTextColor(0.94, 0.88, 0.75)
        line.material = material
        line.historyButton.material = material
        line.historyButton:SetEnabled(tonumber(material.itemID) ~= nil)
        line.historyButton:Show()
        line:Show()
    end

    for index = #details + 1, #detailWindow.lines do
        detailWindow.lines[index]:Hide()
        detailWindow.lines[index].historyButton:Hide()
    end
    detailWindow.child:SetHeight(math.max(1, #details * 52))
    detailWindow.scroll:SetVerticalScroll(0)
    detailWindow:Show()
    detailWindow:Raise()
end

local function CreateResultRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(index - 1) * ROW_HEIGHT)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    if index % 2 == 0 then
        row.bg:SetColorTexture(0.34, 0.22, 0.11, 0.34)
    else
        row.bg:SetColorTexture(0.10, 0.06, 0.03, 0.42)
    end

    row.nameButton = CreateFrame("Button", nil, row)
    row.nameButton:SetPoint("LEFT", 7, 0)
    row.nameButton:SetSize(270, ROW_HEIGHT)
    row.name = MakeFont(row.nameButton, 11, "", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", 0, -2)
    row.name:SetWidth(265)
    row.age = MakeFont(row.nameButton, 9, "", "GameFontDisableSmall")
    row.age:SetPoint("BOTTOMLEFT", 0, 1)
    row.age:SetWidth(265)
    row.age:SetJustifyH("LEFT")
    row.age:SetWordWrap(false)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.nameButton:SetScript("OnClick", function()
        if row.deal then ShowRecipeDetails(row.deal) end
        if row.recipeID then OpenRecipe(row.recipeID) end
    end)
    row.nameButton:SetScript("OnEnter", function()
        row.name:SetTextColor(1, 0.78, 0.22)
        GameTooltip:SetOwner(row.nameButton, "ANCHOR_RIGHT")
        GameTooltip:SetText("Cliquer pour voir les composants, leurs prix et leur provenance")
        GameTooltip:Show()
    end)
    row.nameButton:SetScript("OnLeave", function()
        if row.vendorAtLeastCraftOrUnknown then
            row.name:SetTextColor(0.25, 1, 0.25)
        else
            row.name:SetTextColor(1, 1, 1)
        end
        GameTooltip:Hide()
    end)

    row.cost = MakeColumn(row, "", 110, "RIGHT")
    row.cost:SetPoint("RIGHT", row, "RIGHT", -450, 0)
    row.sale = MakeColumn(row, "", 110, "RIGHT")
    row.sale:SetPoint("RIGHT", row, "RIGHT", -328, 0)
    row.deposit = MakeColumn(row, "", 110, "RIGHT")
    row.deposit:SetPoint("RIGHT", row, "RIGHT", -205, 0)
    row.profit = MakeColumn(row, "", 110, "RIGHT")
    row.profit:SetPoint("RIGHT", row, "RIGHT", -82, 0)
    row.margin = MakeColumn(row, "", 65, "RIGHT")
    row.margin:SetPoint("RIGHT", row, "RIGHT", -7, 0)
    row:Hide()
    return row
end

local function CountEntries(t)
    local count = 0
    for _ in pairs(t or {}) do count = count + 1 end
    return count
end

local function SortResults(results)
    table.sort(results, function(a, b)
        local pa, pb = tonumber(a.profit), tonumber(b.profit)
        if pa == nil and pb == nil then return (a.name or "") < (b.name or "") end
        if pa == nil then return false end
        if pb == nil then return true end
        if pa == pb then return (a.name or "") < (b.name or "") end
        if sortDescending then return pa > pb end
        return pa < pb
    end)
end

function FLM:ShowWindow()
    if not window then
        window = CreateFrame("Frame", "ForeverCraftValueFrame", UIParent, "BasicFrameTemplateWithInset")
        window:SetSize(950, 620)
        window:SetScale(0.85)
        if window.SetBackdrop then
            window:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true, tileSize = 32, edgeSize = 32,
                insets = {left = 11, right = 11, top = 12, bottom = 11},
            })
            window:SetBackdropColor(0.12, 0.075, 0.038, 0.97)
            window:SetBackdropBorderColor(0.78, 0.55, 0.19, 1)
        end
        window:SetPoint("CENTER")
        MakeWindowMovable(window)

        window.title = MakeFont(window, 14, "Forever CraftValue - Optimiseur de métiers")
        window.title:SetPoint("TOP", 0, -8)
        window.title:SetTextColor(1, 0.78, 0.22)
        window.help = MakeFont(window, 11, "Importe tes métiers puis lance un scan ciblé des objets utiles aux crafts.")
        window.help:SetPoint("TOPLEFT", 16, -38)
        window.help:SetTextColor(0.78, 0.68, 0.50)

        window.allRecipesButton = MakeButton(window, "Importer toutes", 125, function()
            FLM:ImportProfessionRecipes(false)
        end)
        window.allRecipesButton:SetPoint("TOPLEFT", 16, -58)

        window.learnedRecipesButton = MakeButton(window, "Importer apprises", 125, function()
            FLM:ImportProfessionRecipes(true)
        end)
        window.learnedRecipesButton:SetPoint("LEFT", window.allRecipesButton, "RIGHT", 8, 0)

        window.clearRecipesButton = MakeButton(window, "Vider recettes", 105, function()
            FLM:ClearImportedRecipes()
        end)
        window.clearRecipesButton:SetPoint("LEFT", window.learnedRecipesButton, "RIGHT", 8, 0)

        window.scanMissingButton = MakeButton(window, "Scan rapide", 82, function()
            FLM:StartAuctionScan("missing")
        end)
        window.scanMissingButton:SetPoint("LEFT", window.clearRecipesButton, "RIGHT", 8, 0)
        window.scanMissingButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Scan rapide")
            GameTooltip:AddLine("Recherche uniquement les objets sans prix enregistré.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        window.scanMissingButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        window.scanStaleButton = MakeButton(window, "Actualiser", 82, function()
            FLM:StartAuctionScan("stale")
        end)
        window.scanStaleButton:SetPoint("LEFT", window.scanMissingButton, "RIGHT", 4, 0)
        window.scanStaleButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Actualiser les prix")
            GameTooltip:AddLine("Recherche les prix manquants ou datant d'au moins 6 heures.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        window.scanStaleButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        window.scanFullButton = MakeButton(window, "HDV entier", 88, function()
            FLM:StartAuctionScan("all")
        end)
        window.scanFullButton:SetPoint("LEFT", window.scanStaleButton, "RIGHT", 4, 0)
        window.scanFullButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Scanner tout l'hôtel des ventes")
            GameTooltip:AddLine("Récupère les annonces de tout l'HDV, sans dépendre des recettes importées.", 1, 1, 1, true)
            GameTooltip:AddLine("Le serveur peut limiter la réplication à une fois toutes les 15 minutes par compte.", 1, 0.82, 0.45, true)
            GameTooltip:Show()
        end)
        window.scanFullButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        window.durationLabel = MakeFont(window, 11, "Durée :")
        window.durationLabel:SetPoint("LEFT", window.scanFullButton, "RIGHT", 8, 0)
        window.durationButtons = {}
        for _, hours in ipairs({2, 8, 24}) do
            local durationHours = hours
            local button = MakeButton(window, durationHours .. " h", 48, function()
                FLM:SetAuctionDuration(durationHours)
            end)
            if hours == 2 then
                button:SetPoint("LEFT", window.durationLabel, "RIGHT", 6, 0)
            else
                button:SetPoint("LEFT", window.durationButtons[hours == 8 and 2 or 8], "RIGHT", 4, 0)
            end
            window.durationButtons[hours] = button
        end

        window.searchLabel = MakeFont(window, 11, "Rechercher :")
        window.searchLabel:SetPoint("TOPLEFT", 16, -120)
        window.searchBox = CreateFrame("EditBox", "FCVRecipeSearchBox", window, "InputBoxTemplate")
        window.searchBox:SetSize(230, 24)
        window.searchBox:SetPoint("LEFT", window.searchLabel, "RIGHT", 8, 0)
        window.searchBox:SetAutoFocus(false)
        window.searchBox:SetMaxLetters(80)
        StyleEditBox(window.searchBox)
        window.searchBox:SetScript("OnTextChanged", function()
            FLM:RefreshWindow()
        end)
        window.clearSearchButton = MakeButton(window, "Effacer", 65, function()
            window.searchBox:SetText("")
            window.searchBox:ClearFocus()
        end)
        window.clearSearchButton:SetPoint("LEFT", window.searchBox, "RIGHT", 6, 0)

        window.progressionButton = MakeButton(window, "Gain garanti : OFF", 126, function()
            progressionOnly = not progressionOnly
            window.progressionButton:SetText(progressionOnly and "Gain garanti : ON" or "Gain garanti : OFF")
            FLM:RefreshWindow()
        end)
        window.progressionButton:SetPoint("LEFT", window.clearSearchButton, "RIGHT", 8, 0)
        window.progressionButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Afficher uniquement les recettes qui donnent un point de compétence à coup sûr.")
            GameTooltip:AddLine("Seules les recettes de difficulté Optimal (orange) sont conservées.", 1, 0.82, 0.45, true)
            GameTooltip:AddLine("Réimporte les recettes après chaque évolution du métier.", 1, 0.82, 0.45, true)
            GameTooltip:Show()
        end)
        window.progressionButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        window.vendorValueButton = MakeButton(window, "Valeur marchand : OFF", 150, function()
            vendorValueOnly = not vendorValueOnly
            window.vendorValueButton:SetText(vendorValueOnly and "Valeur marchand : ON" or "Valeur marchand : OFF")
            FLM:RefreshWindow()
        end)
        window.vendorValueButton:SetPoint("LEFT", window.progressionButton, "RIGHT", 8, 0)
        window.vendorValueButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Filtrer selon la valeur marchande")
            GameTooltip:AddLine("Conserve les objets dont la valeur marchande totale est supérieure ou égale au coût de fabrication.", 1, 1, 1, true)
            GameTooltip:AddLine("Les objets dont le prix marchand ou le coût est indisponible sont également conservés.", 1, 0.82, 0.45, true)
            GameTooltip:Show()
        end)
        window.vendorValueButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        window.status = MakeFont(window, 10, "")
        window.status:SetPoint("BOTTOMLEFT", 16, 13)
        window.status:SetWidth(850)
        window.status:SetJustifyH("LEFT")
        window.status:SetTextColor(0.78, 0.66, 0.46)

        local header = CreateFrame("Frame", nil, window)
        header:SetPoint("TOPLEFT", 14, -150)
        header:SetPoint("TOPRIGHT", -96, -150)
        header:SetHeight(20)
        local hName = MakeColumn(header, "RECETTE", 270, "LEFT")
        hName:SetPoint("LEFT", 7, 0)
        local hCost = MakeColumn(header, "COÛT FABRICATION", 110, "RIGHT")
        hCost:SetPoint("RIGHT", header, "RIGHT", -450, 0)
        local hSale = MakeColumn(header, "VENTE NETTE", 110, "RIGHT")
        hSale:SetPoint("RIGHT", header, "RIGHT", -328, 0)
        local hDeposit = MakeColumn(header, "DÉPÔT*", 110, "RIGHT")
        hDeposit:SetPoint("RIGHT", header, "RIGHT", -205, 0)

        window.sortButton = CreateFrame("Button", nil, header)
        window.sortButton:SetSize(110, 20)
        window.sortButton:SetPoint("RIGHT", header, "RIGHT", -82, 0)
        window.sortLabel = MakeFont(window.sortButton, 11, "BÉNÉFICE", "GameFontNormal")
        window.sortLabel:SetAllPoints()
        window.sortLabel:SetJustifyH("RIGHT")
        window.sortLabel:SetTextColor(1, 0.78, 0.22)
        window.sortButton:SetScript("OnClick", function()
            sortDescending = not sortDescending
            window.sortLabel:SetText(sortDescending and "BÉNÉFICE ▼" or "BÉNÉFICE")
            FLM:RefreshWindow()
        end)

        local hMargin = MakeColumn(header, "MARGE", 65, "RIGHT")
        hMargin:SetPoint("RIGHT", header, "RIGHT", -7, 0)
        local separator = window:CreateTexture(nil, "ARTWORK")
        separator:SetColorTexture(0.72, 0.48, 0.16, 0.95)
        separator:SetHeight(1)
        separator:SetPoint("TOPLEFT", 16, -170)
        separator:SetPoint("TOPRIGHT", -96, -170)

        window.scroll = CreateFrame("ScrollFrame", "FLMResultsScrollFrame", window, "UIPanelScrollFrameTemplate")
        window.scroll:SetPoint("TOPLEFT", 16, -175)
        window.scroll:SetPoint("BOTTOMRIGHT", -96, 42)
        window.scroll:SetClipsChildren(true)
        window.scrollChild = CreateFrame("Frame", nil, window.scroll)
        window.scrollChild:SetWidth(840)
        window.scrollChild:SetHeight(1)
        window.scroll:SetScrollChild(window.scrollChild)

        window.empty = MakeFont(window, 12, "Aucun résultat calculable pour le moment. Importe tes recettes et renseigne les prix via le scan HDV.")
        window.empty:SetPoint("CENTER", 0, -35)
        window.empty:SetTextColor(0.78, 0.68, 0.50)
        window.empty:SetWidth(690)
        window.empty:SetJustifyH("CENTER")
    end
    window:Show()
    window:Raise()
    self:RefreshWindow()
end

function FLM:RefreshWindow()
    if not window or not self.DB then return end
    local names = self:GetAvailableProfessions()
    for i, name in ipairs(names) do
        local tabIndex = i
        if not professionTabs[tabIndex] then
            local button = CreateFrame("Button", nil, window)
            button:SetSize(48, 48)
            button.tile = button:CreateTexture(nil, "BACKGROUND")
            button.tile:SetAllPoints()
            button.tile:SetColorTexture(0.16, 0.095, 0.04, 0.98)
            button.icon = button:CreateTexture(nil, "ARTWORK")
            button.icon:SetPoint("TOPLEFT", 4, -4)
            button.icon:SetPoint("BOTTOMRIGHT", -4, 4)
            button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            -- Bordure dorée dessinée exactement sur le carré de l'icône
            -- (l'ancienne texture ActionButton débordait de l'emplacement).
            button.selection = CreateFrame("Frame", nil, button)
            button.selection:SetPoint("TOPLEFT", button.icon, "TOPLEFT", 0, 0)
            button.selection:SetPoint("BOTTOMRIGHT", button.icon, "BOTTOMRIGHT", 0, 0)
            button.selection:SetFrameLevel(button:GetFrameLevel() + 2)
            button.selection.top = button.selection:CreateTexture(nil, "OVERLAY")
            button.selection.top:SetColorTexture(1, 0.72, 0.16, 1)
            button.selection.top:SetPoint("TOPLEFT")
            button.selection.top:SetPoint("TOPRIGHT")
            button.selection.top:SetHeight(2)
            button.selection.bottom = button.selection:CreateTexture(nil, "OVERLAY")
            button.selection.bottom:SetColorTexture(1, 0.72, 0.16, 1)
            button.selection.bottom:SetPoint("BOTTOMLEFT")
            button.selection.bottom:SetPoint("BOTTOMRIGHT")
            button.selection.bottom:SetHeight(2)
            button.selection.left = button.selection:CreateTexture(nil, "OVERLAY")
            button.selection.left:SetColorTexture(1, 0.72, 0.16, 1)
            button.selection.left:SetPoint("TOPLEFT")
            button.selection.left:SetPoint("BOTTOMLEFT")
            button.selection.left:SetWidth(2)
            button.selection.right = button.selection:CreateTexture(nil, "OVERLAY")
            button.selection.right:SetColorTexture(1, 0.72, 0.16, 1)
            button.selection.right:SetPoint("TOPRIGHT")
            button.selection.right:SetPoint("BOTTOMRIGHT")
            button.selection.right:SetWidth(2)
            button:SetScript("OnClick", function()
                local selectedName = professionTabs[tabIndex].professionName
                if selectedName then FLM:SetActiveProfession(selectedName) end
            end)
            button:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetText(self.professionName or "")
                GameTooltip:AddLine("Afficher les recettes de ce métier", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            button:SetScript("OnLeave", function() GameTooltip:Hide() end)
            professionTabs[tabIndex] = button
        end
        local tab = professionTabs[i]
        tab.professionName = name
        tab.icon:SetTexture(GetProfessionIcon(name))
        tab:ClearAllPoints()
        tab:SetPoint("TOPRIGHT", window, "TOPRIGHT", -10, -88 - (i - 1) * 51)
        tab.selection:SetShown(name == self.DB.activeProfession)
        tab:Show()
    end
    for i = #names + 1, #professionTabs do professionTabs[i]:Hide() end

    local results = self:CalculateDeals() or {}
    local query = ""
    if window.searchBox then
        query = string.lower(window.searchBox:GetText() or "")
        query = query:gsub("^%s+", ""):gsub("%s+$", "")
    end
    if query ~= "" then
        local filtered = {}
        for _, deal in ipairs(results) do
            local recipeName = string.lower(tostring(deal.name or ""))
            local itemName = ""
            if deal.outputItemID and GetItemInfo then
                itemName = string.lower(tostring(GetItemInfo(deal.outputItemID) or ""))
            end
            if string.find(recipeName, query, 1, true) or string.find(itemName, query, 1, true) then
                filtered[#filtered + 1] = deal
            end
        end
        results = filtered
    end
    if vendorValueOnly then
        local vendorResults = {}
        for _, deal in ipairs(results) do
            local vendorTotal = tonumber(deal.vendorPrice) and
                (tonumber(deal.vendorPrice) * math.max(1, tonumber(deal.outputCount) or 1)) or nil
            local materialCost = tonumber(deal.materialCost)
            if vendorTotal == nil or materialCost == nil or vendorTotal >= materialCost then
                vendorResults[#vendorResults + 1] = deal
            end
        end
        results = vendorResults
    end
    if progressionOnly then
        local guaranteedResults = {}
        for _, deal in ipairs(results) do
            -- Optimal (0 / orange) est le seul niveau qui garantit encore
            -- un point de compétence. Medium et Easy ne sont que des chances.
            if deal.learned == true and tonumber(deal.relativeDifficulty) == 0 then
                guaranteedResults[#guaranteedResults + 1] = deal
            end
        end
        results = guaranteedResults
    end
    SortResults(results)

    for i = 1, #results do
        if not rows[i] then rows[i] = CreateResultRow(window.scrollChild, i) end
        local row = rows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", window.scrollChild, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", window.scrollChild, "TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT)
        local deal = results[i]
        row.recipeID = deal.recipeID
        row.deal = deal
        row.name:SetText(deal.name or ("Recette " .. tostring(deal.recipeID or "?")))
        local vendorTotal = tonumber(deal.vendorPrice) and
            (tonumber(deal.vendorPrice) * math.max(1, tonumber(deal.outputCount) or 1)) or nil
        local materialCost = tonumber(deal.materialCost)
        row.vendorAtLeastCraftOrUnknown = vendorTotal == nil or materialCost == nil or vendorTotal >= materialCost
        if row.vendorAtLeastCraftOrUnknown then
            row.name:SetTextColor(0.25, 1, 0.25)
        else
            row.name:SetTextColor(1, 1, 1)
        end
        if deal.pricesComplete then
            row.age:SetText("Prix de vente : " .. self:FormatPriceAge(deal.salePriceUpdated))
        else
            local missing = (deal.missingMaterials or 0) + (deal.netSale and 0 or 1)
            row.age:SetText("Prix manquants : " .. missing .. " élément(s)")
        end
        row.cost:SetText(deal.materialCost and self:FormatMoneyIcons(deal.materialCost) or "—")
        row.sale:SetText(deal.netSale and self:FormatMoneyIcons(deal.netSale) or "—")
        row.deposit:SetText(deal.depositCost and self:FormatMoneyIcons(deal.depositCost) or "—")
        row.deposit:SetTextColor(0.95, 0.78, 0.35)
        row.deposit:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Dépôt de mise en vente")
            GameTooltip:AddLine("Rendu si l'objet se vend.", 1, 1, 1, true)
            GameTooltip:AddLine("Perdu si l'annonce expire ou est annulée.", 1, 0.6, 0.5, true)
            GameTooltip:Show()
        end)
        row.deposit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row.profit:SetText(deal.profit and ((deal.profit >= 0 and "+" or "-") .. self:FormatMoneyIcons(math.abs(deal.profit))) or "—")
        row.margin:SetText(deal.margin and string.format("%.1f%%", deal.margin) or "—")
        if deal.profit and deal.profit >= 0 then
            row.profit:SetTextColor(0.35, 0.88, 0.30)
            row.margin:SetTextColor(0.35, 0.88, 0.30)
        elseif deal.profit then
            row.profit:SetTextColor(1, 0.36, 0.22)
            row.margin:SetTextColor(1, 0.36, 0.22)
        else
            row.profit:SetTextColor(0.7, 0.7, 0.7)
            row.margin:SetTextColor(0.7, 0.7, 0.7)
        end
        row:Show()
    end

    for i = #results + 1, #rows do rows[i]:Hide() end
    window.scrollChild:SetHeight(math.max(1, #results * ROW_HEIGHT))
    window.scroll:SetVerticalScroll(0)
    window.empty:SetShown(#results == 0)
    if #results == 0 and vendorValueOnly then
        window.empty:SetText("Aucun objet ne correspond au filtre de valeur marchande.")
    elseif #results == 0 and progressionOnly then
        window.empty:SetText("Aucune recette apprise à gain garanti (difficulté orange / Optimal). Réimporte les recettes depuis la fenêtre du métier pour actualiser leur difficulté.")
    elseif #results == 0 and query ~= "" then
        window.empty:SetText("Aucune recette ou aucun objet fabriqué ne correspond à « " .. query .. " ».")
    else
        window.empty:SetText("Aucune recette importée pour ce métier. Ouvre le métier en jeu puis clique sur « Importer recettes ».")
    end

    local recipeCount = #(self.DB.recipes or {})
    local priceCount = CountEntries(self.DB.prices)
    local scanModeLabels = {
        missing = "rapide",
        stale = "actualisation",
        full = "complet recettes",
        all = "HDV entier",
        targeted = "ciblé",
    }
    local scanText = self.DB.lastScan and self.DB.lastScan > 0
        and (date("%d/%m %H:%M", self.DB.lastScan) .. " (" ..
            (scanModeLabels[self.DB.lastScanMode] or "HDV") .. ")") or "jamais"
    local duration = tonumber(self.DB.ahDuration) or 8
    for hours, button in pairs(window.durationButtons or {}) do
        button:SetEnabled(hours ~= duration)
    end
    window.status:SetText(string.format(
        "%s | %d recettes | %d prix HDV | %d recettes calculables | Dernier scan : %s | Commission : %.0f%% | Durée : %dh",
        self.DB.activeProfession or "Aucun métier sélectionné", recipeCount, priceCount, #results, scanText,
        (tonumber(self.DB.ahCut) or 0.05) * 100, duration
    ))
end
