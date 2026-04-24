script_name("Personal Assistant")
script_author("Arizona Helper Team")
script_version("9.2")
script_description("Персональный помощник для мониторинга чата")

require "lib.moonloader"

local imgui = require 'mimgui'
local encoding = require 'encoding'
local effil = require 'effil'
local vkeys = require 'vkeys'
local sampev = require 'lib.samp.events'
local inicfg = require 'inicfg'
local lfs = require 'lfs'
local ffi = require 'ffi'
local json = require 'json'
local bit = require 'bit'

encoding.default = 'CP1251'
local u8 = encoding.UTF8
local new, str = imgui.new, ffi.string

local script_path = thisScript().path:match("(.+)\\")
local config_dir = getWorkingDirectory() .. "\\config"

local CONFIG = {
   FILE = config_dir .. "\\personalassist.ini", -- путь для ini
   LOG_FILE = config_dir .. "\\pa_logs.json",
   THEME_DIR = config_dir .. "\\themes",
   SOUND_DIR = config_dir .. "\\sounds",
    MAX_LOGS = 1000,
   COOLDOWN = 30
}

local renderWindow = new.bool(false)
local monitoring = new.bool(true)
local ignoreSelf = new.bool(true)
local dndMode = new.bool(false)
local soundEnabled = new.bool(true)
local telegramEnabled = new.bool(false)
local toastEnabled = new.bool(true)
local animEnabled = new.bool(true)
local showNotifCenter = new.bool(false)
local hotkey = new.int(vkeys.VK_F2)
local hotkey2 = new.int(0)
local openCommand = new.char[32]("assist")
local search = new.char[256]("")
local telegramToken = new.char[256]("")
local telegramChat = new.char[256]("")
local newScannerName = new.char[64]("")
local newScannerKeys = new.char[256]("")
local newNoteNick = new.char[64]("")
local newNoteText = new.char[256]("")
local currentTheme = new.int(0)

local config = nil
local scanners = {}
local notes = {}
local logs = {}
local cooldowns = {}
local cmdCooldowns = {}
local pendingCmds = {}
local nextCmdTime = 0
local toastQueue = {}
local notifHistory = {}
local themes = {}
local soundFiles = {}
local systemSounds = {}
-- Убраны пользовательские шрифты — используем стандартный ImGui
local lastSave = 0
local lastCmd = ""
local animState = { progress = 0, opening = false, active = false, start = 0 }
local sizeX, sizeY = getScreenResolution()

-- Автоматический мониторинг своего ID и ника
local myId = -1
local myNick = ""
local selfMonitorEnabled = new.bool(false)

-- Безопасный переключатель окна с антидребезгом
local function toggleWindow()
    local now = os.clock()
    if not _G.__pa_lastToggle then _G.__pa_lastToggle = 0 end
    if (now - _G.__pa_lastToggle) < 0.2 then return end
    _G.__pa_lastToggle = now
    if animEnabled[0] and not animState.active then
        animState.active = true
        animState.opening = not renderWindow[0]
        animState.start = now
        animState.progress = 0
    end
    renderWindow[0] = not renderWindow[0]
end

local function clean(t)
    return t and t:gsub("{%x%x%x%x%x%x}", ""):gsub("{%x%x%x%x%x%x%x%x}", "") or ""
end

-- Гарантированно создаём директорию (включая вложенные)
local function ensureDir(path)
    if not path or path == "" then return false end
    local norm = path:gsub("/", "\\")
    local accum = ""
    for part in norm:gmatch("[^\\]+") do
        if accum == "" then accum = part else accum = accum .. "\\" .. part end
        if not doesDirectoryExist(accum) then
            pcall(lfs.mkdir, accum)
        end
    end
    return doesDirectoryExist(norm)
end

local function trim(s)
    return s and s:match("^%s*(.-)%s*$") or ""
end

local function sanitizeWindowPlacement(m)
    if not m then return false end
    sizeX, sizeY = getScreenResolution()
    local sx, sy = sizeX or 0, sizeY or 0
    if sx <= 0 or sy <= 0 then return false end
    local minW, minH = 320, 240
    local defW, defH = math.min(900, sx), math.min(650, sy)
    if defW <= 0 then defW = minW end
    if defH <= 0 then defH = minH end
    local changed = false

    local w = tonumber(m.winW)
    if not w or w <= 0 then w = defW; changed = true end
    local h = tonumber(m.winH)
    if not h or h <= 0 then h = defH; changed = true end

    local maxW = (sx > 0) and sx or minW
    local maxH = (sy > 0) and sy or minH
    local minAllowedW = math.min(minW, maxW)
    local minAllowedH = math.min(minH, maxH)
    w = math.max(minAllowedW, math.min(w, maxW))
    h = math.max(minAllowedH, math.min(h, maxH))

    local maxX = math.max(0, sx - w)
    local maxY = math.max(0, sy - h)

    local x = tonumber(m.winX)
    if not x then
        x = math.floor((sx - w) / 2)
        changed = true
    end
    local y = tonumber(m.winY)
    if not y then
        y = math.floor((sy - h) / 2)
        changed = true
    end

    local clampedX = math.min(math.max(x, 0), maxX)
    local clampedY = math.min(math.max(y, 0), maxY)
    if clampedX ~= x then changed = true; x = clampedX end
    if clampedY ~= y then changed = true; y = clampedY end

    if changed then
        m.winX, m.winY, m.winW, m.winH = x, y, w, h
    end
    return changed
end

-- Безопасные геттеры значений из конфига (чтобы false не превращался в true)
local function pickb(v, default)
    if v == nil then return default else return v end
end
local function pickn(v, default)
    if v == nil then return default else return v end
end

-- Case-insensitive search for CP1251 (Cyrillic aware)
local function lower_cp1251(s)
    if not s then return "" end
    return (s:gsub(".", function(ch)
        local b = string.byte(ch)
        if not b then return ch end
        -- ASCII A-Z -> a-z
        if b >= 0x41 and b <= 0x5A then return string.char(b + 0x20) end
        -- Cyrillic upper А..Я (0xC0..0xDF) -> а..я (0xE0..0xFF)
        if b >= 0xC0 and b <= 0xDF then return string.char(b + 0x20) end
        -- Ё (0xA8) -> ё (0xB8)
        if b == 0xA8 then return string.char(0xB8) end
        return ch
    end))
end

local function find(text, word)
    if not text or not word then return false end
    local hay = lower_cp1251(clean(text))
    local needle = lower_cp1251(trim(word))
    if needle == "" then return false end
    return hay:find(needle, 1, true) ~= nil
end

-- Фильтр служебных строк, которые не должны триггерить сканер (подсказки и служебные сообщения)
local function isIgnorableMessage(line)
    if not line or line == '' then return false end
    local l = lower_cp1251(clean(line))
    -- Явные префиксы-подсказки
    if l:find("^%[подсказка%]") then return true end
    if l:find("^%[hint%]") then return true end
    if l:find("^%[info%]") or l:find("^%[инфо%]") then return true end
    -- Технические подсказки настроек/команд (частые ложные срабатывания по 'строй' в 'настройки')
    if l:find("/settings", 1, true) then return true end
    if l:find("настройк", 1, true) and l:find("отображен", 1, true) then return true end
    return false
end

