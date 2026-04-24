script_name("ArizonaDocHelper")
script_author("Gemini")
script_version("1.8")

local imgui = require 'mimgui'
local encoding = require 'encoding'
encoding.default = 'CP1251'
local u8 = encoding.UTF8

local new = imgui.new
local win_state = new.bool(false)
local winning_cells = {}
local game_active = false
local is_logging = false
local auto_sort = new.bool(true)
local sort_total = 50
local is_sorting = false
local sort_active = false

-- Настройки сетки (7x4)
local rows = 4
local cols = 7
local total_cells = rows * cols

-- Основное окно отрисовки
imgui.OnFrame(function() return win_state[0] end, function(player)
    imgui.SetNextWindowPos(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(400, 260), imgui.Cond.FirstUseEver)
    
    if imgui.Begin(u8"Помощник с документами", win_state, imgui.WindowFlags.NoCollapse) then
        imgui.Text(u8"Нажимай в игре на клетки с номерами,")
        imgui.Text(u8"которые подсвечены ЗЕЛЕНЫМ.")
        imgui.Separator()
        
        if not game_active and not is_sorting and not sort_active then
            imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), u8"Мини-игра не активна")
            imgui.TextDisabled(u8"Откройте диалог с документами...")
        else
            if game_active then
                -- Рисуем сетку кнопок, повторяющую игру
                imgui.Columns(cols, "grid", false)
                for i = 0, total_cells - 1 do
                    local is_winning = false
                    -- Проверяем, есть ли этот номер в списке выигрышных
                    for _, val in ipairs(winning_cells) do
                        if val == i then is_winning = true; break end
                    end
                    
                    if is_winning then
                        -- Зеленая кнопка (Документ)
                        imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0, 0.8, 0, 1))
                        imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(0, 1, 0, 1))
                        imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(0, 0.6, 0, 1))
                    else
                        -- Серая кнопка (Мусор/Пусто)
                        imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0.3, 0.3, 0.3, 1))
                        imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(0.4, 0.4, 0.4, 1))
                        imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(0.2, 0.2, 0.2, 1))
                    end
                    
                    -- Отображаем номер клетки (i+1 для удобства)
                    imgui.Button(tostring(i + 1), imgui.ImVec2(-1, 30))
                    
                    imgui.PopStyleColor(3)
                    imgui.NextColumn()
                end
                imgui.Columns(1)
            end
            imgui.Separator()
            imgui.Checkbox(u8"Авто-сортировка (Конвейер)", auto_sort)
            if imgui.Button(u8"Запустить сортировку вручную") then
                startSorting()
            end
            if imgui.Button(u8"Тест: Отправить 1 пакет") then
                sendCefEvent("sortBaseGame.correctMove")
                sampAddChatMessage("[DocHelper] Тестовый пакет отправлен.", -1)
            end
        end
        imgui.End()
    end
end)

function startSorting()
    if is_sorting then return end
    is_sorting = true
    lua_thread.create(function()
        sampAddChatMessage("[DocHelper] Запуск сортировки (Конвейер)...", -1)
        wait(math.random(1000, 2000)) -- Пауза перед стартом
        
        for i = 1, sort_total do
            if not is_sorting then break end
            if not win_state[0] and not auto_sort[0] then 
                is_sorting = false
                break 
            end
            
            sendCefEvent("sortBaseGame.correctMove")
            wait(math.random(300, 500)) -- Задержка между действиями
        end
        
        is_sorting = false
        sampAddChatMessage("[DocHelper] Сортировка завершена.", -1)
    end)
end

