script_name('AUTOSOSO')

local imgui = require 'imgui'
local sampev = require 'lib.samp.events'
local inicfg = require 'inicfg'
local vkeys = require 'vkeys'
local fa = require 'fAwesome5'
local encoding = require 'encoding'
encoding.default = 'CP1251'
local u8 = encoding.UTF8
local font_flag = require('moonloader').font_flag
local render_font = renderCreateFont('Arial', 10, font_flag.BOLD + font_flag.SHADOW)
 
local DIALOG_HOUSE_LIST_ID = 7238
local DIALOG_CARD_ACTION_ID = 25245
local DIALOG_WITHDRAW_ID = 25246
local DIALOG_SHELF_LIST_ID = 25244 -- Диалог со списком полок (видеокарт)
local DIALOG_FLUID_ID = 25271 -- Диалог выбора жидкости
local DIALOG_FLASH_ID = 25182 -- Диалог флешки (из MiningTool)
local DIALOG_ELECTRICITY_MAIN_ID = 27016 -- Диалог электроэнергии (Меню)
local DIALOG_ELECTRICITY_MANAGE_ID = 27224 -- Диалог электроэнергии (Управление)

-- Данные для расчетов (из MiningTool)
local MINING_RATES = { 
    0.050325, 0.100650, 0.150975, 0.201300, 0.503250, 0.631349, 0.736575, 0.876874, 1.052250, 1.227625
}

-- Переменные состояния скрипта
local isEnabled = false
local isLocalOperation = false
local collectionMode = "PROFIT" -- Режимы: PROFIT, START, STOP, COOLANT
local collectingHouses = {}
local currentHouseIndex = 0
local expectedDialogId = nil
local totalProfit = { btc = 0, asc = 0 }
local currentCardProfit = 0
local currentCardListIndex = -1
local currentCardActionType = nil
local ignoredCards = {}
local lastDialogTime = 0
local DIALOG_TIMEOUT = 5000
local gui_logs = {}
local should_scroll_log = false
 
local pending_card_action = nil -- Действие для ручного режима
local window = imgui.ImBool(false)

local cfg_name = 'AutoProfitCollector.ini'
-- Helper for JSON operations
local json_ok, json = pcall(require, 'json')

local default_config = {
    settings = {
        delay = 30,
        btc_price = 0,
        asc_price = 0,
        auto_electricity = false,
        electricity_target = 500000,
        coolant_threshold = 50,
        use_beta_ui = false,
    },
    stats = {
        btc = 0,
        asc = 0,
        last_known_total_usd = 0,
        current_balance_btc = 0,
        current_balance_asc = 0
    },
    houses = {},
    developer = {
        log_enabled = false
    },
    render = {
        enabled = true,
        posX = 500,
        posY = 500
    }
}

local cfg = inicfg.load(default_config, cfg_name)

if cfg.settings.btc_price == nil then cfg.settings.btc_price = 0 end
if cfg.settings.asc_price == nil then cfg.settings.asc_price = 0 end
if cfg.stats.last_known_total_usd == nil then cfg.stats.last_known_total_usd = 0 end
if cfg.stats.current_balance_btc == nil then cfg.stats.current_balance_btc = 0 end
if cfg.stats.current_balance_asc == nil then cfg.stats.current_balance_asc = 0 end
if cfg.settings.coolant_threshold == nil then cfg.settings.coolant_threshold = 50 end

local delay = imgui.ImInt(cfg.settings.delay) -- Настройка скорости
local btc_price_input = imgui.ImInt(cfg.settings.btc_price)
local asc_price_input = imgui.ImInt(cfg.settings.asc_price)
local electricity_target_input = imgui.ImInt(cfg.settings.electricity_target)
local auto_electricity_checkbox = imgui.ImBool(cfg.settings.auto_electricity)
local coolant_threshold_input = imgui.ImInt(cfg.settings.coolant_threshold)
local use_beta_ui_checkbox = imgui.ImBool(cfg.settings.use_beta_ui)
local render_enabled = imgui.ImBool(cfg.render.enabled)
local render_pos_x = imgui.ImInt(cfg.render.posX)
local render_pos_y = imgui.ImInt(cfg.render.posY)
local log_window = imgui.ImBool(false)
local dev_log_enabled = imgui.ImBool(cfg.developer.log_enabled)
local dev_logs = {}
local dev_log_should_scroll = false
local priceUpdatePausedUntil = 0
local house_list_for_menu = {} -- Will be loaded from JSON
local is_scanning_houses_for_menu = false
local custom_cards_window = imgui.ImBool(false)
local custom_cards_data = {}
local came_from_flashminer_dialog = false -- Флаг, указывающий, что кастомное окно открыто из диалога /flashminer
local window_was_open_before = false -- Флаг для отслеживания состояния главного окна
local current_house_for_custom_menu = ""
local custom_cards_window_was_open = false
local last_shown_dialog_id = -1
local active_tab = 1
local active_beta_tab = 1
local currentSpawnHouseName = "" -- Для отображения текущего спавна
local block_next_dialog_response = false -- Флаг для блокировки закрытия диалога
local currentActionStatus = ""
local lastActionStatusTime = 0

-- Вспомогательные функции логирования
function log(text)
    local str = os.date("[%H:%M:%S] ") .. tostring(text)
    table.insert(gui_logs, str)
    if #gui_logs > 150 then table.remove(gui_logs, 1) end -- Ограничиваем лог (150 строк)
    should_scroll_log = true
    print("[APC] " .. tostring(text))
end

function onWindowMessage(msg, wparam, lparam)
    if wparam == vkeys.VK_ESCAPE and (window.v or custom_cards_window.v or log_window.v) then
        if msg == 0x0100 then -- WM_KEYDOWN
            consumeWindowMessage(true, true)
        end
        if msg == 0x0101 then -- WM_KEYUP
            window.v = false
            custom_cards_window.v = false
            log_window.v = false
            is_scanning_houses_for_menu = false
            consumeWindowMessage(true, true)
        end
    end
end

function log_debug(text)
    if cfg.developer.log_enabled then
        local str = os.date("[%H:%M:%S] ") .. tostring(text)
        table.insert(dev_logs, str)
        if #dev_logs > 150 then table.remove(dev_logs, 1) end -- Ограничиваем лог
        dev_log_should_scroll = true
        print("[APC DEBUG] " .. tostring(text))
    end
end

function file_log(text)
    -- Заглушка для записи в файл
end

function safeSendDialogResponse(id, button, listitem, input)
    lua_thread.create(function()
        local d = cfg.settings.delay
        if d < 10 then d = 10 end -- Минимальная защита
        wait(d + math.random(0, 50)) -- Задержка из настроек + небольшой разброс
        sampSendDialogResponse(id, button, listitem, input)
    end)
end

local function format_money(n)
    if type(n) ~= 'number' then return '0' end
    return tostring(math.floor(n)):reverse():gsub("(%d%d%d)","%1."):reverse():gsub("^%.", "")
end