local function encryptToken(t)
    if not t or t == "" then return "" end
    local k = "AZ_KEY"
    local r = {}
    for i = 1, #t do
        r[i] = string.char(bit.bxor(t:byte(i), k:byte((i-1) % #k + 1)))
    end
    return table.concat(r)
end

local function saveConfig()
    if not config then config = {} end
    -- Проверяем, существует ли директория для конфига
    if not doesDirectoryExist(config_dir) then
        if not ensureDir(config_dir) then
            sampAddChatMessage("[PA] Не удалось создать папку для конфига!", 0xFF6347)
            return
        end
    end
    local oldMain = config.main or {}
    local oldColors = oldMain.colors
    local currentSound = (config.main and config.main.soundFile) or "notify.wav"
    config.main = {
        hotkey = hotkey[0],
        hotkey1 = hotkey[0],
        hotkey2 = hotkey2[0],
        command = u8:encode(str(openCommand)),
        monitoring = monitoring[0],
        ignoreSelf = ignoreSelf[0],
        selfMonitorEnabled = selfMonitorEnabled[0],
        dndMode = dndMode[0],
        soundEnabled = soundEnabled[0],
        toastEnabled = toastEnabled[0],
        animEnabled = animEnabled[0],
        telegramEnabled = telegramEnabled[0],
        showNotifCenter = showNotifCenter[0],
        currentTheme = currentTheme[0],
        cooldownSeconds = 0,
        soundFile = currentSound,
        volumePercent = pickn(config.main and config.main.volumePercent, 100),
        -- Тосты (размеры/позиция/длительность)
        toastWidth = pickn(config.main and config.main.toastWidth, 250),
        toastHeight = pickn(config.main and config.main.toastHeight, 50),
        toastMarginX = pickn(config.main and config.main.toastMarginX, 10),
        toastMarginY = pickn(config.main and config.main.toastMarginY, 10),
        toastDuration = pickn(config.main and config.main.toastDuration, 5),
        -- Тосты: якорь и следование за курсором
        toastAnchor = pickn(config.main and config.main.toastAnchor, "bottom-right"),
        toastAbsX = pickn(config.main and config.main.toastAbsX, nil),
        toastAbsY = pickn(config.main and config.main.toastAbsY, nil),
        toastFollowCursor = pickb(config.main and config.main.toastFollowCursor, false),
        -- Окно (запоминание позиции/размера)
        rememberWindow = pickb(config.main and config.main.rememberWindow, true),
        winX = pickn(config.main and config.main.winX, nil),
        winY = pickn(config.main and config.main.winY, nil),
        winW = pickn(config.main and config.main.winW, nil),
        winH = pickn(config.main and config.main.winH, nil),
        toastEdit = pickb(config.main and config.main.toastEdit, false)
    }
    -- Preserve palette across saves
    config.main.colors = oldColors or config.main.colors
    config.telegram = {
        enabled = telegramEnabled[0],
        token = encryptToken(u8:encode(str(telegramToken))),
        chat = u8:encode(str(telegramChat))
    }
    config.scanners = scanners
    config.notes = notes
    ensureDir(CONFIG.SOUND_DIR)
    ensureDir(CONFIG.THEME_DIR)
    local f = io.open(CONFIG.FILE, "w")
    if f then
        local jsonData = json.encode(config)
        if jsonData then
            f:write(jsonData)
        end
        f:close()
        lastSave = os.time()
    else
        sampAddChatMessage("[PA] Не удалось сохранить настройки!", 0xFF6347)
    end
    -- Сохраняем логи
    local flog = io.open(CONFIG.LOG_FILE, "w")
    if flog then
        local logsData = json.encode(logs)
        if logsData then
            flog:write(logsData)
        end
        flog:close()
    end
end

local function loadConfig()
    local f = io.open(CONFIG.FILE, "r")
    if f then
        local content = f:read("*a")
        f:close()
        local ok, loaded = pcall(json.decode, content)
        if ok and type(loaded) == "table" then
            config = loaded
        else
            config = {
                main = { hotkey = vkeys.VK_F2, command = "assist", monitoring = true, ignoreSelf = true, dndMode = false, soundEnabled = true, toastEnabled = true, animEnabled = true },
                telegram = { enabled = false, token = "", chat = "" },
                scanners = {},
                notes = {}
            }
        end
    else
        config = {
            main = { hotkey = vkeys.VK_F2, command = "assist", monitoring = true, ignoreSelf = true, dndMode = false, soundEnabled = true, toastEnabled = true, animEnabled = true },
            telegram = { enabled = false, token = "", chat = "" },
            scanners = {},
            notes = {}
        }
    end
    hotkey[0] = pickn(config.main.hotkey1 or config.main.hotkey, vkeys.VK_F2)
    hotkey2[0] = pickn(config.main.hotkey2, 0)
    imgui.StrCopy(openCommand, u8(config.main.command and u8:decode(config.main.command) or "assist"))
    monitoring[0] = pickb(config.main.monitoring, true)
    ignoreSelf[0] = pickb(config.main.ignoreSelf, true)
    selfMonitorEnabled[0] = pickb(config.main.selfMonitorEnabled, false)
    dndMode[0] = pickb(config.main.dndMode, false)
    soundEnabled[0] = pickb(config.main.soundEnabled, true)
    toastEnabled[0] = pickb(config.main.toastEnabled, true)
    animEnabled[0] = pickb(config.main.animEnabled, true)
    telegramEnabled[0] = pickb(config.main.telegramEnabled, false)
    showNotifCenter[0] = pickb(config.main.showNotifCenter, false)
    currentTheme[0] = pickn(config.main.currentTheme, 0)
    config.main.soundFile = config.main.soundFile or "notify.wav"
    config.main.volumePercent = pickn(config.main.volumePercent, 100)
    imgui.StrCopy(telegramToken, u8(encryptToken(u8:decode(config.telegram.token or ""))))
    imgui.StrCopy(telegramChat, u8(config.telegram.chat and u8:decode(config.telegram.chat) or ""))
    scanners = config.scanners or {}
    -- Normalize per-scanner new fields for backward compatibility
    for _, data in pairs(scanners) do
        if data.mute == nil then data.mute = false end
        if data.cmdEnabled == nil then data.cmdEnabled = false end
        if data.command == nil then data.command = "" end
    end
    notes = config.notes or {}
    
    local f = io.open(CONFIG.LOG_FILE, "r")
    if f then
        local c = f:read("*a")
        f:close()
        local ok, data = pcall(json.decode, c)
        if ok and type(data) == "table" then logs = data end
    end
end

local function scanThemes()
    themes = {}
    if doesDirectoryExist(CONFIG.THEME_DIR) then
        for file in lfs.dir(CONFIG.THEME_DIR) do
            if file:match("%.json$") then
                table.insert(themes, file)
            end
        end
    end
end

local function scanSounds()
    soundFiles = {}
    ensureDir(CONFIG.SOUND_DIR)
    for file in lfs.dir(CONFIG.SOUND_DIR) do
        if file:match("%.wav$") or file:match("%.mp3$") then
            table.insert(soundFiles, file)
        end
    end
    table.sort(soundFiles, function(a,b) return a:lower()<b:lower() end)
end

-- Системные звуки Windows (из C:\\Windows\\Media)
local function scanSystemSounds()
    systemSounds = {}
    local base = os.getenv('WINDIR') and (os.getenv('WINDIR') .. "\\Media") or "C:\\Windows\\Media"
    local candidates = {
        { label = "Windows Default", file = "Windows Default.wav" },
        { label = "Windows Notify", file = "Windows Notify.wav" },
        { label = "Windows Information Bar", file = "Windows Information Bar.wav" },
        { label = "Windows Error", file = "Windows Error.wav" },
        { label = "Windows Exclamation", file = "Windows Exclamation.wav" },
        { label = "Windows Ding", file = "Windows Ding.wav" },
        { label = "Windows Print complete", file = "Windows Print complete.wav" },
        { label = "Windows Balloon", file = "Windows Balloon.wav" },
        { label = "Windows Recycle", file = "Windows Recycle.wav" },
        { label = "Windows Ringout", file = "Windows Ringout.wav" }
    }
    for _, it in ipairs(candidates) do
        local p = base .. "\\" .. it.file
        local f = io.open(p, "rb")
        if f then f:close(); table.insert(systemSounds, { label = it.label, path = p }) end
    end
end

local function showToast(title, msg)
    if not toastEnabled[0] then return end
    -- Если включено следование за курсором, очищаем очередь, чтобы новый тост точно отобразился у курсора
    if config and config.main and config.main.toastFollowCursor then
        toastQueue = {}
    end
    table.insert(toastQueue, {
        title = title,
        message = msg,
        start = os.clock(),
        duration = 5,
        alpha = 0
    })
    table.insert(notifHistory, 1, { title = title, message = msg })
    if #notifHistory > 10 then table.remove(notifHistory) end
end

-- Проигрывание звука уведомления (Windows WinMM)
local playSoundLib = nil
do
    local ok, libOrErr = pcall(function()
        ffi.cdef[[ 
            bool PlaySoundA(const char* pszSound, void* hmod, unsigned int fdwSound);
            unsigned int mciSendStringA(const char* lpszCommand, char* lpszReturnString, unsigned int cchReturn, void* hwndCallback);
        ]]
        return ffi.load("winmm")
    end)
    if ok then playSoundLib = libOrErr end
end

local SND_ASYNC = 0x0001
local SND_ALIAS = 0x00010000
local SND_FILENAME = 0x00020000

-- MCI (MP3) helpers
local currentAudioAlias = nil
local function mciSend(cmd)
    if not playSoundLib then return end
    pcall(function()
        playSoundLib.mciSendStringA(cmd, nil, 0, nil)
    end)
end
local function stopAudio()
    if currentAudioAlias then
        mciSend('stop '..currentAudioAlias)
        mciSend('close '..currentAudioAlias)
        currentAudioAlias = nil
    end
end
local function playAudio(path, volumePercent)
    stopAudio()
    currentAudioAlias = 'PA_AUDIO'
    local ext = (path:match("%.([^.]+)$") or ""):lower()
    local mciType = (ext == 'mp3') and 'mpegvideo' or 'waveaudio'
    mciSend(('open "%s" type %s alias %s'):format(path, mciType, currentAudioAlias))
    local vol = tonumber(volumePercent) or 100
    if vol < 0 then vol = 0 elseif vol > 200 then vol = 200 end
    local mciVol = math.floor(vol * 5) -- 0..200 -> 0..1000
    mciSend(('setaudio %s volume to %d'):format(currentAudioAlias, mciVol))
    mciSend('play '..currentAudioAlias)
end

local function fileExists(path)
    local f = io.open(path, "rb")
    if f then f:close() return true end
    return false
end

local function playNotifySound(override)
    local forceTest = (override == true)
    if not forceTest and (not soundEnabled[0] or not playSoundLib) then return end
    if not playSoundLib then return end
    
    local fname
    if type(override) == "string" then
        fname = override
    else
        fname = ((config and config.main and config.main.soundFile) or "notify.wav")
    end
    
    -- абсолютный путь или файл из папки звуков
    local wav
    if fname:match("^%a:[/\\]") or fname:match("^[/\\][/\\]") then
        wav = fname
    else
        wav = CONFIG.SOUND_DIR .. "\\" .. fname
    end
    local f = io.open(wav, "rb")
    if f then f:close()
        playAudio(wav, (config and config.main and config.main.volumePercent) or 100)
    else
        stopAudio()
        -- системный звук Windows, если файла нет
        playSoundLib.PlaySoundA("SystemExclamation", nil, bit.bor(SND_ALIAS, SND_ASYNC))
    end
end

-- Выполнение чат-команды (с слэшем или без)
local function executeCommand(cmd)
    local s = trim(cmd or "")
    if s == "" then return end
    if s:sub(1,1) ~= "/" then s = "/"..s end
    -- Кладём в очередь, выполнение в основном цикле через sampSendChat
    table.insert(pendingCmds, s)
end

local function addLog(scanner, keyword, message)
    table.insert(logs, 1, { time = os.time(), scanner = scanner, keyword = keyword, message = clean(message) })
    if #logs > CONFIG.MAX_LOGS then table.remove(logs) end
end

-- URL-энкодер (минимальный)
-- URL-энкодер UTF-8: конвертируем CP1251 -> UTF-8, затем кодируем все небезопасные байты
local function urlEncode(s)
    local utf8 = u8:encode(s or "")
    utf8 = utf8:gsub("[^%w%-%._~]", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    -- пробелы уже закодированы как %20; Telegram принимает
    return utf8
end

-- Асинхронная отправка запроса в Telegram
local function tgAsync(url)
    pcall(function()
        effil.thread(function(u)
            local ok_https, https = pcall(require, 'ssl.https')
            if not ok_https then return end
            pcall(https.request, u)
        end)(url)
    end)
end

-- Отправка Telegram-уведомления
local function sendTelegram(scannerName, keyword, text)
    if not telegramEnabled[0] then return end
    local token = u8:decode(str(telegramToken))
    local chatId = u8:decode(str(telegramChat))
    if not token or token == '' or not chatId or chatId == '' then return end
    local timeStr = os.date("[%H:%M:%S]")
    local message = string.format("%s [PA] [%s] Ключ: %s\n%s", timeStr, scannerName or "", keyword or "", clean(text or ""))
    local url = string.format("https://api.telegram.org/bot%s/sendMessage?chat_id=%s&text=%s", token, chatId, urlEncode(message))
    tgAsync(url)
end

local function checkMessage(text, playerId)
    if not monitoring[0] or not text or text == "" then return end
    
    -- Автоматический мониторинг своего ID и ника (оптимизировано)
    if selfMonitorEnabled[0] and myId ~= -1 and myNick ~= "" then
        -- Проверка валидности myId (должен быть больше 0)
        if myId <= 0 then
            goto skip_self_monitor
        end
        
        -- Проверка: не реагируем на свои собственные сообщения
        if playerId and playerId == myId then
            goto skip_self_monitor
        end
        
        -- Дополнительная проверка: если в начале сообщения стоит наш ник (мы сами пишем)
        local cleanText = clean(text)
        if cleanText:match("^" .. myNick:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) then
            goto skip_self_monitor
        end
        
        local matched = false
        local matchReason = ""
        
        -- Кэшируем части ника
        if not _G.__pa_nickCache or _G.__pa_nickCache.nick ~= myNick then
            local parts = {}
            for part in myNick:gmatch("[^_]+") do
                table.insert(parts, lower_cp1251(part))
            end
            _G.__pa_nickCache = {
                nick = myNick,
                parts = parts,
                idStr = tostring(myId),
                idDashed = tostring(myId):gsub("(%d)", "%1-"):sub(1, -2),
                nickLower = lower_cp1251(myNick)
            }
        end
        
        local cache = _G.__pa_nickCache
        local cleanLower = lower_cp1251(cleanText)
        
        -- Проверка ника (оптимизировано через кэш)
        if cleanLower:find(cache.nickLower, 1, true) then
            matched = true
            matchReason = "Ник (полный): " .. myNick
        elseif #cache.parts > 0 and cleanLower:find(cache.parts[1], 1, true) then
            matched = true
            matchReason = "Ник (часть): " .. cache.parts[1]
        end
        
        -- Проверка ID (оптимизировано через кэш)
        if not matched then
            if cleanLower:find(cache.idStr, 1, true) then
                matched = true
                matchReason = "ID: " .. cache.idStr
            elseif cleanLower:find(cache.idDashed, 1, true) then
                matched = true
                matchReason = "ID (формат X-X-X): " .. cache.idDashed
            end
        end
        
        if matched and not isIgnorableMessage(text) then
            local now = os.time()
            local cooldownKey = "self_monitor"
            local cd = 5
            
            if not cooldowns[cooldownKey] or (now - cooldowns[cooldownKey]) > cd then
                cooldowns[cooldownKey] = now
                
                -- Получаем дополнительную информацию об игроке
                local senderInfo = "Неизвестный игрок"
                if playerId then
                    local senderNick = sampGetPlayerNickname(playerId)
                    if senderNick and senderNick ~= "" then
                        senderInfo = string.format("%s[%d]", senderNick, playerId)
                    else
                        senderInfo = string.format("ID %d", playerId)
                    end
                end
                
                local detailedMessage = string.format("[Упоминание от: %s]\n%s\nСообщение: %s", 
                    senderInfo, 
                    matchReason, 
                    clean(cleanText))
                
                addLog("Упоминание меня", matchReason, cleanText)
                showToast("Вас упомянули!", detailedMessage)
                playNotifySound()
                
                if telegramEnabled[0] then
                    local tgMessage = string.format("УПОМИНАНИЕ!\n\nВас: %s[%d]\nОт: %s\nПричина: %s\nСообщение:\n%s", 
                        myNick, 
                        myId, 
                        senderInfo, 
                        matchReason, 
                        clean(cleanText))
                    sendTelegram("Упоминание", matchReason, tgMessage)
                end
            end
        end
    end
    ::skip_self_monitor::
    
    if ignoreSelf[0] then
        local res, id = sampGetPlayerIdByCharHandle(PLAYER_PED)
        if res then
            local nick = sampGetPlayerNickname(id)
            if nick and text:find(nick, 1, true) then return end
        end
    end
    
    for nickOrId, note in pairs(notes) do
        local matched = false
        if text:find(nickOrId, 1, true) then
            matched = true
        elseif playerId and tostring(playerId) == nickOrId then
            matched = true
        end
        if matched then
            local shown = nil
            if playerId then
                local n = sampGetPlayerNickname(playerId)
                if n and n ~= '' then shown = n end
            end
            if not shown then
                if not tonumber(nickOrId) then shown = nickOrId end
            end
            shown = shown or "Игрок"
            -- Печатаем после основного сообщения (не раньше)
            lua_thread.create(function()
                wait(50)
                sampAddChatMessage(string.format("[Заметка] %s -> %s", shown, note), 0xFF6347)
            end)
        end
    end
    
    for name, data in pairs(scanners) do
        if data.enabled then
            local keywords = data.keywords or ""
            if keywords == "" then goto continue end
            
            for keyword in keywords:gmatch("([^,]+)") do
                keyword = trim(keyword)
                if keyword ~= "" then
                    -- Оптимизация: проверяем текст целиком перед построчным поиском
                    if not find(text, keyword) then goto next_keyword end
                    
                    -- Ищем первую НЕслужебную строку, где есть совпадение
                    local matchedLine = nil
                    for line in text:gmatch("[^\r\n]+") do
                        if find(line, keyword) and not isIgnorableMessage(line) then
                            matchedLine = line
                            break
                        end
                    end
                    if matchedLine then
                        addLog(name, keyword, matchedLine)
                        local now = os.time()
                        local cd = (config and config.main and config.main.cooldownSeconds) or 0
                        local ck = name .. "|" .. keyword
                        if cd <= 0 or not cooldowns[ck] or (now - cooldowns[ck]) > cd then
                            cooldowns[ck] = now
                            if not dndMode[0] or data.important then
                                -- Храним строки в CP1251, конвертим в u8 при отрисовке, чтобы не было двойной перекодировки
                                showToast("Сканер: " .. name, "Ключ: " .. keyword .. "\n" .. clean(matchedLine))
                                -- Звук уведомления (персональный для сканера, если задан) с учётом mute
                                if not data.mute then
                                    playNotifySound(data.sound)
                                end
                                -- Выполнить команду при срабатывании (если включено) — с cooldown
                                if data.cmdEnabled and data.command and data.command ~= '' then
                                    local cmdKey = name .. "_cmdLast"
                                    local cmdCd = 5 -- кулдаун команды в секундах
                                    if not cmdCooldowns[cmdKey] or (now - cmdCooldowns[cmdKey]) > cmdCd then
                                        cmdCooldowns[cmdKey] = now
                                        pcall(executeCommand, data.command)
                                    end
                                end
                                if telegramEnabled[0] then pcall(sendTelegram, name, keyword, matchedLine) end
                            end
                        end
                    end
                    ::next_keyword::
                end
            end
            ::continue::
        end
    end
end

function sampev.onServerMessage(c, t)
    if config then checkMessage(t, nil) end
end

function sampev.onPlayerMessage(id, t)
    local n = sampGetPlayerNickname(id)
    if n and config then 
        checkMessage(string.format("%s[%d]: %s", n, id, t), id)
    end
end

-- Отдельный OnFrame для тостов (без захвата курсора)
imgui.OnFrame(
    function() return toastEnabled[0] and #toastQueue > 0 end,
    function(self)
        self.HideCursor = true -- Скрываем курсор для тостов
        if toastEnabled[0] and #toastQueue > 0 then
            local tw = pickn(config and config.main and config.main.toastWidth, 250)
            local th = pickn(config and config.main and config.main.toastHeight, 50)
            local mx = pickn(config and config.main and config.main.toastMarginX, 10)
            local my = pickn(config and config.main and config.main.toastMarginY, 10)
            local dur = pickn(config and config.main and config.main.toastDuration, 5)
            local stackStep = th + 20

            -- Anchor logic: follow cursor, absolute, or bottom-right
            local anchor = (config and config.main and config.main.toastAnchor) or "bottom-right"
            local follow = (config and config.main and config.main.toastFollowCursor) or false
            local baseX, baseY, topStack
            if follow then
                self.HideCursor = false -- Показываем курсор в режиме следования
                local mp = imgui.GetMousePos()
                baseX = mp.x + 16
                baseY = mp.y + 16
                topStack = true
                -- Lock on LMB click outside UI
                local io = imgui.GetIO()
                if imgui.IsMouseClicked(0) and not io.WantCaptureMouse then
                    config.main.toastAnchor = "absolute"
                    config.main.toastAbsX = baseX
                    config.main.toastAbsY = baseY
                    config.main.toastFollowCursor = false
                    saveConfig()
                    showToast("Тосты", "Позиция закреплена")
                end
            elseif anchor == "absolute" and config and config.main and config.main.toastAbsX and config.main.toastAbsY then
                baseX = config.main.toastAbsX
                baseY = config.main.toastAbsY
                topStack = true
            else
                baseX = sizeX - mx - tw
                baseY = sizeY - my - th
                topStack = false
            end

            for i = #toastQueue, 1, -1 do
                local t = toastQueue[i]
                local elapsed = os.clock() - t.start
                local shouldExpire = (not follow) and (elapsed > dur)
                if shouldExpire then
                    table.remove(toastQueue, i)
                else
                    if follow then
                        t.alpha = 1
                    else
                        t.alpha = elapsed < 0.5 and elapsed / 0.5 or (elapsed > dur - 0.5 and (dur - elapsed) / 0.5 or 1)
                    end
                    local dl = imgui.GetForegroundDrawList()
                    local ord = (#toastQueue - i)
                    local posY = topStack and (baseY + ord * stackStep) or (baseY - ord * stackStep)
                    local pos = imgui.ImVec2(baseX, posY)
                    local function gcf(name, def)
                        local c = config and config.main and config.main.colors and config.main.colors[name]
                        if c and #c == 4 then return imgui.ImVec4(c[1], c[2], c[3], c[4]*t.alpha) end
                        local out = imgui.ImVec4(def.x, def.y, def.z, def.w * t.alpha)
                        return out
                    end
                    local bgColor = imgui.ColorConvertFloat4ToU32(gcf('ToastBg', imgui.ImVec4(0.1,0.1,0.1,0.9)))
                    local titleColor = imgui.ColorConvertFloat4ToU32(gcf('ToastTitle', imgui.ImVec4(1,1,1,1)))
                    local textColor = imgui.ColorConvertFloat4ToU32(gcf('ToastText', imgui.ImVec4(0.8,0.8,0.8,1)))
                    dl:AddRectFilled(pos, imgui.ImVec2(pos.x + tw, pos.y + th), bgColor, 8)
                    dl:AddText(imgui.ImVec2(pos.x + 10, pos.y + 10), titleColor, u8(t.title))
                    dl:AddText(imgui.ImVec2(pos.x + 10, pos.y + 30), textColor, u8(t.message))
                end
            end
        end
    end
)

imgui.OnFrame(
    function() return renderWindow[0] or (animEnabled[0] and animState.active) or showNotifCenter[0] or (config and config.main and pickb(config.main.toastEdit, false)) end,
    function()
        sizeX, sizeY = getScreenResolution()
        if animEnabled[0] and animState.active then
            local elapsed = os.clock() - animState.start
            if animState.opening then
                animState.progress = math.min(1, elapsed / 0.25)
                if animState.progress == 1 then animState.active = false end
            else
                animState.progress = math.max(0, 1 - elapsed / 0.25)
                if animState.progress == 0 then
                    animState.active = false
                    renderWindow[0] = false
                end
            end
        end
        
        -- Редактор тоста мышью
        do
            local m = config and config.main or {}
            if pickb(m.toastEdit, false) then
                local tw = pickn(m.toastWidth, 250)
                local th = pickn(m.toastHeight, 50)
                local mx = pickn(m.toastMarginX, 10)
                local my = pickn(m.toastMarginY, 10)
                local pos = imgui.ImVec2(sizeX - mx - tw, sizeY - my - th)
                imgui.SetNextWindowPos(pos, imgui.Cond.Always)
                imgui.SetNextWindowSize(imgui.ImVec2(tw, th), imgui.Cond.Always)
                if imgui.Begin(u8"Тост (перетащите/измените размер)") then
                    imgui.Text(u8"Перетащите и измените размер окна — позиция и размер будут сохранены.")
                end
                local wp2, ws2 = imgui.GetWindowPos(), imgui.GetWindowSize()
                imgui.End()
                -- Пересчёт в отступы от правого-нижнего края
                local newMx = sizeX - wp2.x - ws2.x
                local newMy = sizeY - wp2.y - ws2.y
                if newMx ~= mx or newMy ~= my or ws2.x ~= tw or ws2.y ~= th then
                    m.toastWidth, m.toastHeight = math.max(160, ws2.x), math.max(36, ws2.y)
                    m.toastMarginX, m.toastMarginY = math.max(0, newMx), math.max(0, newMy)
                    
                    -- Синхронизация с полями ввода в настройках
                    if _G.__pa_tw then _G.__pa_tw[0] = m.toastWidth end
                    if _G.__pa_th then _G.__pa_th[0] = m.toastHeight end
                    if _G.__pa_mx then _G.__pa_mx[0] = m.toastMarginX end
                    if _G.__pa_my then _G.__pa_my[0] = m.toastMarginY end
                    
                    if not _G.__pa_lastToastSave then _G.__pa_lastToastSave = 0 end
                    if os.clock() - _G.__pa_lastToastSave > 0.2 then
                        saveConfig()
                        _G.__pa_lastToastSave = os.clock()
                    end
                end
            end
        end
        
        if showNotifCenter[0] then
            imgui.SetNextWindowPos(imgui.ImVec2(sizeX - 320, 30), imgui.Cond.Always)
            imgui.SetNextWindowSize(imgui.ImVec2(300, 400), imgui.Cond.Always)
            if imgui.Begin(u8"Центр уведомлений", showNotifCenter) then
                for _, n in ipairs(notifHistory) do
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8(n.title))
                    imgui.TextWrapped(u8(n.message))
                    imgui.Separator()
                end
                imgui.End()
            end
        end
        
        -- Рисуем главное окно только если оно открыто или идёт анимация
        local wantWindow = renderWindow[0] or (animEnabled[0] and animState.active)
        if wantWindow then
            do
                local m = config and config.main or {}
                local fixed = sanitizeWindowPlacement(m)
                if fixed then
                    if not _G.__pa_lastPlacementSave then _G.__pa_lastPlacementSave = 0 end
                    if os.clock() - _G.__pa_lastPlacementSave > 0.5 then
                        saveConfig()
                        _G.__pa_lastPlacementSave = os.clock()
                    end
                end
                if pickb(m.rememberWindow, true) and m.winX and m.winY and m.winW and m.winH then
                    imgui.SetNextWindowPos(imgui.ImVec2(m.winX, m.winY), imgui.Cond.Always)
                    imgui.SetNextWindowSize(imgui.ImVec2(m.winW, m.winH), imgui.Cond.Always)
                else
                    imgui.SetNextWindowPos(imgui.ImVec2(sizeX/2, sizeY/2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
                    imgui.SetNextWindowSize(imgui.ImVec2(900, 650), imgui.Cond.FirstUseEver)
                end
            end
            if animEnabled[0] then imgui.SetNextWindowBgAlpha(animState.progress) end

            local function gc(name, def)
            local c = config and config.main and config.main.colors and config.main.colors[name]
            if c and #c == 4 then return imgui.ImVec4(c[1], c[2], c[3], c[4]) end
            return def
            end
            imgui.PushStyleColor(imgui.Col.WindowBg, gc('WindowBg', imgui.ImVec4(0.06, 0.06, 0.08, 0.95)))
            imgui.PushStyleColor(imgui.Col.Border,   gc('Border',   imgui.ImVec4(0.2, 0.5, 1, 0.5)))
            imgui.PushStyleColor(imgui.Col.TitleBg, gc('TitleBg', imgui.ImVec4(0.1, 0.1, 0.15, 1)))
            imgui.PushStyleColor(imgui.Col.TitleBgActive, gc('TitleBgActive', imgui.ImVec4(0.15, 0.3, 0.6, 1)))
            imgui.PushStyleColor(imgui.Col.Button, gc('Button', imgui.ImVec4(0.2, 0.4, 0.8, 0.8)))
            imgui.PushStyleColor(imgui.Col.ButtonHovered, gc('ButtonHovered', imgui.ImVec4(0.3, 0.5, 0.9, 1)))
            imgui.PushStyleColor(imgui.Col.ButtonActive, gc('ButtonActive', imgui.ImVec4(0.15, 0.35, 0.7, 1)))
            imgui.PushStyleColor(imgui.Col.FrameBg, gc('FrameBg', imgui.ImVec4(0.1, 0.1, 0.15, 1)))
            imgui.PushStyleColor(imgui.Col.FrameBgHovered, gc('FrameBgHovered', imgui.ImVec4(0.2, 0.2, 0.3, 1)))
            imgui.PushStyleColor(imgui.Col.FrameBgActive, gc('FrameBgActive', imgui.ImVec4(0.15, 0.15, 0.25, 1)))

            local __mainOpen = imgui.Begin(u8"Personal Assistant v9.2", renderWindow, imgui.WindowFlags.NoCollapse)
            if __mainOpen then
            local wp, ws = imgui.GetWindowPos(), imgui.GetWindowSize()
            imgui.SetCursorScreenPos(imgui.ImVec2(wp.x + ws.x - 60, wp.y + 5))
            if imgui.SmallButton(u8"##nc") then showNotifCenter[0] = not showNotifCenter[0]; saveConfig() end
            imgui.SetCursorScreenPos(imgui.ImVec2(wp.x + ws.x - 30, wp.y + 5))
            if imgui.SmallButton(u8"##dnd") then dndMode[0] = not dndMode[0]; saveConfig() end
            
            if imgui.BeginTabBar("MainTabs") then
                if imgui.BeginTabItem(u8"Логи") then
                    imgui.TextColored(imgui.ImVec4(0.5, 1, 0.5, 1), u8"Записей: " .. #logs .. " / " .. CONFIG.MAX_LOGS)
                    imgui.SameLine()
                    if imgui.Button(u8"Очистить все логи", imgui.ImVec2(150, 25)) then 
                        logs = {}
                        -- сразу записываем пустой файл, чтобы при перезапуске логи не вернулись
                        local flog = io.open(CONFIG.LOG_FILE, "w")
                        if flog then flog:write("[]"); flog:close() end
                        sampAddChatMessage("[PA] Все логи очищены!", 0xFF6347)
                    end
                    
                    imgui.PushItemWidth(-1)
                    imgui.InputTextWithHint(u8"##search", u8"Поиск по логам...", search, 256)
                    imgui.PopItemWidth()
                    imgui.Separator()
                    
                    -- Фильтр по конкретному дню (список дат из логов)
                    do
                        if not _G.__pa_logDayIndex then _G.__pa_logDayIndex = imgui.new.int(0) end
                        local daysMap, days = {}, { "Все дни" }
                        for _, log in ipairs(logs) do
                            local d = os.date("%d.%m.%Y", tonumber(log.time) or 0)
                            if not daysMap[d] then daysMap[d] = true; table.insert(days, d) end
                        end
                        table.sort(days, function(a,b)
                            if a == "Все дни" then return true end
                            if b == "Все дни" then return false end
                            local function parse(s) local d,m,y = s:match("(%d+)%.(%d+)%.(%d+)"); return tonumber(y), tonumber(m), tonumber(d) end
                            local ya,ma,da = parse(a); local yb,mb,db = parse(b)
                            if ya ~= yb then return ya>yb elseif ma~=mb then return ma>mb else return da>db end
                        end)
                        imgui.Text(u8"День:")
                        imgui.SameLine()
                        imgui.PushItemWidth(180)
                        local preview = days[_G.__pa_logDayIndex[0]+1] or days[1]
                        if imgui.BeginCombo(u8"##log_day_filter", u8(preview)) then
                            for i, d in ipairs(days) do
                                local sel = (_G.__pa_logDayIndex[0]+1) == i
                                if imgui.Selectable(u8(d), sel) then _G.__pa_logDayIndex[0] = i-1 end
                            end
                            imgui.EndCombo()
                        end
                        imgui.PopItemWidth()
                        _G.__pa_logDaysList = days -- сохраним для фильтра ниже
                    end

                    imgui.BeginChild("##Logs", imgui.ImVec2(-1, -1))
                    local searchText = u8:decode(str(search)):lower()
                    local found = 0
                    -- вычисляем временные рамки для фильтра
                    local function getBounds()
                        local idx = _G.__pa_logFilterIndex[0]
                        if idx == 0 then return nil, nil end
                        local now = os.time()
                        local t = os.date("*t", now)
                        local today0 = os.time{year=t.year, month=t.month, day=t.day, hour=0, min=0, sec=0}
                        if idx == 1 then -- Сегодня
                            return today0, today0 + 86400
                        elseif idx == 2 then -- Вчера
                            return today0 - 86400, today0
                        elseif idx == 3 then -- За 7 дней
                            return now - 7*86400, now + 1
                        elseif idx == 4 then -- За 30 дней
                            return now - 30*86400, now + 1
                        end
                        return nil, nil
                    end
                    local fromTs, toTs
                    do
                        local idx = _G.__pa_logDayIndex and _G.__pa_logDayIndex[0] or 0
                        if idx ~= 0 and _G.__pa_logDaysList then
                            local d = _G.__pa_logDaysList[idx+1]
                            if d and d ~= "Все дни" then
                                local dd,mm,yy = d:match("(%d+)%.(%d+)%.(%d+)")
                                dd,mm,yy = tonumber(dd), tonumber(mm), tonumber(yy)
                                fromTs = os.time{year=yy,month=mm,day=dd,hour=0,min=0,sec=0}
                                toTs = fromTs + 86400
                            end
                        end
                    end

                    for _, log in ipairs(logs) do
                        local msg = log.message or ""
                        local scn = log.scanner or ""
                        local passSearch = (searchText == "") or msg:lower():find(searchText, 1, true) or scn:lower():find(searchText, 1, true)
                        local passDate = true
                        if fromTs and toTs then
                            local ts = tonumber(log.time) or 0
                            passDate = (ts >= fromTs and ts < toTs)
                        end
                        if passSearch and passDate then
                            found = found + 1
                            imgui.TextColored(imgui.ImVec4(0.7, 0.7, 1, 1), u8(os.date("[%H:%M:%S]", log.time)))
                            imgui.SameLine()
                            imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8("[" .. scn .. "]"))
                            imgui.SameLine()
                            imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), u8(log.keyword or ""))
                            imgui.TextWrapped(u8(msg))
                            imgui.Separator()
                        end
                    end
                    if found == 0 and searchText ~= "" then
                        imgui.TextColored(imgui.ImVec4(1, 0.5, 0.5, 1), u8"Ничего не найдено")
                    elseif #logs == 0 then
                        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Логи пусты. Начните мониторинг.")
                    end
                    imgui.EndChild()
                    imgui.EndTabItem()
                end
                
                if imgui.BeginTabItem(u8"Сканеры") then
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Добавить новый сканер")
                    imgui.Separator()
                    imgui.PushItemWidth(300)
                    if imgui.InputTextWithHint(u8"##sname", u8"Название сканера", newScannerName, 64) then
                        -- Если введено только число (ID), автоматически подставим ник
                        local raw = u8:decode(str(newScannerName))
                        local id = tonumber(raw)
                        if id and tostring(id) == raw and sampIsPlayerConnected(id) then
                            local nick = sampGetPlayerNickname(id)
                            if nick and nick ~= '' then
                                imgui.StrCopy(newScannerName, u8(nick))
                            end
                        end
                    end
                    imgui.InputTextWithHint(u8"##skeys", u8"Ключевые слова через запятую", newScannerKeys, 256)
                    imgui.PopItemWidth()
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Пример: куплю,продам,обменяю")
                    end
                    
                    if imgui.Button(u8"Добавить сканер", imgui.ImVec2(200, 30)) then
                        local n = u8:decode(str(newScannerName))
                        local k = u8:decode(str(newScannerKeys))
                        if n ~= "" and k ~= "" then
                            scanners[n] = {
                                enabled = true,
                                keywords = k,
                                important = false,
                                -- new per-scanner options
                                mute = false,
                                cmdEnabled = false,
                                command = "",
                                -- optional sound override already supported
                                sound = nil
                            }
                            imgui.StrCopy(newScannerName, "")
                            imgui.StrCopy(newScannerKeys, "")
                            saveConfig()
                            sampAddChatMessage("[PA] Сканер '" .. n .. "' добавлен!", 0x00FF00)
                        else
                            sampAddChatMessage("[PA] Заполните все поля!", 0xFF6347)
                        end
                    end
                    
                    imgui.Spacing()
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8("Список сканеров (" .. (function() local c=0 for _ in pairs(scanners) do c=c+1 end return c end)() .. ")"))
                    imgui.Separator()
                    imgui.BeginChild("##Scanners", imgui.ImVec2(-1, 220), true)
                    local del = nil
                    local count = 0
                    for _ in pairs(scanners) do count = count + 1 end
                    
                    if count == 0 then
                        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"У вас пока нет сканеров.")
                    else
                        -- Вспомогательное состояние редактирования
                        if not _G.__pa_scEdit then _G.__pa_scEdit = {} end
                        for name, data in pairs(scanners) do
                            local st = _G.__pa_scEdit[name]
                            if not st then st = {}; _G.__pa_scEdit[name] = st end

                            -- Вкл/Выкл
                            local en = new.bool(data.enabled)
                            if imgui.Checkbox(u8"##en"..name, en) then 
                                data.enabled = en[0]
                                saveConfig()
                                sampAddChatMessage(data.enabled and "[PA] Сканер включен" or "[PA] Сканер выключен", data.enabled and 0x00FF00 or 0xFF6347)
                            end
                            if imgui.IsItemHovered() then imgui.SetTooltip(u8"Включить/выключить") end

                            imgui.SameLine()
                            -- Важность
                            local imp = new.bool(data.important)
                            if imgui.Checkbox(u8"[!]##"..name, imp) then 
                                data.important = imp[0]
                                saveConfig()
                                sampAddChatMessage(data.important and "[PA] Важность включена" or "[PA] Важность выключена", data.important and 0xFFFF00 or 0x808080)
                            end
                            if imgui.IsItemHovered() then imgui.SetTooltip(u8"Важный (показывать в DND)") end

                            imgui.SameLine()
                            -- Мут звука для этого сканера
                            local mute = new.bool(data.mute or false)
                            if imgui.Checkbox(u8"Без звука##"..name, mute) then
                                data.mute = mute[0]
                                saveConfig()
                            end
                            if imgui.IsItemHovered() then imgui.SetTooltip(u8"Отключить звук для этого сканера") end

                            imgui.SameLine()
                            -- Название + редактирование
                            if not st.editing then
                                imgui.TextColored(data.enabled and imgui.ImVec4(0, 1, 0, 1) or imgui.ImVec4(0.5, 0.5, 0.5, 1), u8(name))
                                imgui.SameLine()
                                if imgui.SmallButton(u8("Ред.##ed_"..name)) then
                                    st.editing = true
                                    st.nameBuf = st.nameBuf or imgui.new.char[64](u8(name))
                                    imgui.StrCopy(st.nameBuf, u8(name))
                                    st.keysBuf = st.keysBuf or imgui.new.char[256](u8(data.keywords or ""))
                                    imgui.StrCopy(st.keysBuf, u8(data.keywords or ""))
                                    st.cmdBuf = st.cmdBuf or imgui.new.char[128](u8(data.command or ""))
                                    imgui.StrCopy(st.cmdBuf, u8(data.command or ""))
                                end
                                imgui.Text(u8("   Ключи: " .. (data.keywords or "")))
                            else
                                imgui.PushItemWidth(220)
                                imgui.InputTextWithHint(u8("##name_"..name), u8"Название", st.nameBuf, 64)
                                imgui.PopItemWidth()
                                imgui.SameLine()
                                imgui.PushItemWidth(300)
                                imgui.InputTextWithHint(u8("##keys_"..name), u8"Ключи через запятую", st.keysBuf, 256)
                                imgui.PopItemWidth()
                                imgui.SameLine()
                                if imgui.SmallButton(u8("Сохранить##save_"..name)) then
                                    if not _G.__pa_pendingRename then _G.__pa_pendingRename = {} end
                                    local newName = u8:decode(str(st.nameBuf))
                                    local newKeys = u8:decode(str(st.keysBuf))
                                    if newName ~= "" and newKeys ~= "" then
                                        st.editing = false
                                        _G.__pa_pendingRename[name] = { to = newName, keys = newKeys }
                                    else
                                        sampAddChatMessage("[PA] Заполните название и ключи", 0xFF6347)
                                    end
                                end
                                imgui.SameLine()
                                if imgui.SmallButton(u8("Отмена##c_"..name)) then st.editing = false end
                            end

                            -- Команда при срабатывании
                            local cmden = new.bool(data.cmdEnabled or false)
                            if imgui.Checkbox(u8("Команда##cmden_"..name), cmden) then
                                data.cmdEnabled = cmden[0]
                                saveConfig()
                            end
                            if imgui.IsItemHovered() then imgui.SetTooltip(u8"Выполнить команду при срабатывании") end
                            imgui.SameLine()
                            if not st.cmdBuf then st.cmdBuf = imgui.new.char[128](u8(data.command or "")) end
                            imgui.PushItemWidth(260)
                            imgui.InputTextWithHint(u8("##cmd_"..name), u8"Команда (без /)", st.cmdBuf, 128)
                            imgui.PopItemWidth()
                            imgui.SameLine()
                            if imgui.Button(u8("Сохр.##cmds_"..name)) then
                                data.command = u8:decode(str(st.cmdBuf) or "")
                                saveConfig()
                                sampAddChatMessage("[PA] Команда сохранена", 0x00FF00)
                            end
                            imgui.SameLine()
                            if imgui.SmallButton(u8("Тест##cmdt_"..name)) then
                                local testCmd = u8:decode(str(st.cmdBuf) or "")
                                executeCommand(testCmd ~= "" and testCmd or data.command or "")
                            end

                            imgui.SameLine()
                            -- Кнопка настройки звука для конкретного сканера (персональный файл/системный)
                            if imgui.SmallButton(u8("Звук...##snd_"..name)) then
                                imgui.OpenPopup("snd_sc_"..name)
                            end
                            if imgui.BeginPopup("snd_sc_"..name) then
                                scanSystemSounds(); scanSounds()
                                imgui.Text(u8("Звук для сканера: "..name))
                                imgui.Separator()
                                -- По умолчанию
                                local isDefault = (data.sound == nil)
                                if imgui.Selectable(u8("По умолчанию (глобальный)"), isDefault) then
                                    data.sound = nil
                                    saveConfig()
                                end
                                imgui.Separator()
                                if #systemSounds > 0 then
                                    imgui.TextDisabled(u8"Системные звуки")
                                    for _, s in ipairs(systemSounds) do
                                        local sel = (data.sound == s.path)
                                        if imgui.Selectable(u8("(Система) "..s.label), sel) then
                                            data.sound = s.path
                                            saveConfig()
                                        end
                                    end
                                    imgui.Separator()
                                end
                                imgui.TextDisabled(u8"Свои файлы")
                                if #soundFiles == 0 then
                                    imgui.TextDisabled(u8"(Папка звуков пуста)")
                                else
                                    for _, fn in ipairs(soundFiles) do
                                        local sel = (data.sound == fn)
                                        if imgui.Selectable(u8(fn), sel) then
                                            data.sound = fn
                                            saveConfig()
                                        end
                                    end
                                end
                                imgui.Separator()
                                if imgui.SmallButton(u8"Проверить") then
                                    playNotifySound(data.sound)
                                end
                                imgui.SameLine()
                                if imgui.SmallButton(u8"Закрыть") then imgui.CloseCurrentPopup() end
                                imgui.EndPopup()
                            end

                            imgui.SameLine()
                            imgui.SetCursorPosX(imgui.GetWindowWidth() - 30)
                            if imgui.SmallButton(u8"X##"..name) then del = name end
                            if imgui.IsItemHovered() then imgui.SetTooltip(u8"Удалить") end
                            imgui.Separator()
                        end
                    end
                    if del then 
                        scanners[del] = nil
                        saveConfig()
                        sampAddChatMessage("[PA] Сканер '" .. del .. "' удалён!", 0xFF6347)
                    end
                    -- Применить отложенные переименования/обновления ключей
                    if _G.__pa_pendingRename then
                        for from, r in pairs(_G.__pa_pendingRename) do
                            local to = r.to or from
                            local keys = r.keys or ''
                            if to == from then
                                if scanners[from] then scanners[from].keywords = keys end
                                saveConfig()
                                sampAddChatMessage("[PA] Сканер обновлён: "..from, 0x00FF00)
                            else
                                if scanners[to] and not (to == from) then
                                    sampAddChatMessage("[PA] Сканер с именем '"..to.."' уже существует", 0xFF6347)
                                else
                                    local d = scanners[from]
                                    if d then
                                        scanners[to] = d
                                        scanners[from] = nil
                                        scanners[to].keywords = keys
                                        if _G.__pa_scEdit and _G.__pa_scEdit[from] then
                                            _G.__pa_scEdit[to] = _G.__pa_scEdit[from]
                                            _G.__pa_scEdit[from] = nil
                                        end
                                        saveConfig()
                                        sampAddChatMessage(string.format("[PA] Сканер переименован: %s -> %s", from, to), 0x00FF00)
                                    end
                                end
                            end
                        end
                        _G.__pa_pendingRename = nil
                    end
                    imgui.EndChild()
                    
                    imgui.Spacing()
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Заметки и привязка")
                    imgui.Separator()
                    imgui.PushItemWidth(200)
                    if imgui.InputTextWithHint(u8"##nnick", u8"Ник или ID игрока", newNoteNick, 64) then
                        local input = u8:decode(str(newNoteNick))
                        local id = tonumber(input)
                        if id and sampIsPlayerConnected(id) then
                            local nick = sampGetPlayerNickname(id)
                            if nick then
                                imgui.StrCopy(newNoteNick, u8(nick))
                            end
                        end
                    end
                    imgui.SameLine()
                    imgui.PushItemWidth(400)
                    imgui.InputTextWithHint(u8"##ntext", u8"Текст заметки", newNoteText, 256)
                    imgui.PopItemWidth()
                    imgui.PopItemWidth()
                    imgui.SameLine()
                    if imgui.Button(u8"Добавить заметку", imgui.ImVec2(150, 25)) then
                        local n = u8:decode(str(newNoteNick))
                        local maybeId = tonumber(n)
                        if maybeId and tostring(maybeId) == n and sampIsPlayerConnected(maybeId) then
                            local realNick = sampGetPlayerNickname(maybeId)
                            if realNick and realNick ~= '' then n = realNick end
                        end
                        local t = u8:decode(str(newNoteText))
                        if n ~= "" and t ~= "" then
                            notes[n] = t
                            imgui.StrCopy(newNoteNick, "")
                            imgui.StrCopy(newNoteText, "")
                            saveConfig()
                            sampAddChatMessage(string.format("[PA] %s -> %s", n, t), 0x00FF00)
                        else
                            sampAddChatMessage("[PA] Заполните все поля!", 0xFF6347)
                        end
                    end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Можно указывать ник или ID игрока")
                    end
                    
                    imgui.BeginChild("##Notes", imgui.ImVec2(-1, 0), true)
                    local ndel = nil
                    local ncount = 0
                    for _ in pairs(notes) do ncount = ncount + 1 end
                    
                    if ncount == 0 then
                        imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Заметок пока нет")
                    else
                        for nick, note in pairs(notes) do
                            local display = nick
                            local asId = tonumber(nick)
                            if asId and sampIsPlayerConnected(asId) then
                                local nk = sampGetPlayerNickname(asId)
                                if nk and nk ~= '' then display = nk end
                            end
                            imgui.TextColored(imgui.ImVec4(0, 1, 1, 1), u8(display))
                            imgui.SameLine()
                            imgui.Text(u8(" -> " .. note))
                            imgui.SameLine()
                            imgui.SetCursorPosX(imgui.GetWindowWidth() - 30)
                            if imgui.SmallButton(u8"X##n"..nick) then ndel = nick end
                            if imgui.IsItemHovered() then imgui.SetTooltip(u8"Удалить") end
                        end
                    end
                    if ndel then 
                        notes[ndel] = nil
                        saveConfig()
                        sampAddChatMessage("[PA] Заметка удалена!", 0xFF6347)
                    end
                    imgui.EndChild()
                    imgui.EndTabItem()
                end
                
                if imgui.BeginTabItem(u8"Настройки") then
                    imgui.BeginChild("##SettingsScroll", imgui.ImVec2(-1, -1), true)
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Общие настройки")
                    imgui.Separator()
                    if imgui.Checkbox(u8"Включить мониторинг чата", monitoring) then saveConfig() end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Включает/отключает сканирование чата")
                    end
                    
                    if imgui.Checkbox(u8"Игнорировать упоминания о себе", ignoreSelf) then saveConfig() end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Не реагировать на сообщения, где упоминается ваш ник")
                    end
                    
                    if imgui.Checkbox(u8"Уведомлять при упоминании моего ID/ника", selfMonitorEnabled) then 
                        saveConfig()
                        if selfMonitorEnabled[0] then
                            showToast("Авто-мониторинг", "Теперь вы будете получать уведомления при упоминании вашего ID или ника")
                        end
                    end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Автоматически отслеживает упоминания вашего ID (например 112 или 1-1-2) и ника (Ozzy, Ozzy_Deadman, Ozzy Deadman)")
                    end
                    
                    if imgui.Checkbox(u8"Режим 'Не беспокоить' (DND)", dndMode) then saveConfig() end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Показывать только важные уведомления (с меткой [!])")
                    end
                    
                    imgui.Spacing()
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Уведомления")
                    imgui.Separator()
                    -- Две колонки: слева переключатели, справа выбор звука и кнопки
                    imgui.Columns(2, "notif_cols", false)
                    -- Левая колонка
                    if imgui.Checkbox(u8"Включить звук", soundEnabled) then saveConfig() end
                    if imgui.Checkbox(u8"Показывать тосты", toastEnabled) then saveConfig() end
                    if imgui.Checkbox(u8"Анимация окна", animEnabled) then saveConfig() end

                    imgui.NextColumn()
                    -- Правая колонка: выбор звука (системные + свои)
                    do
                        if not _G.__pa_lastSoundScan or (os.clock() - _G.__pa_lastSoundScan) > 2.0 then
                            scanSystemSounds()
                            scanSounds()
                            _G.__pa_lastSoundScan = os.clock()
                        end
                        local currentVal = (config and config.main and config.main.soundFile) or "notify.wav"

                        local choices = {}
                        if #systemSounds > 0 then
                            table.insert(choices, { header = true, label = "Системные звуки" })
                            for _, s in ipairs(systemSounds) do
                                table.insert(choices, { label = s.label, value = s.path })
                            end
                        end
                        table.insert(choices, { header = true, label = "Свои файлы" })
                        if #soundFiles == 0 then
                            table.insert(choices, { label = "notify.wav (по умолчанию)", value = "notify.wav" })
                        else
                            for _, fn in ipairs(soundFiles) do
                                table.insert(choices, { label = fn, value = fn })
                            end
                        end

                        imgui.Text(u8"Звук уведомления:")
                        imgui.SameLine()
                        imgui.PushItemWidth(300)
                        local preview = currentVal
                        -- Показываем только имя файла для системных путей
                        if currentVal:match("^%a:[/\\]") then
                            local base = currentVal:match("[^/\\]+$") or currentVal
                            preview = "(Система) " .. base
                        end
                        if imgui.BeginCombo(u8"##snd_combo", u8(preview)) then
                            for _, opt in ipairs(choices) do
                                if opt.header then
                                    imgui.TextDisabled(u8(opt.label))
                                    imgui.Separator()
                                else
                                    local selected = (opt.value == currentVal)
                                    if imgui.Selectable(u8(opt.label), selected) then
                                        if not config then config = {} end
                                        if not config.main then config.main = {} end
                                        config.main.soundFile = opt.value
                                        saveConfig()
                                        currentVal = opt.value
                                    end
                                end
                            end
                            imgui.EndCombo()
                        end
                        imgui.PopItemWidth()

                        -- Громкость
                        do
                            if not _G.__pa_volume then _G.__pa_volume = imgui.new.int(pickn(config.main.volumePercent, 100)) else _G.__pa_volume[0] = pickn(config.main.volumePercent, _G.__pa_volume[0]) end
                            imgui.Text(u8"Громкость:")
                            imgui.SameLine()
                            imgui.PushItemWidth(240)
                            if imgui.SliderInt(u8"##vol", _G.__pa_volume, 0, 200) then
                                config.main.volumePercent = _G.__pa_volume[0]
                                saveConfig()
                            end
                            imgui.PopItemWidth()
                        end

                        -- Кнопки
                        if imgui.Button(u8"Открыть папку звуков", imgui.ImVec2(210, 25)) then
                            ensureDir(CONFIG.SOUND_DIR)
                            lua_thread.create(function()
                                os.execute('explorer.exe "' .. CONFIG.SOUND_DIR .. '"')
                            end)
                        end
                        imgui.SameLine()
                        if imgui.Button(u8"Открыть системные звуки", imgui.ImVec2(230, 25)) then
                            local sys = os.getenv('WINDIR') and (os.getenv('WINDIR') .. "\\Media") or "C:\\Windows\\Media"
                            lua_thread.create(function()
                                os.execute('explorer.exe "' .. sys .. '"')
                            end)
                        end

                        if imgui.Button(u8"Проверить звук", imgui.ImVec2(210, 25)) then
                            playNotifySound(true)
                        end
                    end
                    imgui.Columns(1)
                    imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), u8"Поддерживаются WAV и MP3 (любой длительности). Если файл не найден — играет системный звук.")

                    if imgui.CollapsingHeader(u8"Тосты — размер и позиция") then
                        local m = config.main
                        
                        -- Чекбокс для показа тоста предпросмотра
                        if not _G.__pa_showToastPreview then _G.__pa_showToastPreview = imgui.new.bool(false) end
                        if imgui.Checkbox(u8"Показать тост предпросмотра", _G.__pa_showToastPreview) then 
                            if _G.__pa_showToastPreview[0] then
                                showToast("Предпросмотр", "Настраивайте параметры в реальном времени")
                            end
                        end
                        
                        imgui.PushItemWidth(120)
                        if not _G.__pa_tw then
                            _G.__pa_tw = imgui.new.int(pickn(m.toastWidth, 250))
                            _G.__pa_th = imgui.new.int(pickn(m.toastHeight, 50))
                            _G.__pa_mx = imgui.new.int(pickn(m.toastMarginX, 10))
                            _G.__pa_my = imgui.new.int(pickn(m.toastMarginY, 10))
                            _G.__pa_td = imgui.new.int(pickn(m.toastDuration, 5))
                        end
                        if imgui.InputInt(u8"Ширина", _G.__pa_tw) then 
                            m.toastWidth = math.max(160, _G.__pa_tw[0])
                            saveConfig()
                            if _G.__pa_showToastPreview[0] then
                                showToast("Предпросмотр", string.format("Ширина: %d", m.toastWidth))
                            end
                        end
                        imgui.SameLine()
                        if imgui.InputInt(u8"Высота", _G.__pa_th) then 
                            m.toastHeight = math.max(36, _G.__pa_th[0])
                            saveConfig()
                            if _G.__pa_showToastPreview[0] then
                                showToast("Предпросмотр", string.format("Высота: %d", m.toastHeight))
                            end
                        end
                        if imgui.InputInt(u8"Отступ X", _G.__pa_mx) then 
                            m.toastMarginX = math.max(0, _G.__pa_mx[0])
                            saveConfig()
                            if _G.__pa_showToastPreview[0] then
                                showToast("Предпросмотр", string.format("Отступ X: %d", m.toastMarginX))
                            end
                        end
                        imgui.SameLine()
                        if imgui.InputInt(u8"Отступ Y", _G.__pa_my) then 
                            m.toastMarginY = math.max(0, _G.__pa_my[0])
                            saveConfig()
                            if _G.__pa_showToastPreview[0] then
                                showToast("Предпросмотр", string.format("Отступ Y: %d", m.toastMarginY))
                            end
                        end
                        if imgui.InputInt(u8"Длительность, сек", _G.__pa_td) then 
                            m.toastDuration = math.max(1, _G.__pa_td[0])
                            saveConfig()
                        end
                        imgui.PopItemWidth()
                        if imgui.Button(u8"Сохранить тосты") then
                            m.toastWidth  = math.max(160, _G.__pa_tw[0])
                            m.toastHeight = math.max(36,  _G.__pa_th[0])
                            m.toastMarginX= math.max(0,   _G.__pa_mx[0])
                            m.toastMarginY= math.max(0,   _G.__pa_my[0])
                            m.toastDuration=math.max(1,   _G.__pa_td[0])
                            saveConfig()
                            showToast("Настройки тостов", "Сохранены")
                        end
                        imgui.SameLine()
                        if imgui.Button(u8"Тест тоста") then
                            showToast("Пример уведомления", "Это демонстрационный тост")
                        end
                        imgui.SameLine()
                        if imgui.Button(u8"Сброс тоста") then
                            -- Значения по умолчанию
                            m.toastWidth   = 250
                            m.toastHeight  = 50
                            m.toastMarginX = 10
                            m.toastMarginY = 10
                            m.toastDuration= 5
                            -- Обновим поля ввода, если уже созданы
                            if _G.__pa_tw then _G.__pa_tw[0] = m.toastWidth end
                            if _G.__pa_th then _G.__pa_th[0] = m.toastHeight end
                            if _G.__pa_mx then _G.__pa_mx[0] = m.toastMarginX end
                            if _G.__pa_my then _G.__pa_my[0] = m.toastMarginY end
                            if _G.__pa_td then _G.__pa_td[0] = m.toastDuration end
                            saveConfig()
                            showToast("Тосты", "Параметры сброшены по умолчанию")
                        end
                        -- Следование за курсором и фиксация кликом
                        do
                            local tf = pickb(m.toastFollowCursor, false)
                            if not _G.__pa_tfollow then _G.__pa_tfollow = imgui.new.bool(tf) else _G.__pa_tfollow[0] = tf end
                            if imgui.Checkbox(u8"Следовать за курсором (ЛКМ — закрепить)", _G.__pa_tfollow) then
                                m.toastFollowCursor = _G.__pa_tfollow[0]
                                saveConfig()
                            end
                            imgui.SameLine()
                            if imgui.SmallButton(u8"Отвязать позицию") then
                                m.toastAnchor = "bottom-right"
                                m.toastAbsX, m.toastAbsY = nil, nil
                                m.toastFollowCursor = false
                                saveConfig()
                                showToast("Тосты", "Якорь сброшен")
                            end
                            if m.toastAnchor == "absolute" and m.toastAbsX and m.toastAbsY then
                                imgui.Text(u8(string.format("Текущая позиция: X=%d, Y=%d", m.toastAbsX, m.toastAbsY)))
                            end
                        end
                    end

                    if imgui.CollapsingHeader(u8"Окно — позиция и размер") then
                        local m = config.main
                        if m.rememberWindow == nil then m.rememberWindow = true end
                        if not _G.__pa_rem then _G.__pa_rem = imgui.new.bool(pickb(m.rememberWindow, true)) end
                        if imgui.Checkbox(u8"Запоминать позицию и размер", _G.__pa_rem) then
                            m.rememberWindow = _G.__pa_rem[0]
                            saveConfig()
                        end
                        
                        -- Окно предпросмотра
                        if not _G.__pa_showPreview then _G.__pa_showPreview = imgui.new.bool(false) end
                        if imgui.Checkbox(u8"Показать окно предпросмотра", _G.__pa_showPreview) then end
                        
                        imgui.PushItemWidth(120)
                        if not _G.__pa_wx then
                            _G.__pa_wx = imgui.new.int(pickn(m.winX, -1))
                            _G.__pa_wy = imgui.new.int(pickn(m.winY, -1))
                            _G.__pa_ww = imgui.new.int(pickn(m.winW, -1))
                            _G.__pa_wh = imgui.new.int(pickn(m.winH, -1))
                        end
                        
                        -- Синхронизация с реальным окном если двигаем мышкой
                        if _G.__pa_showPreview[0] then
                            local wp, ws = imgui.GetWindowPos(), imgui.GetWindowSize()
                            _G.__pa_wx[0] = math.floor(wp.x)
                            _G.__pa_wy[0] = math.floor(wp.y)
                            _G.__pa_ww[0] = math.floor(ws.x)
                            _G.__pa_wh[0] = math.floor(ws.y)
                        end
                        
                        if imgui.InputInt(u8"X", _G.__pa_wx) then
                            if _G.__pa_showPreview[0] then
                                m.winX = _G.__pa_wx[0]
                                imgui.SetWindowPos(imgui.ImVec2(_G.__pa_wx[0], _G.__pa_wy[0]))
                            end
                        end
                        imgui.SameLine()
                        if imgui.InputInt(u8"Y", _G.__pa_wy) then
                            if _G.__pa_showPreview[0] then
                                m.winY = _G.__pa_wy[0]
                                imgui.SetWindowPos(imgui.ImVec2(_G.__pa_wx[0], _G.__pa_wy[0]))
                            end
                        end
                        if imgui.InputInt(u8"W", _G.__pa_ww) then
                            if _G.__pa_showPreview[0] then
                                m.winW = math.max(400, _G.__pa_ww[0])
                                imgui.SetWindowSize(imgui.ImVec2(m.winW, m.winH or 600))
                            end
                        end
                        imgui.SameLine()
                        if imgui.InputInt(u8"H", _G.__pa_wh) then
                            if _G.__pa_showPreview[0] then
                                m.winH = math.max(300, _G.__pa_wh[0])
                                imgui.SetWindowSize(imgui.ImVec2(m.winW or 800, m.winH))
                            end
                        end
                        imgui.PopItemWidth()
                        if imgui.Button(u8"Применить к окну") then
                            m.winX, m.winY, m.winW, m.winH = _G.__pa_wx[0], _G.__pa_wy[0], math.max(400, _G.__pa_ww[0]), math.max(300, _G.__pa_wh[0])
                            saveConfig()
                            showToast("Окно", "Позиция/размер применены")
                        end
                        imgui.SameLine()
                        if imgui.Button(u8"Центрировать") then
                            m.winX, m.winY = sizeX/2 - 450, sizeY/2 - 325
                            saveConfig()
                            if _G.__pa_wx and _G.__pa_wy then
                                _G.__pa_wx[0] = m.winX; _G.__pa_wy[0] = m.winY
                            end
                        end
                        imgui.Separator()
                        -- Перенесено сюда: Редактирование тоста мышью
                        do
                            local ed = imgui.new.bool(pickb(m.toastEdit, false))
                            if imgui.Checkbox(u8"Редактировать тост мышью", ed) then
                                m.toastEdit = ed[0]
                                saveConfig()
                            end
                            if ed[0] then imgui.SameLine(); imgui.TextColored(imgui.ImVec4(1,1,0,1), u8"Режим редактирования включён") end
                        end
                    end
                    
                    imgui.Spacing()
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"TELEGRAM БОТ")
                    imgui.Separator()
                    if imgui.Checkbox(u8"Telegram уведомления", telegramEnabled) then saveConfig() end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Отправлять уведомления в Telegram при срабатывании сканера")
                    end
                    
                    imgui.PushItemWidth(400)
                    if imgui.InputTextWithHint(u8"##ttoken", u8"Bot Token (получить у @BotFather)", telegramToken, 256, imgui.InputTextFlags.Password) then
                        saveConfig()
                    end
                    if imgui.InputTextWithHint(u8"##tchat", u8"Chat ID (узнать у @userinfobot)", telegramChat, 256) then
                        saveConfig()
                    end
                    imgui.PopItemWidth()
                    
                    if imgui.Button(u8"Сохранить настройки Telegram", imgui.ImVec2(-1, 25)) then 
                        saveConfig()
                        sampAddChatMessage("[PA] Telegram настройки сохранены!", 0x00FF00)
                    end
                    imgui.SameLine()
                    if imgui.Button(u8"Проверить Telegram", imgui.ImVec2(200, 25)) then
                        local token = u8:decode(str(telegramToken))
                        local chatId = u8:decode(str(telegramChat))
                        if token == '' or chatId == '' then
                            sampAddChatMessage("[PA] Укажите Bot Token и Chat ID для проверки Telegram", 0xFF6347)
                        else
                            local nick = "Игрок"
                            local res, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
                            if res then
                                local n = sampGetPlayerNickname(myId)
                                if n and n ~= '' then nick = n end
                            end
                            pcall(sendTelegram, "Тест", "Проверка", "Тестовое сообщение от " .. nick)
                            sampAddChatMessage("[PA] Тестовое сообщение отправлено в Telegram", 0x00FF00)
                        end
                    end
                    
                    imgui.Spacing()
                    imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), u8"Управление")
                    imgui.Separator()
                    do
                        local name1 = vkeys.id_to_name(hotkey[0]) or "—"
                        local name2 = (hotkey2[0] ~= 0 and (" + " .. (vkeys.id_to_name(hotkey2[0]) or "?")) or "")
                        imgui.Text(u8("Горячая клавиша: " .. name1 .. name2))
                        imgui.SameLine()
                        if imgui.Button(u8"Изменить") then
                            _G.__pa_capHot = {active=true, first=0, second=0, last=0}
                        end
                        if _G.__pa_capHot and _G.__pa_capHot.active then
                            imgui.SameLine()
                            imgui.TextColored(imgui.ImVec4(1,1,0,1), u8"(нажмите 1–2 клавиши)")
                            -- Сканируем доступные VK
                            local function scanVK()
                                local function try(vk)
                                    if wasKeyPressed(vk) then
                                        if _G.__pa_capHot.first == 0 then _G.__pa_capHot.first = vk
                                        elseif _G.__pa_capHot.second == 0 and vk ~= _G.__pa_capHot.first then _G.__pa_capHot.second = vk end
                                    end
                                end
                                for vk=0x08,0xFE do -- Backspace..OEM
                                    try(vk)
                                end
                            end
                            scanVK()
                            -- Позволяем отменить ESC и показываем текущий выбор
                            if wasKeyPressed(vkeys.VK_ESCAPE) then _G.__pa_capHot.active = false end
                            local fName = vkeys.id_to_name(_G.__pa_capHot.first) or "—"
                            local sName = (_G.__pa_capHot.second ~= 0 and (" + "..(vkeys.id_to_name(_G.__pa_capHot.second) or "?")) or "")
                            imgui.SameLine(); imgui.Text(u8("["..fName..sName.."]"))
                            imgui.SameLine()
                            if imgui.Button(u8"Сохранить комбинацию") then
                                hotkey[0] = _G.__pa_capHot.first ~= 0 and _G.__pa_capHot.first or hotkey[0]
                                hotkey2[0] = _G.__pa_capHot.second or 0
                                saveConfig()
                                _G.__pa_capHot.active = false
                            end
                            imgui.SameLine()
                            if imgui.Button(u8"Сброс") then
                                hotkey2[0] = 0
                                saveConfig()
                                _G.__pa_capHot.active = false
                            end
                            imgui.SameLine()
                            if imgui.Button(u8"Отмена") then _G.__pa_capHot.active = false end
                        end
                    end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Клавиша для открытия окна")
                    end
                    
                    imgui.PushItemWidth(200)
                    if imgui.InputTextWithHint(u8"##cmd", u8"Команда (без /)", openCommand, 32) then
                        saveConfig()
                    end
                    imgui.PopItemWidth()
                    imgui.SameLine()
                    if imgui.Button(u8"Сохранить команду", imgui.ImVec2(150, 20)) then
                        local newCmd = u8:decode(str(openCommand))
                        if newCmd ~= "" and newCmd ~= lastCmd then
                            saveConfig()
                            registerCommand()
                            sampAddChatMessage("[PA] Команда изменена на: /" .. newCmd, 0x00FF00)
                        end
                    end
                    imgui.SameLine()
                    imgui.TextDisabled(u8"(?)")
                    if imgui.IsItemHovered() then
                        imgui.SetTooltip(u8"Команда для открытия главного окна")
                    end
                    
                    imgui.Separator()
                    if imgui.CollapsingHeader(u8"Палитра цветов") then
                        -- Палитра
                        local function colEdit(label, key, def)
                            if not _G.__pa_colorBufs then _G.__pa_colorBufs = {} end
                            if not config.main.colors then config.main.colors = {} end
                            local buf = _G.__pa_colorBufs[key]
                            if not buf then
                                local c = config.main.colors[key]
                                if c and #c == 4 then
                                    buf = imgui.new.float[4](c[1], c[2], c[3], c[4])
                                else
                                    buf = imgui.new.float[4](def.x, def.y, def.z, def.w)
                                end
                                _G.__pa_colorBufs[key] = buf
                            end
                            imgui.PushItemWidth(220)
                            local changed = imgui.ColorEdit4(u8(label .. "##" .. key), buf, imgui.ColorEditFlags.AlphaBar)
                            imgui.PopItemWidth()
                            imgui.SameLine()
                            local reset = imgui.SmallButton(u8("Сброс##col_" .. key))
                            if changed or reset then
                                if reset then
                                    buf[0], buf[1], buf[2], buf[3] = def.x, def.y, def.z, def.w
                                end
                                config.main.colors[key] = { buf[0], buf[1], buf[2], buf[3] }
                                saveConfig()
                            end
                        end
                        colEdit("Окно", 'WindowBg', imgui.ImVec4(0.06,0.06,0.08,0.95))
                        colEdit("Рамка", 'Border', imgui.ImVec4(0.2,0.5,1,0.5))
                        colEdit("Заголовок", 'TitleBg', imgui.ImVec4(0.1,0.1,0.15,1))
                        colEdit("Заголовок активный", 'TitleBgActive', imgui.ImVec4(0.15,0.3,0.6,1))
                        colEdit("Кнопка", 'Button', imgui.ImVec4(0.2,0.4,0.8,0.8))
                        colEdit("Кнопка наведение", 'ButtonHovered', imgui.ImVec4(0.3,0.5,0.9,1))
                        colEdit("Кнопка нажата", 'ButtonActive', imgui.ImVec4(0.15,0.35,0.7,1))
                        colEdit("Поле", 'FrameBg', imgui.ImVec4(0.1,0.1,0.15,1))
                        colEdit("Поле наведение", 'FrameBgHovered', imgui.ImVec4(0.2,0.2,0.3,1))
                        colEdit("Поле активное", 'FrameBgActive', imgui.ImVec4(0.15,0.15,0.25,1))
                        colEdit("Тост фон", 'ToastBg', imgui.ImVec4(0.1,0.1,0.1,0.9))
                        colEdit("Тост заголовок", 'ToastTitle', imgui.ImVec4(1,1,1,1))
                        colEdit("Тост текст", 'ToastText', imgui.ImVec4(0.8,0.8,0.8,1))
                    end

                    -- Режим публикации: скрываем отладочные детали
                    imgui.TextDisabled(u8("Сохранено: " .. (lastSave ~= 0 and os.date("%H:%M:%S", lastSave) or "—")))
                    if imgui.Button(u8"Сохранить все настройки", imgui.ImVec2(-1, 30)) then 
                        saveConfig()
                        sampAddChatMessage("[PA] Все настройки сохранены!", 0x00FF00)
                    end
                    imgui.EndChild()
                    imgui.EndTabItem()
                end

                if imgui.BeginTabItem(u8"Справка") then
                    imgui.BeginChild("##help_scroll", imgui.ImVec2(0, 0), true)
                    
                    imgui.TextColored(imgui.ImVec4(0.2, 0.8, 1, 1), u8"Personal Assistant v9.2 — Справка")
                    imgui.Separator()

                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Что делает скрипт")
                    imgui.BulletText(u8"Сканирует чат по вашим сканерам и показывает уведомления (тосты, звук, Telegram)")
                    imgui.BulletText(u8"Ведёт логи с фильтром по дате")
                    imgui.BulletText(u8"Заметки по игрокам: показывает подсказку, когда игрок пишет в чат")
                    imgui.BulletText(u8"Автоматически отслеживает упоминания вашего ID и никнейма")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Быстрый старт")
                    imgui.BulletText(u8"1. Откройте вкладку 'Сканеры' ? добавьте сканер (название + ключи через запятую)")
                    imgui.BulletText(u8"2. Во вкладке 'Настройки' включите звук/тосты при необходимости")
                    imgui.BulletText(u8"3. Установите горячую клавишу и команду для открытия окна")
                    imgui.BulletText(u8"4. Для Telegram укажите Bot Token и Chat ID, затем нажмите 'Проверить Telegram'")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Автомониторинг ID/ника")
                    imgui.BulletText(u8"Включите 'Уведомлять при упоминании моего ID/ника' в настройках")
                    imgui.BulletText(u8"Скрипт автоматически определит ваш ID и никнейм")
                    imgui.BulletText(u8"Поддерживаются форматы: '263', '2-6-3', 'Nick_Name', 'Nick', 'Nick Name'")
                    imgui.BulletText(u8"Уведомления приходят в Telegram с полной информацией о сообщении")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Тосты и позиция")
                    imgui.BulletText(u8"'Следовать за курсором' — тост появляется у мыши, ЛКМ закрепляет позицию")
                    imgui.BulletText(u8"'Редактировать тост мышью' — перетащите/измените размер, всё сохранится автоматически")
                    imgui.BulletText(u8"Размер/отступы/длительность — в секции 'Тосты — размер и позиция'")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Звук и громкость")
                    imgui.BulletText(u8"Поддерживаются WAV и MP3, можно выбирать системные звуки или свои файлы")
                    imgui.BulletText(u8"Громкость 0–200% (внутренний мастер-уровень)")
                    imgui.BulletText(u8"Кнопка 'Проверить звук' воспроизводит звук всегда, даже при выключенном звуке")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Телеграм")
                    imgui.BulletText(u8"1. Создайте бота у @BotFather и получите Bot Token")
                    imgui.BulletText(u8"2. Узнайте свой Chat ID")
                    imgui.BulletText(u8"3. Введите данные в настройках (автосохранение)")
                    imgui.BulletText(u8"4. Нажмите 'Проверить Telegram' для теста")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), u8"Автосохранение")
                    imgui.BulletText(u8"Все изменения сохраняются автоматически")
                    imgui.BulletText(u8"Настройки сканеров, Telegram, звука — сохраняются мгновенно")
                    imgui.BulletText(u8"Позиция и размер окна — сохраняются раз в секунду")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(0.4, 1, 0.4, 1), u8"Совет")
                    imgui.TextWrapped(u8"Если окно открывается со 2-го раза: не используйте хоткей, совпадающий с клавишами ввода команды. После команды хоткеи блокируются на ~0.6 сек от повторного срабатывания.")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 0.7, 0.2, 1), u8"Характеристики")
                    imgui.BulletText(u8"Версия: 9.2")
                    imgui.BulletText(u8"Автор: Arizona Helper Team")
                    imgui.BulletText(u8"Зависимости: mimgui, encoding, effil, vkeys, sampev, inicfg, lfs, ffi, json, bit")
                    imgui.BulletText(u8"Конфигурация: config\\personalassist.ini")
                    imgui.BulletText(u8"Логи: config\\pa_logs.json")

                    imgui.Spacing(); imgui.Separator()
                    imgui.TextColored(imgui.ImVec4(1, 0.7, 0.2, 1), u8"Поддержка")
                    imgui.TextWrapped(u8"Personal Assistant — удобный помощник для Arizona RP. Поддержите проект и делитесь отзывами — это помогает развивать новые функции!")

                    imgui.EndChild()
                    imgui.EndTabItem()
                end
                
                -- Раздел 'Справка' удалён для публикации
                
                imgui.EndTabBar()
            end
            -- Синхронизируем позицию/размер окна в конфиг, если включено запоминание
            if __mainOpen then
                local m = config and config.main or {}
                if pickb(m.rememberWindow, true) then
                    local wp2, ws2 = imgui.GetWindowPos(), imgui.GetWindowSize()
                    local changed = (m.winX ~= wp2.x) or (m.winY ~= wp2.y) or (m.winW ~= ws2.x) or (m.winH ~= ws2.y)
                    if changed then
                        m.winX, m.winY, m.winW, m.winH = wp2.x, wp2.y, ws2.x, ws2.y
                        -- экономим записи: сохраняем не на каждый кадр, а раз в 1 сек.
                        if not _G.__pa_lastPosSaveClock then _G.__pa_lastPosSaveClock = 0 end
                        if os.clock() - _G.__pa_lastPosSaveClock > 1.0 then
                            saveConfig()
                            _G.__pa_lastPosSaveClock = os.clock()
                        end
                    end
                end
            end
            imgui.End()
            imgui.PopStyleColor(10)
        end
    end
