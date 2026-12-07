local ADDON, FLM = ...
local scannerFrame = CreateFrame("Frame")
local targetedQueue, targetedIndex = nil, 0
local targetedPendingItemID, targetedDeadline, targetedNextQueryAt
local targetedCompleted, targetedTotal = 0, 0
local targetedQueueMode = nil
local TARGET_QUERY_INTERVAL, TARGET_QUERY_TIMEOUT = 0.70, 5
local STALE_PRICE_AGE = 6 * 60 * 60

local function CaptureItemSearch(itemKey)
    if not itemKey or not itemKey.itemID or not C_AuctionHouse then return end
    local itemID = tonumber(itemKey.itemID)
    local prices = {}
    local count = C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
    for i = 1, count do
        local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
        if info and info.buyoutAmount and info.buyoutAmount > 0 then
            prices[#prices + 1] = math.floor(info.buyoutAmount / math.max(1, tonumber(info.quantity) or 1))
        end
    end
    if #prices > 0 then FLM:UpdatePriceFromListings(itemID, prices) end
end

local function CaptureCommoditySearch(itemID)
    itemID = tonumber(itemID)
    if not itemID or not C_AuctionHouse then return end
    local prices = {}
    local count = C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
    for i = 1, count do
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        if info and info.unitPrice and info.unitPrice > 0 then prices[#prices + 1] = info.unitPrice end
    end
    if #prices > 0 then FLM:UpdatePriceFromListings(itemID, prices) end
end

local function FinishTargetedScan()
    local completed, total = targetedCompleted, targetedTotal
    targetedQueue, targetedPendingItemID = nil, nil
    targetedIndex, targetedCompleted, targetedTotal = 0, 0, 0
    FLM.DB.lastScan = time()
    local mode = targetedQueueMode or "missing"
    targetedQueueMode = nil
    FLM.DB.lastScanMode = mode
    FLM.DB.lastScanCount = completed
    local labels = {
        missing = "rapide (prix manquants)",
        stale = "actualisation (prix absents ou vieux)",
        full = "complet (tous les objets utiles)",
    }
    FLM:Print(string.format("Scan %s terminé : %d/%d recherches effectuées.",
        labels[mode] or "HDV", completed, total))
    FLM:Refresh()
end

local function StartNextTargetedQuery()
    if not targetedQueue then return end
    if targetedIndex > targetedTotal then FinishTargetedScan() return end
    local itemID = targetedQueue[targetedIndex]
    targetedIndex = targetedIndex + 1
    targetedPendingItemID = itemID
    targetedDeadline = GetTime() + TARGET_QUERY_TIMEOUT
    targetedNextQueryAt = GetTime() + TARGET_QUERY_INTERVAL
    local itemKey = C_AuctionHouse.MakeItemKey and C_AuctionHouse.MakeItemKey(itemID) or { itemID = itemID }
    local ok, result = pcall(C_AuctionHouse.SendSearchQuery, itemKey, {}, false)
    if not ok or result == false then
        FLM:Print("Recherche impossible pour l'objet " .. itemID .. " : " .. tostring(result))
        targetedPendingItemID = nil
        targetedCompleted = targetedCompleted + 1
    end
end

scannerFrame:SetScript("OnUpdate", function()
    if targetedQueue then
        if targetedPendingItemID then
            if GetTime() >= targetedDeadline then
                targetedPendingItemID = nil
                targetedCompleted = targetedCompleted + 1
                targetedNextQueryAt = GetTime() + TARGET_QUERY_INTERVAL
            end
        elseif GetTime() >= (targetedNextQueryAt or 0) then
            StartNextTargetedQuery()
        end
    end
end)

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
eventFrame:RegisterEvent("ITEM_SEARCH_RESULTS_ADDED")
eventFrame:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
eventFrame:RegisterEvent("COMMODITY_SEARCH_RESULTS_ADDED")
eventFrame:SetScript("OnEvent", function(_, event, payload)
    local resultItemID
    if event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
        if payload and payload.itemID then
            resultItemID = tonumber(payload.itemID)
            CaptureItemSearch(payload)
        end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        resultItemID = tonumber(payload)
        CaptureCommoditySearch(payload)
    end
    if targetedQueue and targetedPendingItemID and resultItemID == targetedPendingItemID then
        targetedPendingItemID = nil
        targetedCompleted = targetedCompleted + 1
        targetedNextQueryAt = GetTime() + TARGET_QUERY_INTERVAL
        if targetedCompleted % 20 == 0 or targetedCompleted == targetedTotal then
            FLM:Print(string.format("Scan ciblé : %d/%d objets interrogés.", targetedCompleted, targetedTotal))
        end
    end
end)

function FLM:StartAuctionScan(mode)
    mode = mode or "missing"
    if mode ~= "missing" and mode ~= "stale" and mode ~= "full" then
        self:Print("Mode de scan inconnu.")
        return false
    end
    if not C_AuctionHouse or not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then
        self:Print("Ouvre l'hôtel des ventes avant de lancer le scan.") return false
    end
    if targetedQueue then
        self:Print("Un scan est déjà en cours.") return false
    end
        if not C_AuctionHouse.SendSearchQuery or not C_AuctionHouse.GetNumItemSearchResults or not C_AuctionHouse.GetItemSearchResultInfo then
            self:Print("Les recherches HDV ciblées ne sont pas disponibles sur ce client.") return false
        end
        local wanted = self:BuildRelevantItemIDs()
        local queue = {}
        local now = time()
        for itemID in pairs(wanted or {}) do
            itemID = tonumber(itemID)
            if itemID and itemID > 0 then
                local price = tonumber(self.DB.prices and self.DB.prices[itemID])
                local updated = tonumber(self.DB.priceUpdated and self.DB.priceUpdated[itemID]) or 0
                local missing = not price or price <= 0
                local stale = missing or updated <= 0 or (now - updated) >= STALE_PRICE_AGE
                if mode == "full" or (mode == "missing" and missing)
                    or (mode == "stale" and stale) then
                    queue[#queue + 1] = itemID
                end
            end
        end
        table.sort(queue)
        if #queue == 0 then
            self:Print(mode == "missing" and "Aucun prix manquant : rien à scanner."
                or "Aucun objet à actualiser pour ce mode.")
            return false
        end
        targetedQueue = queue
        targetedQueueMode = mode
        targetedIndex, targetedCompleted, targetedTotal = 1, 0, #queue
        targetedPendingItemID = nil
        targetedNextQueryAt = GetTime()
        local descriptions = {
            missing = "prix manquants uniquement",
            stale = "prix absents ou datant d'au moins 6 heures",
            full = "tous les objets utiles aux recettes importées",
        }
        self:Print(string.format("Scan %s lancé : %d objets (%s).",
            mode == "full" and "complet" or (mode == "stale" and "actualisation" or "rapide"),
            #queue, descriptions[mode]))
        return true
end