function saveHouses()
    cfg.houses = {}
    for i, house in ipairs(house_list_for_menu) do
        if type(house) == 'table' and house.name and house.index then
            cfg.houses[tostring(i)] = house.name .. "|" .. house.index
        end
    end
    inicfg.save(cfg, cfg_name)
    log("Список домов сохранен в ini (" .. #house_list_for_menu .. " шт.)")
end

function loadHouses()
    house_list_for_menu = {}
    local temp_cfg = inicfg.load(default_config, cfg_name)
    if temp_cfg and temp_cfg.houses then
        local count = 0
        for _, val in pairs(temp_cfg.houses) do
            local name, idx = tostring(val):match("([^|]+)|(%d+)")
            if name and idx then
                table.insert(house_list_for_menu, { name = name, index = tonumber(idx) })
                count = count + 1
            end
        end
        log("Загружено домов из конфига: " .. count)
    end
end

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(100) end
    if not doesFileExist('moonloader/config/'..cfg_name) then inicfg.save(cfg, cfg_name) end
    loadHouses()
    sampAddChatMessage('[APC] {980eed}Скрипт загружен! Не забудьте обновить цены на криптовалюту (Телефон -> Криптовалюта).', -1)
    sampRegisterChatCommand("mining", function()
        if isEnabled and collectionMode == "MINING" then
            stopCollection("Остановлено командой /mining")
        else
            startCollection("MINING")
        end
    end)
    sampRegisterChatCommand("apc", function(arg)
        arg = arg:match("^%s*(.-)%s*$"):lower()
        if arg == "" then
            startCollection("PROFIT")
        elseif arg == "menu" then
            window.v = not window.v
        elseif arg == "log" then
            log_window.v = not log_window.v
        elseif arg:find("^setprice") then
            local btc, asc = arg:match("setprice%s+([%d%.,]+)%s*([%d%.,]*)")
            if btc then
                local new_btc = tonumber((btc:gsub('[%.,]', '')))
                local new_asc = (asc and #asc > 0) and tonumber((asc:gsub('[%.,]', ''))) or cfg.settings.asc_price
                
                local old_btc = cfg.settings.btc_price
                if new_btc ~= old_btc then
                    local diff = new_btc - old_btc
                    local sign = diff > 0 and "+" or ""
                    sampAddChatMessage('[APC] {28a745}Курс BTC обновлен:{FFFFFF} '..format_money(old_btc)..' -> '..format_money(new_btc)..' ('..sign..format_money(diff)..')', -1)
                    cfg.settings.btc_price = new_btc
                    btc_price_input.v = new_btc
                else
                    sampAddChatMessage('[APC] {FFFFFF}Курс BTC установлен: '..format_money(new_btc)..' (без изменений)', -1)
                end
                
                local old_asc = cfg.settings.asc_price
                if new_asc ~= old_asc then
                    local diff = new_asc - old_asc
                    local sign = diff > 0 and "+" or ""
                    sampAddChatMessage('[APC] {28a745}Курс ASC обновлен:{FFFFFF} '..format_money(old_asc)..' -> '..format_money(new_asc)..' ('..sign..format_money(diff)..')', -1)
                    cfg.settings.asc_price = new_asc
                    asc_price_input.v = new_asc
                elseif asc and #asc > 0 then
                    sampAddChatMessage('[APC] {FFFFFF}Курс ASC установлен: '..format_money(new_asc)..' (без изменений)', -1)
                end
                priceUpdatePausedUntil = os.clock() + 30
                sampAddChatMessage('[APC] {FFFF00}Авто-обновление цен из диалогов отключено на 30 секунд.', -1)
                inicfg.save(cfg, cfg_name)
            else
                sampAddChatMessage('[APC] Используйте: /apc setprice [BTC] [ASC]', -1)
            end
        elseif arg == "start" then
            startCollection("PROFIT")
        end
    end)
    while true do
        wait(0)
        imgui.Process = window.v or custom_cards_window.v or log_window.v
        
        local renderText = ""
        local shouldRender = false

        -- Отображаем инфо, если включен бот ИЛИ есть активный статус действия ИЛИ определен дом спавна
        if isEnabled or (currentActionStatus ~= "" and os.clock() - lastActionStatusTime < 5) or (currentSpawnHouseName ~= "" and cfg.render.enabled) then
            renderText = "APC Info:\n"
            
            if isEnabled and #collectingHouses > 0 and collectingHouses[currentHouseIndex] and collectingHouses[currentHouseIndex].name then
                renderText = renderText .. "Дом: " .. collectingHouses[currentHouseIndex].name .. "\n"
            elseif isLocalOperation and current_house_for_custom_menu ~= "" then
                renderText = renderText .. "Дом: " .. current_house_for_custom_menu:gsub('{......}', '') .. "\n"
            elseif currentSpawnHouseName ~= "" then
                renderText = renderText .. "Дом: " .. currentSpawnHouseName .. "\n"
            elseif isEnabled then
                renderText = renderText .. "Дом: Поиск...\n"
            end
            
            if isEnabled and collectionMode ~= "MINING" then
                renderText = renderText .. "Собрано: " .. totalProfit.btc .. " BTC | " .. totalProfit.asc .. " ASC\n"
            end
            
            if currentActionStatus ~= "" and os.clock() - lastActionStatusTime < 5 then
                renderText = renderText .. currentActionStatus .. "\n"
            end
            
            if (cfg.render.enabled and not isLocalOperation) or window.v then
                shouldRender = true
            end
        elseif window.v then
            renderText = "APC Info: (Образец)\n"
            renderText = renderText .. "Дом: Test House\n"
            renderText = renderText .. "Собрано: 100 BTC | 50 ASC"
            shouldRender = true
        end

        if shouldRender then
            renderFontDrawText(render_font, renderText, cfg.render.posX, cfg.render.posY, 0xFFFFFFFF)
        end
    end
end

 function startCollection(mode)
     if isEnabled then
        log('Сбор уже запущен.')
         return
     end
     collectionMode = mode or "PROFIT"
     isEnabled = true
     collectingHouses = {}
     currentHouseIndex = 0
     totalProfit = { btc = 0, asc = 0 }
     currentCardListIndex = -1 -- Сброс индекса карты при старте
     currentCardActionType = nil
    lastDialogTime = os.clock()
     expectedDialogId = DIALOG_HOUSE_LIST_ID
    
    local modeName = "Сбор прибыли"
    if collectionMode == "START" then modeName = "Включение видеокарт"
    elseif collectionMode == "STOP" then modeName = "Выключение видеокарт"
    elseif collectionMode == "COOLANT" then modeName = "Заливка охлаждающей жидкости"
    elseif collectionMode == "MINING" then modeName = "Майнинг (Жидкость + Включение)" end

    log('Запуск: ' .. modeName)
    file_log("=== НОВЫЙ ЗАПУСК: " .. modeName .. " ===")
    
    if collectionMode ~= "COOLANT" and collectionMode ~= "MINING" then
        sampSendChat('/flashminer')
    end

    -- Если диалог уже открыт (например, флешка или полка), подхватываем его
    if sampIsDialogActive() and last_shown_dialog_id ~= -1 then
        if last_shown_dialog_id == DIALOG_SHELF_LIST_ID or last_shown_dialog_id == DIALOG_FLASH_ID then
            expectedDialogId = last_shown_dialog_id
        end
    end

    -- Поток мониторинга диалогов
    lua_thread.create(function()
        while isEnabled do
            wait(1000)
            if isEnabled and expectedDialogId then
                local timeSinceLastDialog = (os.clock() - lastDialogTime) * 1000
                if timeSinceLastDialog > DIALOG_TIMEOUT then
                    log_debug('Таймаут! Диалог не открылся более ' .. math.floor(timeSinceLastDialog/1000) .. ' сек.')
                    log('Сбор прерван. Пробую открыть меню.')
                    goToNextHouse()
                end
            end
        end
    end)
 end
 
 function stopCollection(reason)
     if not isEnabled then return end
     isEnabled = false
     expectedDialogId = nil
     currentCardListIndex = -1 -- Сброс индекса карты при остановке
     currentCardActionType = nil
    
    if isLocalOperation then
        isLocalOperation = false
        if reason == 'Обработка всех домов завершена!' or reason == 'В этом доме больше нечего обрабатывать.' then
            return
        end
    end
    
    local reasonMsg = reason or 'Сбор прерван пользователем.'
     log(reasonMsg)
 
    if collectionMode == "PROFIT" then
        local profitMsg = 'Всего собрано: '
        if totalProfit.btc > 0 then profitMsg = profitMsg .. '{FFD700}' .. totalProfit.btc .. ' BTC{FFFFFF} ' end
        if totalProfit.asc > 0 then profitMsg = profitMsg .. '{FFA500}' .. totalProfit.asc .. ' ASC' end
        if totalProfit.btc == 0 and totalProfit.asc == 0 then profitMsg = profitMsg .. '0 BTC | 0 ASC' end
        log(profitMsg)
        sampAddChatMessage('[APC] ' .. profitMsg, -1)

        local total_usd = (totalProfit.btc * cfg.settings.btc_price) + (totalProfit.asc * cfg.settings.asc_price)
        local usdMsg = 'Примерная стоимость: {28a745}$' .. format_money(total_usd)
        log(usdMsg)
        sampAddChatMessage('[APC] ' .. usdMsg, -1)

        if totalProfit.btc > 0 or totalProfit.asc > 0 then
            addOneOffSound(0.0, 0.0, 0.0, 1133)
            cfg.stats.last_known_total_usd = (cfg.stats.btc * cfg.settings.btc_price) + (cfg.stats.asc * cfg.settings.asc_price)
            inicfg.save(cfg, cfg_name)
        end
    else
        sampAddChatMessage('[APC] Действие завершено: ' .. reasonMsg, -1)
    end
end
 
function goToNextHouse()
    -- ИСПРАВЛЕНИЕ: В режиме COOLANT не останавливаемся, даже если это локальная операция
    if isLocalOperation and collectionMode ~= "COOLANT" and collectionMode ~= "MINING" then
        stopCollection('Обработка завершена.')
        return
    end
    currentHouseIndex = currentHouseIndex + 1

    if currentHouseIndex > #collectingHouses then
        if collectionMode == "COOLANT" or collectionMode == "MINING" then
            log('Дом обработан. Ожидаю следующего диалога...')
            ignoredCards = {}
            currentCardListIndex = -1
            return
        end
        stopCollection('Обработка всех домов завершена!')
    else
        log('Перехожу к следующему дому...')
        ignoredCards = {}
        expectedDialogId = DIALOG_HOUSE_LIST_ID
        lua_thread.create(function()
            wait(1000)
            sampSendChat('/flashminer')
        end)
    end
end

 function sampev.onServerMessage(color, text)
    -- Определение места спавна для рендера
    local clean_text = text:gsub('{%x%x%x%x%x%x}', '')
    if clean_text:find("местом спавна") then
        local spawn_loc = clean_text:match("(дом%s+№%s*%d+)")
        if not spawn_loc then
            spawn_loc = clean_text:match("местом спавна.-—%s*(.+)")
        end
        
        if spawn_loc then
            if spawn_loc:sub(-1) == "." then spawn_loc = spawn_loc:sub(1, -2) end
            currentSpawnHouseName = spawn_loc
            log("Установлено место спавна: " .. currentSpawnHouseName)
        end
    end

     if not isEnabled then return end
 
    if text:find('Не флуди!') then
        log_debug('Сработал анти-флуд сервера.')
        return false
    end
    if text:find('Чтобы запустить видеокарту в работу, необходимо восстановить состояние системы охлаждения') then
        log('Ошибка запуска (нет жидкости). Пропускаю карту...')
        if currentCardListIndex ~= -1 then
            ignoredCards[currentCardListIndex] = true
        end
        expectedDialogId = DIALOG_SHELF_LIST_ID
        lastDialogTime = os.clock()
        if last_shown_dialog_id == DIALOG_CARD_ACTION_ID then safeSendDialogResponse(DIALOG_CARD_ACTION_ID, 0, 0, nil) end
        return false
    end

    if text:find('Выводить прибыль можно только целыми частями') then
        log_debug('Сервер отклонил вывод дробной прибыли.')
        return false
    end
    
    if text:find('Выберите дом с майнинг фермой') then
        return false
    end

    if text:find('%[Ошибка%]') and text:find('Жильцы дома не могут совершать такие действия') then
        log('Нет доступа к дому, пропускаю...')
         goToNextHouse()
         return false
     end
 
    local btc_amount = text:match('Вы вывели {ffffff}(%d+) BTC')
     if btc_amount then
         totalProfit.btc = totalProfit.btc + tonumber(btc_amount)
         cfg.stats.btc = cfg.stats.btc + tonumber(btc_amount)
         inicfg.save(cfg, cfg_name)
        log('Вывел: ' .. btc_amount .. ' BTC')
        expectedDialogId = DIALOG_SHELF_LIST_ID -- Указываем, что теперь ждем список карт
        lastDialogTime = os.clock()
         return false
     end
 
    local asc_amount = text:match('Вы вывели {ffffff}(%d+) ASC')
     if asc_amount then
         totalProfit.asc = totalProfit.asc + tonumber(asc_amount)
         cfg.stats.asc = cfg.stats.asc + tonumber(asc_amount)
         inicfg.save(cfg, cfg_name)
        log('Вывел: ' .. asc_amount .. ' ASC')
        expectedDialogId = DIALOG_SHELF_LIST_ID -- Указываем, что теперь ждем список карт
        lastDialogTime = os.clock()
         return false
     end
 end

 function sampev.onSendDialogResponse(id, button, listitem, input)
    if block_next_dialog_response then
        block_next_dialog_response = false
        return false
    end
end

 function sampev.onShowDialog(id, style, title, button1, button2, text)
    -- Улучшенный лог для отладки
    log_debug(string.format("Открыт диалог ID: %d (Style: %d), Заголовок: %s", id, style, title))
    last_shown_dialog_id = id

    -- Автоматический вход в подвал
    if isEnabled and id == 9989 and title:find("Выбор действия") then
        local list_index = -1
        local found_basement = false
        for line in text:gmatch("[^\r\n]+") do
            list_index = list_index + 1
            if line:find("Войти в подвал с вентиляцией") then
                log("Обнаружен вход в подвал, вхожу...")
                safeSendDialogResponse(id, 1, list_index, nil)
                -- После входа, скорее всего, откроется список видеокарт
                expectedDialogId = DIALOG_SHELF_LIST_ID 
                found_basement = true
                break
            end
        end
        if found_basement then
            return false -- Диалог обработан
        end
    end

    -- === ИСПРАВЛЕНИЕ: Обновление курса и расчет баланса (ПЕРЕМЕЩЕНО ВВЕРХ) ===
    -- Теперь этот блок срабатывает всегда первым
    if (text:find('BTC') or text:find('ASC')) then
        -- Считываем баланс игрока ПЕРЕД расчетами
        local player_btc = tonumber(((text:match('У вас есть.-(%d[%d%.,]*)%s*BTC') or "0"):gsub('[%.,]', ''))) or 0
        local player_asc = tonumber(((text:match('У вас есть.-(%d[%d%.,]*)%s*ASC') or "0"):gsub('[%.,]', ''))) or 0
        
        if player_btc > 0 then cfg.stats.current_balance_btc = player_btc end
        if player_asc > 0 then cfg.stats.current_balance_asc = player_asc end
        
        local calc_btc = (cfg.stats.current_balance_btc > 0 and cfg.stats.current_balance_btc or cfg.stats.btc) or 0
        local calc_asc = (cfg.stats.current_balance_asc > 0 and cfg.stats.current_balance_asc or cfg.stats.asc) or 0

        local old_btc_price = cfg.settings.btc_price
        local old_asc_price = cfg.settings.asc_price

        local new_btc = text:match('BTC.-%$(%d[%d%.,]*)') -- or text:match('%$(%d[%d%.,]*).-BTC')
        local new_asc = text:match('ASC.-%$(%d[%d%.,]*)') -- or text:match('%$(%d[%d%.,]*).-ASC')
        local updated = false

        if new_btc and os.clock() >= priceUpdatePausedUntil then
            local val = tonumber((new_btc:gsub('[%.,]', '')))
            if val and val > 0 then
                if val ~= old_btc_price and val < 5000000 then
                    local diff = val - old_btc_price
                    local sign = diff > 0 and "+" or ""
                    sampAddChatMessage('[APC] {28a745}Курс BTC обновлен:{FFFFFF} '..format_money(old_btc_price)..' -> '..format_money(val)..' ('..sign..format_money(diff)..')', -1)
                    cfg.settings.btc_price = val
                    btc_price_input.v = val
                    updated = true
                end
            end
        end
        if new_asc and os.clock() >= priceUpdatePausedUntil then
            local val = tonumber((new_asc:gsub('[%.,]', '')))
            if val and val > 0 then
                if val ~= old_asc_price and val < 5000000 then
                    local diff = val - old_asc_price
                    local sign = diff > 0 and "+" or ""
                    sampAddChatMessage('[APC] {28a745}Курс ASC обновлен:{FFFFFF} '..format_money(old_asc_price)..' -> '..format_money(val)..' ('..sign..format_money(diff)..')', -1)
                    cfg.settings.asc_price = val
                    asc_price_input.v = val
                    updated = true
                end
            end
        end

        -- Расчет изменения общей стоимости накоплений (из-за курса)
        local current_stats_usd = (calc_btc * cfg.settings.btc_price) + (calc_asc * cfg.settings.asc_price)
        local stats_diff = current_stats_usd - (cfg.stats.last_known_total_usd or 0)
        
        if (cfg.stats.last_known_total_usd or 0) > 0 and math.abs(stats_diff) > (current_stats_usd * 0.5) then
            local simulated_last = (calc_btc * old_btc_price) + (calc_asc * old_asc_price)
            stats_diff = current_stats_usd - simulated_last
        end

        if updated or stats_diff ~= 0 then
            if (cfg.stats.last_known_total_usd or 0) == 0 then
                cfg.stats.last_known_total_usd = current_stats_usd
                inicfg.save(cfg, cfg_name)
            elseif updated then
                inicfg.save(cfg, cfg_name)
            end
        end

        -- Отображаем инфо ТОЛЬКО в диалоге "Курс валют"
        if title:find("Курс валют") then
            local info = "\n\n{808080}[APC] "
            local has_info = false

            -- Добавляем "иди нахуй"
            if text:find('%$') then
                info = info .. "\nиди нахуй"
                has_info = true
            end
            
            if calc_btc > 0 or calc_asc > 0 then
                info = info .. "В наличии:"
                local btc_val = calc_btc * cfg.settings.btc_price
                local asc_val = calc_asc * cfg.settings.asc_price
                if calc_btc > 0 then info = info .. string.format("\n{FFFFFF}BTC: %s ({28a745}$%s{FFFFFF})", format_money(calc_btc), format_money(btc_val)) end
                if calc_asc > 0 then info = info .. string.format("\n{FFFFFF}ASC: %s ({28a745}$%s{FFFFFF})", format_money(calc_asc), format_money(asc_val)) end
                has_info = true
            end
            
            if stats_diff ~= 0 then
                local sign = stats_diff > 0 and "+" or ""
                local color = stats_diff > 0 and "{28a745}" or "{FF6060}"
                info = info .. string.format("\n{808080}Изменение общ. прибыли: %s%s$%s", color, sign, format_money(stats_diff))
                has_info = true
            end

            -- Возвращаем измененный диалог, если была добавлена информация
            if has_info then
                -- Дополнительная проверка не помешает, хотя "Курс валют" уже отсекает лишнее
                local is_custom_menu = (id == 25244 or id == DIALOG_SHELF_LIST_ID or id == DIALOG_FLASH_ID or title:find("Выберите видеокарту") or title:find("Обзор всех видеокарт") or (title:find("Стойка") and title:find("Полка")) or title:find("Вывод прибыли"))
                if not is_custom_menu then
                    return {id, style, title, button1, button2, text .. info}
                end
            end
        end
    end
    -- === КОНЕЦ БЛОКА ОБНОВЛЕНИЯ ===

    -- Авто-пополнение электроэнергии
    if cfg.settings.auto_electricity then
        local clean_title = title:gsub('{......}', '')
        
        -- Авто-обновление ID диалогов
        if clean_title:find("Электроэнергия") and text:find("Управление сч") then
             if id ~= DIALOG_ELECTRICITY_MAIN_ID then
                 log("Обновлен ID диалога электроэнергии (Меню): " .. DIALOG_ELECTRICITY_MAIN_ID .. " -> " .. id)
                 DIALOG_ELECTRICITY_MAIN_ID = id
             end
        end
        if (clean_title:find("Управление сч") or clean_title:find("Баланс домашнего сч")) then
             if id ~= DIALOG_ELECTRICITY_MANAGE_ID then
                 log("Обновлен ID диалога электроэнергии (Ввод): " .. DIALOG_ELECTRICITY_MANAGE_ID .. " -> " .. id)
                 DIALOG_ELECTRICITY_MANAGE_ID = id
             end
        end

        if id == DIALOG_ELECTRICITY_MAIN_ID and clean_title:find("Электроэнергия") then
            -- Если стиль 5 (с заголовками), то первая строка не считается индексом, начинаем с -1
            local list_index = (style == 5) and -1 or 0
            for line in text:gmatch("[^\r\n]+") do
                local clean_line = line:gsub('{......}', '')
                if clean_line:find("Управление сч") then
                    log("Авто-пополнение: Выбираю управление счётом.")
                    safeSendDialogResponse(id, 1, list_index, nil)
                    return false
                end
                list_index = list_index + 1
            end
        elseif id == DIALOG_ELECTRICITY_MANAGE_ID then
            local clean_text = text:gsub('{......}', '')
            local balance_str = clean_text:match('состояние сч.та:.-%$([%d%.,]+)') or clean_text:match('Баланс:.-%$([%d%.,]+)') or clean_text:match('%$([%d%.,]+)')
            local current = tonumber(((balance_str or "0"):gsub('[%.,]', '')))
            
            if current then
                local total_needed = cfg.settings.electricity_target - current
                
                if total_needed >= 10000 then
                    -- Если нужно больше 10кк, берем только 10кк (лимит игры)
                    local current_payment = total_needed
                    local has_more = false
                    
                    if current_payment > 10000000 then
                        current_payment = 10000000
                        has_more = true -- Флаг, что нужно будет доплатить еще
                    end

                    log("Авто-пополнение: Пополняю на " .. format_money(current_payment) .. "$")
                    
                    lua_thread.create(function()
                        wait(1000)
                        sampSendDialogResponse(id, 1, 0, tostring(current_payment))
                    end)
                else
                    log("Пополнение не требуется или сумма слишком мала.")
                    safeSendDialogResponse(id, 0, 0, nil)
                end
                return false
            end
        end
    end

    -- NEW: Авто-обновление ID диалогов (если сервер их меняет)
    if title:find("Стойка") and title:find("Полка") then
        if id ~= DIALOG_CARD_ACTION_ID then
            log("Обновлен ID диалога действий: " .. DIALOG_CARD_ACTION_ID .. " -> " .. id)
            if expectedDialogId == DIALOG_CARD_ACTION_ID then
                expectedDialogId = id
            end
            DIALOG_CARD_ACTION_ID = id
        end
    end

    if title:find("Вывод прибыли") then
        if id ~= DIALOG_WITHDRAW_ID then
            log("Обновлен ID диалога вывода: " .. DIALOG_WITHDRAW_ID .. " -> " .. id)
            if expectedDialogId == DIALOG_WITHDRAW_ID then
                expectedDialogId = id
            end
            DIALOG_WITHDRAW_ID = id
        end
    end

    if title:find("Выбор жидкости") then
        if id ~= DIALOG_FLUID_ID then
            log("Обновлен ID диалога жидкости: " .. DIALOG_FLUID_ID .. " -> " .. id)
            if expectedDialogId == DIALOG_FLUID_ID then
                expectedDialogId = id
            end
            DIALOG_FLUID_ID = id
        end
    end

    -- NEW: House scanning for main menu
    if id == DIALOG_HOUSE_LIST_ID and is_scanning_houses_for_menu then
        log('Сканирую дома для меню...')
        house_list_for_menu = {}
        local listboxIndex = -1
        for line in text:gmatch("[^\r\n]+") do
            local clean_line = line:gsub('{......}', '')
            local houseName = clean_line:match('%[%d+%] (Дом №%d+)')
            if houseName then
                table.insert(house_list_for_menu, { name = houseName, index = listboxIndex })
            end
            listboxIndex = listboxIndex + 1
        end
        log('Найдено ' .. #house_list_for_menu .. ' домов.')
        saveHouses()
        is_scanning_houses_for_menu = false
        sampSendDialogResponse(id, 0, 0, nil) -- Close the dialog
        return false
    end

    -- NEW: Custom menu for cards list OR Automation
    -- Убрал "Обзор всех видеокарт", чтобы на ID 0 не открывалось меню
    if id == 25244 or id == DIALOG_SHELF_LIST_ID or id == DIALOG_FLASH_ID or title:find("Выберите видеокарту") then
        -- Авто-обновление ID диалога (как в MiningTool), если сервер сменил ID
        if id ~= DIALOG_SHELF_LIST_ID and id ~= DIALOG_FLASH_ID and id ~= 0 and id ~= 27016 and id ~= 27224 then
            log_debug("Обнаружен новый ID диалога видеокарт: " .. id)
            DIALOG_SHELF_LIST_ID = id
        end

        -- Всегда парсим данные, чтобы окно обновлялось и не закрывалось
        custom_cards_data = {}
        current_house_for_custom_menu = title
        local lines = {}
        for line in text:gmatch("[^\r\n]+") do table.insert(lines, line) end
        
        if #lines > 1 then
            for i = 2, #lines do
                local cells = {}
                for cell in lines[i]:gmatch("([^\t]+)") do table.insert(cells, cell) end
                if #cells >= 4 then 
                    local amount = tonumber((cells[2]:match('([%d%.]+)'))) or 0
                    local currency = cells[2]:find('ASC') and 'ASC' or 'BTC'
                    local level = tonumber((cells[3]:match('(%d+)'))) or 0
                    local coolant = tonumber((cells[4]:match('([%d%.]+)'))) or 0
                    
                    table.insert(custom_cards_data, { 
                        shelf = cells[1], profit_text = cells[2], level_text = cells[3], coolant_text = cells[4],
                        amount = amount,
                        currency = currency,
                        level = level,
                        coolant = coolant,
                        original_line = i - 2 
                    }) 
                end
            end
        end

        if isEnabled then 
            -- Если автоматизация запущена, нам не нужно повторно открывать /flashminer
            came_from_flashminer_dialog = false

            if isLocalOperation then custom_cards_window.v = true end
            -- Automation logic
            log_debug('Анализирую список видеокарт (Режим: '..collectionMode..')...')
            local cardToCollectIndex = -1
            local cardProfit = 0
            local listboxIndex = -2
            
            for line in text:gmatch("[^\r\n]+") do
                local clean_line = line:gsub('{......}', '')
                listboxIndex = listboxIndex + 1
                if listboxIndex >= 0 and not ignoredCards[listboxIndex] then
                    if collectionMode == "PROFIT" then
                        local amount_str = clean_line:match('([%d%.,]+)%s+BTC') or clean_line:match('([%d%.,]+)%s+ASC')
                        local amount = amount_str and tonumber((amount_str:gsub(',', '.'))) or 0
                        
                        if amount >= 1 then
                            cardToCollectIndex = listboxIndex
                            currentCardActionType = "PROFIT"
                            cardProfit = amount
                            log_debug('Найдена прибыль на карте ' .. listboxIndex .. ': ' .. amount)
                            break
                        elseif clean_line:find("Выключена") or clean_line:find("Не работает") or clean_line:find("На паузе") then
                            cardToCollectIndex = listboxIndex
                            currentCardActionType = "START"
                            log_debug('Карта ' .. listboxIndex .. ' выключена, включаю...')
                            break
                        else
                            -- Карта работает и прибыли >= 1 нет, помечаем как обработанную и идем дальше по списку
                            ignoredCards[listboxIndex] = true
                        end
                    elseif collectionMode == "START" then
                        if clean_line:find("Выключена") or clean_line:find("Не работает") or clean_line:find("На паузе") then
                            cardToCollectIndex = listboxIndex
                            log_debug('Найдена выключенная карта на строке ' .. listboxIndex)
                            break
                        else
                            ignoredCards[listboxIndex] = true
                        end
                    elseif collectionMode == "STOP" then
                        if clean_line:find("Включена") or clean_line:find("Работает") then
                            cardToCollectIndex = listboxIndex
                            log_debug('Найдена работающая карта на строке ' .. listboxIndex)
                            break
                        else
                            ignoredCards[listboxIndex] = true
                        end
                    elseif collectionMode == "COOLANT" or collectionMode == "MINING" then
                        local coolant_str = clean_line:match('(%d+)[%.]?%d*%%')
                        if coolant_str then
                            local coolant = tonumber(coolant_str)
                            if coolant and coolant < cfg.settings.coolant_threshold and coolant <= 50 then -- Заливаем если меньше порога и <= 50%
                                cardToCollectIndex = listboxIndex
                                currentCardActionType = "FILL"
                                log_debug('Найдена карта с низким охлаждением ('..coolant..'%) на строке ' .. listboxIndex)
                                break
                            end
                        end
                        -- Включаем карту ТОЛЬКО в режиме MINING
                        if collectionMode == "MINING" then
                            if clean_line:find("Выключена") or clean_line:find("Не работает") or clean_line:find("На паузе") then
                                cardToCollectIndex = listboxIndex
                                currentCardActionType = "START"
                                log_debug('Найдена выключенная карта на строке ' .. listboxIndex .. ' (Включение)')
                                break
                            elseif not currentCardActionType then
                                ignoredCards[listboxIndex] = true
                            end
                        end
                    end
                end
            end
    
            if cardToCollectIndex ~= -1 then
                currentCardListIndex = cardToCollectIndex
                currentCardProfit = cardProfit
                log('Обрабатываю карту...')
                expectedDialogId = DIALOG_CARD_ACTION_ID
                safeSendDialogResponse(id, 1, cardToCollectIndex, nil)
            else
                log('В этом доме больше нечего обрабатывать.')
                goToNextHouse()
                if isEnabled and (collectionMode == "COOLANT" or collectionMode == "MINING") then
                    custom_cards_window.v = true -- Показываем меню, чтобы было видно статус
                end
            end
            return false -- Hide original dialog
        else
            -- Custom menu logic
            came_from_flashminer_dialog = true -- Пользователь вручную открыл это из /flashminer
            log_debug('Перехват диалога '..id..' для красивого меню.')
            custom_cards_window.v = true
            return false -- Hide original dialog
        end
    end

    -- === ИСПРАВЛЕНИЕ: Убран преждевременный return. Логика автоматизации работает только если isEnabled ===
    if isEnabled then
        lastDialogTime = os.clock()

        -- Защита от случайных диалогов
         if expectedDialogId and id ~= expectedDialogId then
             -- Если мы ждали список домов, но сразу открылась полка/флешка (значит дом один или юзаем флешку)
             if expectedDialogId == DIALOG_HOUSE_LIST_ID and (id == DIALOG_SHELF_LIST_ID or id == DIALOG_FLASH_ID) then
                 log('Сразу открыт список видеокарт (один дом?).')
                 expectedDialogId = id -- Принимаем этот диалог
             -- Если мы ждали полку, а открылась флешка (или наоборот) - это нормально, ID могут меняться
             elseif (expectedDialogId == DIALOG_SHELF_LIST_ID or expectedDialogId == DIALOG_FLASH_ID) and (id == DIALOG_SHELF_LIST_ID or id == DIALOG_FLASH_ID) then
                 expectedDialogId = id
         
             elseif expectedDialogId == DIALOG_CARD_ACTION_ID and (id == DIALOG_SHELF_LIST_ID or id == DIALOG_FLASH_ID) then
                log('Не удалось открыть меню карты. Пропускаю карту.')
                 if currentCardListIndex ~= -1 then ignoredCards[currentCardListIndex] = true end
                expectedDialogId = DIALOG_SHELF_LIST_ID
             elseif expectedDialogId == DIALOG_SHELF_LIST_ID and id == DIALOG_CARD_ACTION_ID then
                log_debug('Меню действий открылось не вовремя. Закрываю.')
                expectedDialogId = DIALOG_SHELF_LIST_ID
                safeSendDialogResponse(id, 0, 0, nil)
                 return false
            elseif expectedDialogId == DIALOG_WITHDRAW_ID and id == DIALOG_CARD_ACTION_ID then
                log_debug('Меню действий вместо подтверждения. Возвращаюсь к списку.')
                expectedDialogId = DIALOG_SHELF_LIST_ID
                safeSendDialogResponse(id, 0, 0, nil) -- Закрываем меню карты, чтобы вернуться к списку
                return false
            end
 
             if id == DIALOG_HOUSE_LIST_ID then
                log('Неожиданный возврат к списку домов. Перехожу к следующему.')
                 currentHouseIndex = currentHouseIndex + 1
                 expectedDialogId = DIALOG_HOUSE_LIST_ID
             else
                log_debug('Игнорирую неожиданный диалог (ID: '..id..'). Ожидался: '..tostring(expectedDialogId))
                 if id == DIALOG_HOUSE_LIST_ID or id == DIALOG_SHELF_LIST_ID or id == DIALOG_FLASH_ID or id == DIALOG_CARD_ACTION_ID or id == DIALOG_WITHDRAW_ID or id == DIALOG_FLUID_ID then
                     return false
                 end
                 return
             end
         end
     
        -- Обработка списка домов
         if id == DIALOG_HOUSE_LIST_ID then
             if #collectingHouses == 0 then
                log_debug('Сканирую список домов...')
                 local listboxIndex = -1
                 for line in text:gmatch("[^\r\n]+") do
                    local clean_line = line:gsub('{......}', '')
                    local houseName = clean_line:match('%[%d+%] (Дом №%d+)')
                     if houseName then
                         table.insert(collectingHouses, { name = houseName, index = listboxIndex })
                     end
                     listboxIndex = listboxIndex + 1
                 end
 
                 if #collectingHouses > 0 then
                    log('Найдено домов: ' .. #collectingHouses .. '. Начинаю обход.')
                     currentHouseIndex = 1
                 else
                    stopCollection('Дома с майнинг-фермами не найдены.')
                     return false
                 end
             end
 
             local house = collectingHouses[currentHouseIndex]
             if house then
                log('Захожу в ' .. house.name)
                 ignoredCards = {}
                 expectedDialogId = DIALOG_SHELF_LIST_ID
                 safeSendDialogResponse(id, 1, house.index, nil)
             else
                stopCollection('Ошибка: не удалось найти следующий дом.')
             end
             return false
         end
     
        -- Работа с действиями над картой
         if id == DIALOG_CARD_ACTION_ID then
            log_debug('Открыто меню действий с картой.')
            
            local action_line = -1
            local action_type = nil
            local list_index = 0
            
            for line in text:gmatch("[^\r\n]+") do
                local clean_line = line:gsub('{......}', '')
                if collectionMode == "PROFIT" then
                    if currentCardActionType == "PROFIT" and clean_line:find("Забрать прибыль") then
                        action_line = list_index; action_type = "PROFIT"; break
                    elseif currentCardActionType == "START" and (clean_line:find("Запустить") or clean_line:find("Включить")) then
                        action_line = list_index; action_type = "START"; break
                    end
                elseif collectionMode == "START" and (clean_line:find("Запустить") or clean_line:find("Включить")) then 
                    action_line = list_index; action_type = "START"; break
                elseif collectionMode == "STOP" and (clean_line:find("Остановить") or clean_line:find("Выключить")) then 
                    action_line = list_index; action_type = "STOP"; break
                elseif collectionMode == "COOLANT" or collectionMode == "MINING" then
                    if currentCardActionType == "FILL" then
                        if clean_line:find("Залить охлаждающую") then 
                            action_line = list_index; action_type = "FILL"; break
                        end
                    elseif currentCardActionType == "START" then
                        if clean_line:find("Запустить") or clean_line:find("Включить") then
                            action_line = list_index; action_type = "START"; break
                        end
                    else
                        if clean_line:find("Залить охлаждающую") then 
                            action_line = list_index; action_type = "FILL"; break
                        elseif (clean_line:find("Запустить") or clean_line:find("Включить")) and action_line == -1 then
                            action_line = list_index; action_type = "START"
                        end
                    end
                end
                list_index = list_index + 1
            end

             if action_line ~= -1 then
                log('Выполняю действие: ' .. (action_type or collectionMode))
                 if action_type == "FILL" then
                     expectedDialogId = DIALOG_FLUID_ID
                 elseif action_type == "PROFIT" then
                     expectedDialogId = DIALOG_WITHDRAW_ID
                 else
                     expectedDialogId = last_shown_dialog_id -- Возвращаемся в тот диалог, откуда пришли
                 end
                 safeSendDialogResponse(id, 1, action_line, nil)
             else
                log_debug('Нужное действие не найдено. Пропускаю карту.')
                 if currentCardListIndex ~= -1 then
                     ignoredCards[currentCardListIndex] = true
                 end
                 expectedDialogId = last_shown_dialog_id
                 safeSendDialogResponse(id, 0, 0, nil)
             end
             return false
         end
     
        -- Диалог подтверждения вывода
        if id == DIALOG_WITHDRAW_ID then
             local profit_amount = math.floor(currentCardProfit)
            log_debug('Подтверждаю вывод прибыли: ' .. profit_amount .. ' BTC')
             expectedDialogId = last_shown_dialog_id > 0 and last_shown_dialog_id or DIALOG_SHELF_LIST_ID
             safeSendDialogResponse(id, 1, 0, nil)
             return false
        end

        -- Диалог выбора жидкости
        if id == DIALOG_FLUID_ID then
            log_debug('Выбор жидкости...')
            
            local fluidIndex = -1
            local list_index = (style == 5) and -1 or 0
            
            for line in text:gmatch("[^\r\n]+") do
                local clean_line = line:gsub('{......}', '')
                if list_index >= 0 then
                    if clean_line:find("Охлаждающая жидкость") then
                        local qty = tonumber((clean_line:match("%[%s*(%d+)")))
                        if qty and qty > 0 then
                            fluidIndex = list_index
                            log_debug("Выбрана жидкость: " .. clean_line .. " (Индекс: " .. fluidIndex .. ")")
                            break
                        end
                    end
                end
                list_index = list_index + 1
            end

            if fluidIndex == -1 then
                sampAddChatMessage("[APC] {FF0000}Уведомление: Охлаждающая жидкость закончилась! Сбор остановлен.", -1)
                stopCollection("Нет жидкости")
                safeSendDialogResponse(id, 0, 0, nil)
                return false
            end

            -- Добавляем карту в игнор, чтобы перейти к следующей
            -- ИСПРАВЛЕНИЕ: В режиме COOLANT не игнорируем карту сразу, чтобы можно было залить жидкость повторно (если не достигнут порог)
            if currentCardListIndex ~= -1 and collectionMode ~= "COOLANT" and collectionMode ~= "MINING" then
                ignoredCards[currentCardListIndex] = true
            end

            expectedDialogId = DIALOG_SHELF_LIST_ID
            safeSendDialogResponse(id, 1, fluidIndex, nil)
            return false
        end
    end
    -- === КОНЕЦ БЛОКА isEnabled ===

    -- Обработка ручных действий (когда нажали кнопку в меню)
    if pending_card_action then
        if id == DIALOG_CARD_ACTION_ID then
            local action_found = false
            local list_index = 0
            for line in text:gmatch("[^\r\n]+") do
                local clean_line = line:gsub('{......}', '')
                if pending_card_action == "TOGGLE" then
                    if clean_line:find("Запустить") or clean_line:find("Остановить") or clean_line:find("Включить") or clean_line:find("Выключить") then
                        action_found = true
                        break
                    end
                elseif pending_card_action == "PROFIT" and clean_line:find("Забрать прибыль") then
                    action_found = true
                    break
                elseif pending_card_action == "COOLANT" and clean_line:find("Залить охлаждающую") then
                    action_found = true
                    break
                end
                list_index = list_index + 1
            end

            if action_found then
                sampSendDialogResponse(id, 1, list_index, nil)
            else
                sampSendDialogResponse(id, 0, 0, nil) -- Закрыть, если действие недоступно
                pending_card_action = nil
            end
            return false
        elseif id == DIALOG_WITHDRAW_ID and pending_card_action == "PROFIT" then
            sampSendDialogResponse(id, 1, 0, nil) -- Подтвердить вывод
            pending_card_action = nil
            return false
        elseif id == DIALOG_FLUID_ID and pending_card_action == "COOLANT" then
            sampSendDialogResponse(id, 1, 0, nil) -- Выбрать первую жидкость
            pending_card_action = nil
            return false
        end
    end
end

 function sampev.onCloseDialog(id, button, listitem, input)
    last_shown_dialog_id = -1
 end

function startLocalAutomation(mode)
    local targetIndex = -1
    currentCardActionType = nil
    for _, card in ipairs(custom_cards_data) do
        local shelf_clean = tostring(card.shelf):gsub('{......}', '')
        local is_off = shelf_clean:find("Выключена") or shelf_clean:find("На паузе") or shelf_clean:find("Не работает")

        if mode == "COOLANT" or mode == "MINING" then
            if card.coolant < cfg.settings.coolant_threshold and card.coolant <= 50 then 
                targetIndex = card.original_line; 
                currentCardActionType = "FILL"
                break 
            end
            if mode == "MINING" then
                if is_off then
                    targetIndex = card.original_line; 
                    currentCardActionType = "START"
                    break
                end
            end
        elseif mode == "PROFIT" then
            if is_off then
                targetIndex = card.original_line
                currentCardActionType = "START"
                break
            elseif card.amount >= 1 then
                targetIndex = card.original_line
                currentCardActionType = "PROFIT"
                break
            end
        elseif mode == "START" then
            if card.shelf:find("Выключена") or card.shelf:find("На паузе") or card.shelf:find("Не работает") then targetIndex = card.original_line; break end
        elseif mode == "STOP" then
            if card.shelf:find("Включена") or card.shelf:find("Работает") then targetIndex = card.original_line; break end
        end
    end

    if targetIndex ~= -1 then
        isEnabled = true
        isLocalOperation = true
        collectionMode = mode
        collectingHouses = {} 
        currentHouseIndex = 0
        totalProfit = { btc = 0, asc = 0 }
        lastDialogTime = os.clock()
        expectedDialogId = DIALOG_CARD_ACTION_ID
        ignoredCards = {} -- Очищаем список игнора при новом запуске
        currentCardListIndex = targetIndex -- Запоминаем текущую карту сразу
        
        -- Отправляем ответ в тот диалог, который сейчас открыт (Флешка или Полка)
        sampSendDialogResponse(last_shown_dialog_id > 0 and last_shown_dialog_id or DIALOG_SHELF_LIST_ID, 1, targetIndex, nil)
        log("Запуск локальной автоматизации (" .. mode .. ")")
    else
        sampAddChatMessage("[APC] Нет подходящих видеокарт.", -1)
    end
end

local function safe_u8(text)
    local status, result = pcall(u8, text)
    if status then return result end
    return "..."
end

function HelpSidebarButton(icon, label, tab_idx)
    local is_active = (active_beta_tab == tab_idx)
    -- Неоновый фиолетовый для активной кнопки, серый для неактивной
    local icon_color = is_active and imgui.ImVec4(0.60, 0.20, 1.00, 1.00) or imgui.ImVec4(0.4, 0.4, 0.4, 1.0)
    
    imgui.PushStyleColor(imgui.Col.Text, icon_color)
    imgui.SetCursorPosX(10)
    if imgui.Button(icon .. "##" .. label, imgui.ImVec2(50, 50)) then
        active_beta_tab = tab_idx
    end
    imgui.PopStyleColor()
    
    if imgui.IsItemHovered() then
        imgui.BeginTooltip()
        imgui.Text(u8(label))
        imgui.EndTooltip()
    end
    imgui.Spacing()
end

function drawBetaWindow()
    local sw, sh = getScreenResolution()
    imgui.PushStyleVar(imgui.StyleVar.WindowRounding, 12.0)
    imgui.PushStyleVar(imgui.StyleVar.ChildWindowRounding, 10.0)
    imgui.PushStyleVar(imgui.StyleVar.FrameRounding, 6.0)
    
    imgui.PushStyleColor(imgui.Col.WindowBg, imgui.ImVec4(0.07, 0.07, 0.09, 1.00))
    imgui.PushStyleColor(imgui.Col.Border, imgui.ImVec4(0.12, 0.12, 0.15, 1.00))
    imgui.PushStyleColor(imgui.Col.ChildWindowBg, imgui.ImVec4(0.09, 0.09, 0.12, 1.00))
    
    imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(750, 500), imgui.Cond.FirstUseEver)
    
    if imgui.Begin('AutoProfitCollector ##BETA', window, imgui.WindowFlags.NoCollapse + imgui.WindowFlags.NoTitleBar + imgui.WindowFlags.NoResize) then
        -- --- SIDEBAR (Слева) ---
        imgui.BeginChild("Sidebar", imgui.ImVec2(70, 0), true)
            imgui.Spacing()
            imgui.SetCursorPosX(18)
            imgui.TextColored(imgui.ImVec4(0.6, 0.2, 1.0, 1.0), "APC")
            imgui.Separator()
            
            imgui.SetCursorPosY(60)
            HelpSidebarButton(fa.ICON_FA_CHART_LINE, "Статистика", 1)
            HelpSidebarButton(fa.ICON_FA_HOME, "Список домов", 2)
            HelpSidebarButton(fa.ICON_FA_SLIDERS_H, "Настройки", 3)
            HelpSidebarButton(fa.ICON_FA_ALIGN_LEFT, "Логи", 4)
            
            imgui.SetCursorPosY(imgui.GetWindowHeight() - 60)
            imgui.PushStyleColor(imgui.Col.Text, imgui.ImVec4(1, 0.3, 0.3, 1))
            if imgui.Button(fa.ICON_FA_POWER_OFF .. "##exit", imgui.ImVec2(50, 50)) then
                cfg.settings.use_beta_ui = false
                use_beta_ui_checkbox.v = false
                inicfg.save(cfg, cfg_name)
            end
            imgui.PopStyleColor()
        imgui.EndChild()
        
        imgui.SameLine()
        
        -- --- MAIN CONTENT (Справа) ---
        imgui.BeginChild("ContentArea", imgui.ImVec2(0, 0), false)
            imgui.SetCursorPos(imgui.ImVec2(15, 15))
            local titles = {u8"Дашборд статистики", u8"Управление домами", u8"Конфигурация бота", u8"Журнал действий"}
            imgui.TextColored(imgui.ImVec4(0.6, 0.2, 1.0, 1.0), titles[active_beta_tab])
            
            imgui.SameLine(imgui.GetWindowWidth() - 40)
            if imgui.Button("X##close_beta", imgui.ImVec2(25, 25)) then window.v = false end
            
            imgui.SetCursorPosY(45)
            imgui.Separator()
            imgui.Spacing()
            
            if active_beta_tab == 1 then
                imgui.Columns(2, "Stats", false)
                imgui.BeginChild("BTC", imgui.ImVec2(0, 80), true)
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), "BITCOIN (BTC)")
                    imgui.Text(u8"Собрано: " .. cfg.stats.btc)
                    imgui.TextColored(imgui.ImVec4(0.4, 1, 0.4, 1), "$" .. format_money(cfg.stats.btc * cfg.settings.btc_price))
                imgui.EndChild()
                imgui.NextColumn()
                imgui.BeginChild("ASC", imgui.ImVec2(0, 80), true)
                    imgui.TextColored(imgui.ImVec4(0.6, 0.4, 1, 1), "ASCOIN (ASC)")
                    imgui.Text(u8"Собрано: " .. cfg.stats.asc)
                    imgui.TextColored(imgui.ImVec4(0.4, 1, 0.4, 1), "$" .. format_money(cfg.stats.asc * cfg.settings.asc_price))
                imgui.EndChild()
                imgui.Columns(1)
                
                imgui.BeginChild("Actions", imgui.ImVec2(0, 150), true)
                    imgui.Text(u8"Быстрые действия")
                    imgui.Separator()
                    if imgui.Button(u8"СОБРАТЬ ВСЁ", imgui.ImVec2(200, 40)) then startCollection("PROFIT") end
                    imgui.SameLine()
                    if imgui.Button(u8"МАЙНИНГ МОД", imgui.ImVec2(200, 40)) then startCollection("MINING") end
                    imgui.Text(u8"Статус: ")
                    imgui.SameLine()
                    imgui.TextColored(isEnabled and imgui.ImVec4(0,1,0,1) or imgui.ImVec4(1,0,0,1), isEnabled and u8"АКТИВЕН" or u8"ПАУЗА")
                imgui.EndChild()
            elseif active_beta_tab == 2 then
                if imgui.Button(u8"Обновить список", imgui.ImVec2(150, 30)) then is_scanning_houses_for_menu = true; sampSendChat('/flashminer') end
                imgui.BeginChild("Grid", imgui.ImVec2(0, 0), true)
                local btn_w = (imgui.GetContentRegionAvail().x / 3) - 10
                for i, house in ipairs(house_list_for_menu) do
                    if imgui.Button(u8(house.name) .. "##" .. i, imgui.ImVec2(btn_w, 45)) then
                        window.v = false
                        lua_thread.create(function()
                            sampSendChat('/flashminer')
                            wait(1500)
                            if last_shown_dialog_id == DIALOG_HOUSE_LIST_ID then
                                sampSendDialogResponse(DIALOG_HOUSE_LIST_ID, 1, house.index, nil)
                                block_next_dialog_response = true
                                sampCloseCurrentDialogWithButton(0)
                            end
                        end)
                    end
                    if i % 3 ~= 0 then imgui.SameLine() end
                end
                imgui.EndChild()
            elseif active_beta_tab == 3 then
                imgui.PushItemWidth(250)
                if imgui.SliderInt(u8'Скорость работы (мс)', delay, 0, 100) then cfg.settings.delay = delay.v; inicfg.save(cfg, cfg_name) end
                if imgui.InputInt(u8'Курс Bitcoin', btc_price_input) then cfg.settings.btc_price = btc_price_input.v; inicfg.save(cfg, cfg_name) end
                if imgui.Checkbox(u8'Авто-оплата электричества', auto_electricity_checkbox) then cfg.settings.auto_electricity = auto_electricity_checkbox.v; inicfg.save(cfg, cfg_name) end
                if imgui.SliderInt(u8'Порог жидкости (%)', coolant_threshold_input, 1, 99) then cfg.settings.coolant_threshold = coolant_threshold_input.v; inicfg.save(cfg, cfg_name) end
                imgui.PopItemWidth()
            elseif active_beta_tab == 4 then
                imgui.BeginChild("Logs", imgui.ImVec2(0, 0), true)
                for _, text in ipairs(gui_logs) do imgui.TextWrapped(safe_u8(text:gsub('{......}', ''))) end
                if should_scroll_log then imgui.SetScrollHere(1.0); should_scroll_log = false end
                imgui.EndChild()
            end
        imgui.EndChild()
        imgui.End() -- End of Window
    end
    imgui.PopStyleColor()
    imgui.PopStyleColor()
    imgui.PopStyleColor()
    imgui.PopStyleVar()
    imgui.PopStyleVar()
    imgui.PopStyleVar()
end

function imgui.OnDrawFrame()
    if window.v and cfg.settings.use_beta_ui then
        drawBetaWindow()
    elseif window.v then
        if not window_was_open_before then loadHouses(); window_was_open_before = true end
        local sw, sh = getScreenResolution()
        imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
        imgui.SetNextWindowSize(imgui.ImVec2(600, 500), imgui.Cond.FirstUseEver)
        imgui.Begin(u8'AutoProfitCollector v1.3', window, imgui.WindowFlags.NoCollapse)
        
        local is_tab1 = active_tab == 1
        if is_tab1 then imgui.PushStyleColor(imgui.Col.Button, imgui.GetStyle().Colors[imgui.Col.ButtonActive]) end
        if imgui.Button(u8'Управление', imgui.ImVec2(190, 25)) then active_tab = 1 end
        if is_tab1 then imgui.PopStyleColor() end
        imgui.SameLine()
        local is_tab2 = active_tab == 2
        if is_tab2 then imgui.PushStyleColor(imgui.Col.Button, imgui.GetStyle().Colors[imgui.Col.ButtonActive]) end
        if imgui.Button(u8'Настройки', imgui.ImVec2(190, 25)) then active_tab = 2 end
        if is_tab2 then imgui.PopStyleColor() end
        imgui.SameLine()
        local is_tab3 = active_tab == 3
        if is_tab3 then imgui.PushStyleColor(imgui.Col.Button, imgui.GetStyle().Colors[imgui.Col.ButtonActive]) end
        if imgui.Button(u8'Лог', imgui.ImVec2(190, 25)) then active_tab = 3 end
        if is_tab3 then imgui.PopStyleColor() end
        imgui.Separator()

        if active_tab == 1 then
                if isEnabled then
                    imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), u8'Статус: Работает ('..collectionMode..')')
                    if imgui.Button(u8'Остановить сбор', imgui.ImVec2(imgui.GetContentRegionAvail().x, 25)) then stopCollection() end
                else
                    imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), u8'Статус: Остановлен')
                    if imgui.Button(u8'Начать сбор прибыли', imgui.ImVec2(imgui.GetContentRegionAvail().x, 25)) then startCollection("PROFIT") end
                end
                imgui.Separator()
                imgui.Text(u8"Глобальные действия:")
                if imgui.Button(u8"Включить все видеокарты", imgui.ImVec2(imgui.GetContentRegionAvail().x, 25)) then
                    startCollection("START")
                end
                if imgui.Button(u8"Выключить все видеокарты", imgui.ImVec2(imgui.GetContentRegionAvail().x, 25)) then
                    startCollection("STOP")
                end
                if imgui.Button(u8"Залить жидкость и включить (Майнинг)", imgui.ImVec2(imgui.GetContentRegionAvail().x, 25)) then
                    startCollection("MINING")
                end
                imgui.Separator()
                imgui.Text(u8"Список домов:")
                if imgui.Button(u8"Обновить список домов") then
                    is_scanning_houses_for_menu = true
                    sampSendChat('/flashminer')
                end
                imgui.BeginChild("HouseListChild", imgui.ImVec2(-1, -1), true)
                if #house_list_for_menu == 0 then
                    imgui.Text(u8"Список пуст. Нажмите 'Обновить'.")
                else
                    for _, house in ipairs(house_list_for_menu) do
                        if type(house) == 'table' and house.name then
                            if imgui.Selectable(u8(house.name)) then
                                log("Открываю " .. house.name)
                                window.v = false
                                lua_thread.create(function()
                                    sampSendChat('/flashminer')
                                    wait(1500)
                                    if sampIsDialogActive() and last_shown_dialog_id == DIALOG_HOUSE_LIST_ID then
                                        sampSendDialogResponse(DIALOG_HOUSE_LIST_ID, 1, house.index, nil)
                                        block_next_dialog_response = true -- Блокируем пакет ответа от закрытия
                                        sampCloseCurrentDialogWithButton(0) -- Визуально закрываем старый диалог
                                    end
                                end)
                            end
                        else
                            imgui.TextDisabled(u8"Ошибка в данных дома")
                        end
                    end
                end
                imgui.EndChild()
        elseif active_tab == 2 then
                if imgui.SliderInt(u8'Задержка (мс)', delay, 0, 50) then
                    cfg.settings.delay = delay.v
                    inicfg.save(cfg, cfg_name)
                end
                if imgui.InputInt(u8'Курс BTC ($)', btc_price_input) then
                    cfg.settings.btc_price = btc_price_input.v
                    inicfg.save(cfg, cfg_name)
                end
                if imgui.InputInt(u8'Курс ASC ($)', asc_price_input) then
                    cfg.settings.asc_price = asc_price_input.v
                    inicfg.save(cfg, cfg_name)
                end
                imgui.Separator()
                if imgui.Checkbox(u8'Использовать Beta UI (Новый дизайн)', use_beta_ui_checkbox) then
                    cfg.settings.use_beta_ui = use_beta_ui_checkbox.v
                    inicfg.save(cfg, cfg_name)
                end
                imgui.Separator()
                imgui.Text(u8'Авто-пополнение электроэнергии:')
                if imgui.Checkbox(u8'Включить авто-пополнение', auto_electricity_checkbox) then
                    cfg.settings.auto_electricity = auto_electricity_checkbox.v
                    inicfg.save(cfg, cfg_name)
                end
                if imgui.InputInt(u8'Целевой баланс ($)', electricity_target_input) then
                    if electricity_target_input.v < 0 then electricity_target_input.v = 0 end
                    if electricity_target_input.v > 19999999 then electricity_target_input.v = 19999999 end
                    cfg.settings.electricity_target = electricity_target_input.v
                    inicfg.save(cfg, cfg_name)
                end
                if imgui.SliderInt(u8'Порог заливки жидкости (%)', coolant_threshold_input, 1, 100) then
                    cfg.settings.coolant_threshold = coolant_threshold_input.v
                    inicfg.save(cfg, cfg_name)
                end
                imgui.Separator()
                imgui.Text(u8'Настройки Рендера:')
                if imgui.Checkbox(u8'Включить инфо на экране', render_enabled) then
                    cfg.render.enabled = render_enabled.v
                    inicfg.save(cfg, cfg_name)
                end
                if imgui.SliderInt(u8'Позиция X', render_pos_x, 0, 2000) or imgui.SliderInt(u8'Позиция Y', render_pos_y, 0, 2000) then
                    cfg.render.posX = render_pos_x.v
                    cfg.render.posY = render_pos_y.v
                    inicfg.save(cfg, cfg_name)
                end
                imgui.Separator()
                imgui.Text(u8'Статистика (Общая):')
                imgui.Text(u8'Всего BTC: ' .. cfg.stats.btc)
                imgui.Text(u8'Всего ASC: ' .. cfg.stats.asc)
        elseif active_tab == 3 then

                imgui.Text(u8'Лог действий:')
                if imgui.Button(u8'Копировать лог') then
                    local full_log = table.concat(gui_logs, '\n')
                    imgui.SetClipboardText(u8(full_log))
                    log('Лог скопирован в буфер обмена.')
                end
                imgui.SameLine()
                if imgui.Button(u8'Открыть лог разработчика') then log_window.v = not log_window.v end
                imgui.BeginChild('Logs', imgui.ImVec2(-1, -1), true)
                for _, text in ipairs(gui_logs) do
                    if text then
                        imgui.TextWrapped(safe_u8(tostring(text):gsub('{......}', '')))
                    end
                end
                if should_scroll_log then imgui.SetScrollHere(1.0); should_scroll_log = false end
                imgui.EndChild()
        end
        imgui.End()
    else
        window_was_open_before = false
    end

    if custom_cards_window.v then
        custom_cards_window_was_open = true
        local sw, sh = getScreenResolution()
        imgui.SetNextWindowPos(imgui.ImVec2(sw / 2, sh / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
        imgui.SetNextWindowSize(imgui.ImVec2(1000, 600), imgui.Cond.FirstUseEver)
        
        -- Подсчет общей прибыли в доме для заголовка
        local total_house_btc = 0
        local total_house_asc = 0
        if custom_cards_data then
            for _, c in ipairs(custom_cards_data) do
                if c.currency == 'ASC' then total_house_asc = total_house_asc + c.amount
                else total_house_btc = total_house_btc + c.amount end
            end
        end

        imgui.Begin(u8("Видеокарты: " .. (current_house_for_custom_menu or "")), custom_cards_window)
        
        -- Красивая шапка со статистикой
        imgui.BeginGroup()
            imgui.Text(u8"Всего в доме:"); imgui.SameLine()
            imgui.TextColored(imgui.ImVec4(1, 0.84, 0, 1), string.format("%.4f BTC", total_house_btc)); imgui.SameLine()
            imgui.TextDisabled("|"); imgui.SameLine()
            imgui.TextColored(imgui.ImVec4(0.6, 0.4, 1, 1), string.format("%.4f ASC", total_house_asc))
        imgui.EndGroup()
        imgui.Separator()

        -- Разделение на две колонки: Слева инфо, Справа кнопки
        imgui.Columns(2, "MainLayout", false)
        imgui.SetColumnOffset(1, imgui.GetWindowWidth() - 220) -- Кнопки занимают 220 пикселей справа

        -- Список карт в отдельном скролле
        imgui.BeginChild("CardsList", imgui.ImVec2(0, 0), true)
        imgui.Columns(4, "CardsTable", true)
        imgui.Separator()
        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Полка"); imgui.NextColumn()
        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Прибыль"); imgui.NextColumn()
        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Состояние"); imgui.NextColumn()
        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Прогноз"); imgui.NextColumn()
        imgui.Separator()

        if custom_cards_data and #custom_cards_data > 0 then
            for _, card in ipairs(custom_cards_data) do
                if type(card) == 'table' then
                    -- Полка
                    local shelf_text = tostring(card.shelf):gsub('{......}', '') -- Убираем цветовые коды
                    if shelf_text:find("Не работает") or shelf_text:find("Выключена") then
                        imgui.TextColored(imgui.ImVec4(1, 0.3, 0.3, 1), u8(shelf_text))
                    elseif shelf_text:find("Работает") then
                        imgui.TextColored(imgui.ImVec4(0.4, 1, 0.4, 1), u8(shelf_text))
                    else
                        imgui.Text(u8(shelf_text))
                    end
                    imgui.NextColumn()
                    
                    -- Прибыль
                    local profit_color = {1, 1, 1, 1}
                    if card.amount >= 1 then profit_color = {0, 1, 0, 1} -- Зеленый если можно снять
                    elseif card.currency == 'BTC' then profit_color = {1, 0.84, 0, 1} -- Золотой для BTC
                    elseif card.currency == 'ASC' then profit_color = {0.6, 0.4, 1, 1} end -- Фиолетовый для ASC
                    
                    imgui.TextColored(imgui.ImVec4(unpack(profit_color)), u8(tostring(card.profit_text or ""))); imgui.NextColumn()
                    
                    -- Инфо
                    local coolant_color = (card.coolant < 50) and {1, 0.5, 0, 1} or {1, 1, 1, 1}
                    if card.coolant == 0 then coolant_color = {1, 0, 0, 1} end
                    
                    imgui.Text(u8(tostring(card.level_text or "")))
                    imgui.SameLine()
                    imgui.TextDisabled("|")
                    imgui.SameLine()
                    imgui.TextColored(imgui.ImVec4(unpack(coolant_color)), u8(tostring(card.coolant_text or ""))); imgui.NextColumn()
                    
                    -- Прогноз
                    local rate = MINING_RATES[card.level] or 0
                    if rate > 0 and card.coolant > 0 then
                        local hours_left = math.floor(224 * (card.coolant / 100))
                        local total_future = rate * hours_left
                        imgui.Text(u8(string.format("+%.2f %s (~%dч)", total_future, card.currency, hours_left)))
                    else
                        imgui.TextDisabled("-")
                    end
                    imgui.NextColumn()
                    imgui.Separator()
                end
            end
        end
        imgui.Columns(1)
        imgui.EndChild()

        imgui.NextColumn() -- Переход к правой колонке (кнопки)
        
        imgui.BeginChild("ButtonsPanel", imgui.ImVec2(0, 0), true)
        local btn_width = -1 -- На всю ширину колонки
        
        imgui.Text(u8"Управление:")
        imgui.Separator()
        
        if imgui.Button(u8"Собрать прибыль", imgui.ImVec2(btn_width, 50)) then
            startLocalAutomation("PROFIT")
        end
        imgui.Dummy(imgui.ImVec2(0, 10))
        
        if imgui.Button(u8"Включить все", imgui.ImVec2(btn_width, 30)) then
            startLocalAutomation("START")
        end
        if imgui.Button(u8"Выключить все", imgui.ImVec2(btn_width, 30)) then
            startLocalAutomation("STOP")
        end
        imgui.Dummy(imgui.ImVec2(0, 10))
        if last_shown_dialog_id ~= DIALOG_FLASH_ID then
            if imgui.Button(u8"Залить и включить", imgui.ImVec2(btn_width, 30)) then
                startLocalAutomation("MINING")
            end
        end
        imgui.EndChild()

        imgui.Columns(1)
        imgui.End()
    else
        if custom_cards_window_was_open then
            sampSendDialogResponse(last_shown_dialog_id, 0, 0, nil) -- Close the server dialog
            custom_cards_window_was_open = false
            if came_from_flashminer_dialog then
                lua_thread.create(function()
                    wait(cfg.settings.delay + math.random(0, 50)) -- Добавляем небольшую задержку
                    sampSendChat('/flashminer')
                    came_from_flashminer_dialog = false
                end)
            end
        end
    end

    if log_window.v then
        imgui.SetNextWindowSize(imgui.ImVec2(600, 400), imgui.Cond.FirstUseEver)
        imgui.Begin(u8'APC Developer Log', log_window)
        if imgui.Checkbox(u8'Включить лог для разработчиков', dev_log_enabled) then
            cfg.developer.log_enabled = dev_log_enabled.v
            inicfg.save(cfg, cfg_name)
        end
        imgui.SameLine()
        if imgui.Button(u8'Очистить лог') then
            dev_logs = {}
        end
        imgui.SameLine()
        if imgui.Button(u8'Копировать лог') then
            local full_log = table.concat(dev_logs, '\n')
            imgui.SetClipboardText(u8(full_log))
            log('Лог разработчика скопирован.')
        end
        imgui.Separator()
        imgui.BeginChild('DevLogs', imgui.ImVec2(-1, -1), true)
        if #dev_logs == 0 then
            imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8(dev_log_enabled.v and 'Ожидание событий...' or 'Логирование выключено.'))
        end
        for _, text in ipairs(dev_logs) do
            if text then imgui.TextWrapped(safe_u8(tostring(text))) end
        end
        if dev_log_should_scroll then
            imgui.SetScrollHere(1.0)
            dev_log_should_scroll = false
        end
        imgui.EndChild()
        imgui.End()
    end
end