end)

local function registerCommand()
    local cmd = u8:decode(str(openCommand))
    if cmd == "" or cmd == lastCmd then return end
    if lastCmd ~= "" then sampUnregisterChatCommand(lastCmd) end
    sampRegisterChatCommand(cmd, function()
        _G.__pa_hotkeyBlockUntil = os.clock() + 0.6 -- блокируем хоткеи на короткое время после команды
        toggleWindow()
    end)
    lastCmd = cmd
end

function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(100) end
    
    ensureDir(config_dir)
    ensureDir(CONFIG.SOUND_DIR)
    ensureDir(CONFIG.THEME_DIR)
    
    loadConfig()
    local placementFixedOnLoad = sanitizeWindowPlacement(config and config.main)
    if placementFixedOnLoad then saveConfig() end
    scanThemes()
    scanSounds()
    scanSystemSounds()
    
    imgui.OnInitialize(function() 
        imgui.GetIO().IniFilename = nil
        local style = imgui.GetStyle()
        style.WindowRounding = 10
        style.FrameRounding = 6
        style.ScrollbarRounding = 8
        style.GrabRounding = 6
    end)
    
    registerCommand()
    
    sampAddChatMessage("[PA] Personal Assistant v9.2 загружен! Открыть: /" .. u8:decode(str(openCommand)) .. " или клавиши: " .. (vkeys.id_to_name(hotkey[0]) or "—") .. (hotkey2[0]~=0 and (" + "..(vkeys.id_to_name(hotkey2[0]) or "?")) or ""), 0x00FF00)
    -- Тестовая команда для проверки Telegram
    sampRegisterChatCommand('telegram', function()
        local token = u8:decode(str(telegramToken))
        local chatId = u8:decode(str(telegramChat))
        if token == '' or chatId == '' then
            sampAddChatMessage("[PA] Укажите Bot Token и Chat ID в настройках для /telegram", 0xFF6347)
            return
        end
        local _, myId = sampGetPlayerIdByCharHandle(PLAYER_PED)
        local nick = (myId and sampGetPlayerNickname(myId)) or "Игрок"
        pcall(sendTelegram, "Тест", "Проверка", "Тестовое сообщение от " .. (nick or "Игрок"))
        sampAddChatMessage("[PA] Тестовое сообщение отправлено в Telegram", 0x00FF00)
    end)
    
    -- Обновление своего ID и ника каждые 5 секунд
    lua_thread.create(function()
        while true do
            wait(5000)  -- Увеличено до 5 секунд для снижения нагрузки
            if selfMonitorEnabled[0] then
                local res, id = sampGetPlayerIdByCharHandle(PLAYER_PED)
                if res and id and id > 0 then
                    myId = id
                    local nick = sampGetPlayerNickname(id)
                    if nick and nick ~= "" then
                        myNick = nick
                    end
                else
                    -- Если ID невалидный, сбрасываем
                    if myId <= 0 then
                        myId = -1
                        myNick = ""
                    end
                end
            else
                -- Если автомониторинг выключен, сбрасываем
                myId = -1
                myNick = ""
            end
        end
    end)
    
    while true do
        wait(0)
        -- Выполнение отложенных чат-команд безопасно в главном цикле
        if #pendingCmds > 0 and os.clock() >= (nextCmdTime or 0) then
            local s = table.remove(pendingCmds, 1)
            if s and s ~= '' then
                -- Слэш-команды обрабатываем как ввод (работают системные /q, /rec и т.п.)
                if s:sub(1,1) == '/' then
                    pcall(sampProcessChatInput, s)
                else
                    pcall(sampSendChat, s)
                end
            end
            nextCmdTime = os.clock() + 0.25
        end
        registerCommand()
        do
            local hk1 = hotkey[0]
            local hk2 = hotkey2[0]
            local capturing = (_G.__pa_capHot and _G.__pa_capHot.active) or false
            local suppress = (_G.__pa_hotkeyBlockUntil and os.clock() < _G.__pa_hotkeyBlockUntil)
            if not capturing and not suppress then
                if hk1 ~= 0 and hk2 ~= 0 then
                    local bothDown = isKeyDown(hk1) and isKeyDown(hk2)
                    if bothDown and not _G.__pa_prevComboDown then
                        toggleWindow()
                    end
                    _G.__pa_prevComboDown = bothDown
                elseif hk1 ~= 0 and wasKeyPressed(hk1) then
                    toggleWindow()
                end
            end
        end
    end
end