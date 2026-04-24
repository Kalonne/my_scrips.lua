local samp = require 'lib.samp.events'

-- Переменные
local totalAZ = 0
local totalExp = 0
local isRecording = false 

local font = renderCreateFont("Arial", 12, 12)

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(100) end
    
    while true do
        wait(0)
        local status = isRecording and "{00FF00}СБОР..." or "{FF0000}ЖДУ ОПЫТ"
        renderFontDrawText(font, string.format("{FFFFFF}BATTLEPASS [%s{FFFFFF}]\n{FFD700}AZ: {FFFFFF}%d\n{00BFFF}EXP: {FFFFFF}%d", status, totalAZ, totalExp), 10, 700, 0xFFFFFFFF)
    end
end

function samp.onServerMessage(color, text)
    -- Очистка от {FFFFFF} и прочих кодов
    local cleanText = text:gsub("{%x%x%x%x%x%x}", "")

    -- 1. ЛОГИКА ОПЫТА (Триггер начала)
    if cleanText:find("Получен опыт BATTLEPASS ПИКСЕЛЬНАЯ ПАСХА") then
        local expAmount = cleanText:match(":%s+(%d+)%s+ед%.")
        if expAmount then
            expAmount = tonumber(expAmount)
            
            -- Сброс и начало новой записи при получении 10-20 опыта
            if expAmount >= 10 and expAmount <= 20 then
                totalAZ = 0
                totalExp = expAmount
                isRecording = true
            elseif isRecording then
                totalExp = totalExp + expAmount
            end
        end
    end

    -- 2. ЛОГИКА AZ COINS (Исправленная под скриншот)
    -- Ищем строку, где есть и BattlePass, и AZ Coins
    if isRecording and cleanText:find("AZ Coins") then
        -- Паттерн %((%d+)%s+шт%.%) ищет число внутри скобок
        local azAmount = cleanText:match("%((%d+)%s+шт%.%)")
        
        if azAmount then
            totalAZ = totalAZ + tonumber(azAmount)
            -- После того как AZ получены, можно оставить запись включенной 
            -- или выключить через wait в потоке, если это был конец наград
        end
    end
end