function onReceivePacket(id, bs)
    if id == 220 then
        raknetBitStreamIgnoreBits(bs, 8)
        local type = raknetBitStreamReadInt8(bs)
        
        if type == 17 then -- WindowExecuteEvent
            raknetBitStreamIgnoreBits(bs, 32)
            local len = raknetBitStreamReadInt16(bs)
            local encoded = raknetBitStreamReadInt8(bs)
            local text = ""
            if encoded ~= 0 then
                text = raknetBitStreamDecodeString(bs, len + encoded)
            else
                text = raknetBitStreamReadString(bs, len)
            end
            
            if is_logging and text:find("window.executeEvent") then
                print("[CEF LOG] " .. text)
            end
            
            if text:find("event.sortBaseGame.total") then
                local num = text:match("%d+")
                if num then sort_total = tonumber(num) end
            end

            if text:find("event.sortBaseGame.initializeGameType") then
                win_state[0] = true
                sort_active = true
                if auto_sort[0] then
                    startSorting()
                else
                    sampAddChatMessage("[DocHelper] Обнаружена сортировка. Включите авто-сортировку в меню (/dochelp) или нажмите кнопку.", -1)
                end
            end
            
            -- Ловим начало сортировки и инжектим шпиона для получения данных
            if is_logging and text:find("event.sortBaseGame.initializeGameType") then
                local js = [[
                    setTimeout(() => {
                        let d = {
                            sortBaseGame: window.sortBaseGame || "undefined",
                            // Попытка найти данные Vue, если они есть
                            app: (document.getElementById("app") && document.getElementById("app").__vue__) ? "vue_found" : "no_vue"
                        };
                        // Отправляем обратно как JSON строку
                        cef.emit("DEBUG_SPY", JSON.stringify(d));
                    }, 2000);
                ]]
                emulCef(js)
            end
            
            -- 1. Ловим начало игры и список документов
            if text:find("event.findGame.initialize") then
                -- Извлекаем JSON из кавычек `...`
                local json_str = text:match("window%.executeEvent%('event%.findGame%.initialize',%s*`(.+)`%);")
                if json_str then
                    local data = decodeJson(json_str)
                    -- Структура: ["тип", "Заголовок", "Описание", [массив_индексов]]
                    if data and data[4] then 
                        winning_cells = data[4]
                        game_active = true
                        win_state[0] = true
                        sampAddChatMessage("[DocHelper] Документы найдены! Подсказка на экране.", 0x00FF00)
                    end
                end
            end
            
            -- 2. Ловим закрытие игры
            if text:find("event.setActiveView") and text:find("null") then
                game_active = false
                sort_active = false
                is_sorting = false
                win_state[0] = false
            end
        end
        raknetBitStreamResetReadPointer(bs)
    end
end

function onSendPacket(id, bs, priority, reliability, orderingChannel)
    if is_logging and id == 220 then
        local start = raknetBitStreamGetReadOffset(bs)
        raknetBitStreamIgnoreBits(bs, 8) -- Packet ID
        local type = raknetBitStreamReadInt8(bs)
        
        if type == 18 then -- Client -> Server Event
            -- Пробуем читать как Int16 Length + String (Обычный формат Lua скриптов)
            local len = raknetBitStreamReadInt16(bs)
            if len > 0 and len < 10000 then
                local text = raknetBitStreamReadString(bs, len)
                print("[CEF OUT] " .. text)
            else
                -- Пробуем читать как Int32 Length + String (Стандартный CEF)
                raknetBitStreamSetReadOffset(bs, start + 16)
                len = raknetBitStreamReadInt32(bs)
                if len > 0 and len < 10000 then
                    local text = raknetBitStreamReadString(bs, len)
                    print("[CEF OUT 32] " .. text)
                end
            end
        end
        raknetBitStreamSetReadOffset(bs, start)
    end
end

function emulCef(js_code)
    local bs = raknetNewBitStream()
    raknetBitStreamWriteInt8(bs, 220)
    raknetBitStreamWriteInt8(bs, 17)
    raknetBitStreamWriteInt32(bs, 0)
    raknetBitStreamWriteInt16(bs, #js_code)
    raknetBitStreamWriteInt8(bs, 0)
    raknetBitStreamWriteString(bs, js_code)
    raknetEmulPacketReceiveBitStream(220, bs)
    raknetDeleteBitStream(bs)
end

function sendCefEvent(str)
    local bs = raknetNewBitStream()
    raknetBitStreamWriteInt8(bs, 220)
    raknetBitStreamWriteInt8(bs, 18)
    raknetBitStreamWriteInt16(bs, #str)
    raknetBitStreamWriteString(bs, str)
    raknetBitStreamWriteInt32(bs, 0)
    raknetSendBitStream(bs)
    raknetDeleteBitStream(bs)
end

function main()
    while not isSampAvailable() do wait(100) end
    sampAddChatMessage("[DocHelper] Загружен. Откройте диалог с документами.", -1)
    sampAddChatMessage("[DocHelper] Для новой игры (сортировка) введите /doclog", -1)
    
    -- Команда для ручного открытия окна, если вдруг закрылось
    sampRegisterChatCommand("dochelp", function()
        win_state[0] = not win_state[0]
    end)
    
    sampRegisterChatCommand("doclog", function()
        is_logging = not is_logging
        sampAddChatMessage(is_logging and "[DocHelper] Логирование включено. Запустите сортировку!" or "[DocHelper] Логирование выключено.", -1)
    end)
    
    -- Команда для ручного запуска сортировки
    sampRegisterChatCommand("docsort", function()
        startSorting()
    end)
    
    wait(-1)
end
