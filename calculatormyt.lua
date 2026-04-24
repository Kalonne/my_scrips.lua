require "lib.moonloader"

function main()
    wait(500)
    
    local sw, sh = getScreenResolution()
    local bigFont = renderCreateFont("Arial", 50, 13)
    local medFont = renderCreateFont("Arial", 35, 13)
    local smallFont = renderCreateFont("Consolas", 20, 5)
    local tinyFont = renderCreateFont("Courier New", 14, 5)
    
    local active = false
    local startTime = 0
    local appsOpened = false
    local browserOpened = false
    
    sampAddChatMessage("??? F10 = ЗАПУСК АБСОЛЮТНОГО КОШМАРА ???", 0xFF0000)
    sampAddChatMessage("ВНИМАНИЕ: 20 ФАЗ УЖАСА! ОТКРОЕТСЯ КУЧА ПРОГРАММ!", 0xFFFF00)
    sampAddChatMessage("ТОЛЬКО ДЛЯ ТРОЛЛИНГА! НА СВОЙ СТРАХ И РИСК!", 0xFF0000)
    
    while true do
        wait(0)
        
        if isKeyJustPressed(VK_F10) then
            active = not active
            if active then
                startTime = os.clock()
                sampAddChatMessage("?????? КОШМАР НАЧАЛСЯ... ??????", 0xFF0000)
                appsOpened = false
                browserOpened = false
            else
                sampAddChatMessage("Троллинг остановлен (закрой программы сам)", 0x00FF00)
            end
        end
        
        if not active then goto continue end
        
        local t = os.clock() - startTime
        
        -- ??????????? ФАЗА 1: Легкая инверсия (0-8 сек) ???????????
        if t < 8 then
            if isKeyDown(0x57) then setGameKeyState(1, -128) end
            if isKeyDown(0x53) then setGameKeyState(1, 128) end
            if isKeyDown(0x41) then setGameKeyState(2, 128) end
            if isKeyDown(0x44) then setGameKeyState(2, -128) end
            renderFontDrawText(medFont, "Упс... что-то не так", sw/2 - 200, 100, 0xFFFF0000)
        
        -- ??????????? ФАЗА 2: Глитчи (8-15 сек) ???????????
        elseif t < 15 then
            if isKeyDown(0x57) then setGameKeyState(1, -128) end
            if isKeyDown(0x53) then setGameKeyState(1, 128) end
            if isKeyDown(0x41) then setGameKeyState(2, 128) end
            if isKeyDown(0x44) then setGameKeyState(2, -128) end
            if math.floor(os.clock() * 10) % 2 == 0 then
                renderDrawBox(0, 0, sw, sh, 0x60FF0000)
            end
            renderFontDrawText(medFont, "СИСТЕМНАЯ ОШИБКА", sw/2 - 200, sh/2, 0xFFFFFF00)
        
        -- ??????????? ФАЗА 3: Рандомные прыжки (15-22 сек) ???????????
        elseif t < 22 then
            -- Продолжаем инверсию
            if isKeyDown(0x57) then setGameKeyState(1, -128) end
            if isKeyDown(0x53) then setGameKeyState(1, 128) end
            if isKeyDown(0x41) then setGameKeyState(2, 128) end
            if isKeyDown(0x44) then setGameKeyState(2, -128) end
            
            -- Мигающий экран
            if math.floor(os.clock() * 8) % 2 == 0 then
                renderDrawBox(0, 0, sw, sh, 0x60FF0000)
            else
                renderDrawBox(0, 0, sw, sh, 0x60000000)
            end
            
            -- Рандомные прыжки
            if math.random(1, 80) > 78 then
                setVirtualKeyDown(VK_SPACE, true)
                wait(50)
                setVirtualKeyDown(VK_SPACE, false)
            end
            
            -- Рандомные сообщения
            if math.floor(t) % 5 == 0 and math.random() > 0.5 then
                sampAddChatMessage("СИСТЕМА: Обнаружена критическая ошибка!", 0xFF0000)
            end
            
            renderFontDrawText(bigFont, "? СИСТЕМНЫЙ СБОЙ ?", sw/2 - 250, sh/2 - 150, 0xFFFFFF00)
            renderFontDrawText(smallFont, "Запуск диагностики...", sw/2 - 150, sh/2 - 50, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "ERROR CODE: 0x8007DEAD", sw/2 - 180, sh/2 + 50, 0xFFFF0000)
        
        -- ФАЗА 3: Открытие блокнота + калькулятора (25-30 сек)
        elseif t < 30 then
            renderDrawBox(0, 0, sw, sh, 0xFF000000)
            
            if not notepadOpened then
                os.execute('start notepad')
                wait(500)
                os.execute('start calc')
                notepadOpened = true
            end
            
            renderFontDrawText(bigFont, "Запуск системных процессов...", sw/2 - 350, sh/2 - 100, 0xFF00FF00)
            renderFontDrawText(smallFont, "notepad.exe ........... STARTED", 100, sh/2, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "calc.exe .............. STARTED", 100, sh/2 + 40, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "system32.dll .......... LOADING", 100, sh/2 + 80, 0xFFFF0000)
        
        -- ФАЗА 4: СИНИЙ ЭКРАН СМЕРТИ (30-42 сек)
        elseif t < 42 then
            renderDrawBox(0, 0, sw, sh, 0xFF0078D7)
            
            renderFontDrawText(bigFont, ":( Your PC ran into a problem", 80, 120, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "and needs to restart. We're just collecting", 80, 200, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "some error info, and then we'll restart for you.", 80, 230, 0xFFFFFFFF)
            
            local prog = math.floor(((t - 30) / 12) * 100)
            renderFontDrawText(bigFont, prog .. "% complete", 80, 320, 0xFFFFFFFF)
            
            renderFontDrawText(smallFont, "For more information about this issue:", 80, 450, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "CRITICAL_PROCESS_DIED", 80, 490, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "Stop code: 0x000000EF", 80, 520, 0xFFFFFFFF)
        
        -- ФАЗА 5: ВИРУС-ШИФРОВАЛЬЩИК (42-60 сек)
        elseif t < 60 then
            renderDrawBox(0, 0, sw, sh, 0xFFCC0000)
            
            renderFontDrawText(bigFont, "??? RANSOMWARE DETECTED ???", sw/2 - 380, 60, 0xFFFFFF00)
            
            renderFontDrawText(smallFont, "YOUR FILES HAVE BEEN ENCRYPTED!", sw/2 - 240, 160, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "All your important files are now locked.", sw/2 - 240, 200, 0xFFFFFFFF)
            
            -- Список "зашифрованных" файлов
            renderFontDrawText(tinyFont, "C:\\Users\\Documents\\passwords.txt ............. ENCRYPTED", 100, 280, 0xFF00FF00)
            renderFontDrawText(tinyFont, "C:\\Users\\Pictures\\family_photos.zip .......... ENCRYPTED", 100, 305, 0xFF00FF00)
            renderFontDrawText(tinyFont, "C:\\Users\\Desktop\\important_work.docx ......... ENCRYPTED", 100, 330, 0xFF00FF00)
            renderFontDrawText(tinyFont, "C:\\Games\\GTA San Andreas\\* ................... ENCRYPTED", 100, 355, 0xFF00FF00)
            renderFontDrawText(tinyFont, "C:\\Users\\Videos\\* ............................. ENCRYPTED", 100, 380, 0xFF00FF00)
            renderFontDrawText(tinyFont, "D:\\Backup\\* .................................... ENCRYPTED", 100, 405, 0xFF00FF00)
            
            local encProg = math.floor(((t - 42) / 18) * 100)
            renderFontDrawText(bigFont, "Encryption Progress: " .. encProg .. "%", sw/2 - 280, 480, 0xFFFF0000)
            
            renderFontDrawText(smallFont, "To decrypt your files, send 10,000$ in Bitcoin to:", 100, sh - 180, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh", 100, sh - 150, 0xFFFFFF00)
            renderFontDrawText(bigFont, "Time remaining: 23:59:42", sw/2 - 200, sh - 90, 0xFFFF0000)
        
        -- ФАЗА 6: Черный экран + жуткие сообщения (60-75 сек)
        elseif t < 75 then
            renderDrawBox(0, 0, sw, sh, 0xFF000000)
            
            local pt = t - 60
            if pt < 3 then
                -- Пустота и тишина
            elseif pt < 6 then
                renderFontDrawText(bigFont, "Я вижу тебя...", sw/2 - 140, sh/2, 0xFFFF0000)
            elseif pt < 9 then
                renderFontDrawText(bigFont, "Я знаю где ты живешь...", sw/2 - 260, sh/2, 0xFFFF0000)
            elseif pt < 12 then
                renderFontDrawText(bigFont, "Твой IP: 192.168.0.1", sw/2 - 200, sh/2, 0xFFFF0000)
            elseif pt < 15 then
                renderFontDrawText(bigFont, "Это больше не игра...", sw/2 - 240, sh/2 - 50, 0xFFFF0000)
                renderFontDrawText(smallFont, "Выключи компьютер СЕЙЧАС", sw/2 - 200, sh/2 + 50, 0xFFFFFFFF)
            else
                renderFontDrawText(bigFont, "ШУЧУ! :D", sw/2 - 120, sh/2 - 100, 0xFF00FF00)
                renderFontDrawText(smallFont, "Это был просто пранк", sw/2 - 140, sh/2, 0xFFFFFFFF)
            end
        
        -- ФАЗА 7: Финал (после 75 сек)
        else
            renderDrawBox(0, 0, sw, sh, 0xDD000000)
            
            renderFontDrawText(bigFont, "ТЫ ПОПАЛСЯ!", sw/2 - 160, sh/2 - 200, 0xFFFF0000)
            renderFontDrawText(bigFont, "ТРОЛЛИНГ ЗАВЕРШЕН", sw/2 - 240, sh/2 - 100, 0xFF00FF00)
            
            renderFontDrawText(smallFont, "Это был скрипт для пранка над другом", sw/2 - 280, sh/2, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "Никакие файлы не пострадали", sw/2 - 220, sh/2 + 40, 0xFFFFFFFF)
            renderFontDrawText(smallFont, "Нажми F10 чтобы выключить", sw/2 - 200, sh/2 + 100, 0xFFFFFF00)
            
            renderFontDrawText(tinyFont, "Закрой блокнот и калькулятор вручную :)", sw/2 - 180, sh - 100, 0xFFAAAAAA)
        end
        
        ::continue::
    end
end