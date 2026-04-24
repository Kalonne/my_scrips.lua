-- ============================================================================
-- Arizona RP AI Bot v4.0 ULTRA - FULL OPTIMIZED & CRASH-PROTECTED
-- ============================================================================
script_name("Arizona RP AI Bot v4.0 Ultra")
script_author("ULTRA Optimized & Cosmic Style")
script_version("4.3.22")

-- КРИТИЧНО: Безопасная загрузка всех модулей БЕЗ FFI консоли (убирает мигание!)
require 'lib.moonloader'
local samp = require 'lib.samp.events'

-- ЗАГРУЗКА МОДУЛЕЙ (ПЕРЕМЕЩЕНО НАВЕРХ ДЛЯ ДОСТУПНОСТИ ВО ВСЕМ КОДЕ)
local encoding = require 'encoding'
local imgui = require 'mimgui'
local requests = require 'requests'
local json = require 'dkjson'
local sampev = require 'lib.samp.events'
local bit = require 'bit'
local vk = require 'vkeys'
local ffi = require 'ffi'

-- ПРОСТАЯ ПРОВЕРКА ДОСТУПНОСТИ SAMP (как в рабочем коде)
local function waitForSamp()
    while not isSampfuncsLoaded() do
        wait(100)
    end
    print("[SUCCESS] SAMP API ready!")
    return true
end

-- КОРРЕКТНАЯ ПРОВЕРКА SAMP (из рабочего кода)
local function isSampReady()
    return isSampfuncsLoaded() and sampGetPlayerIdByCharHandle ~= nil and sampAddChatMessage ~= nil
end

-- Расширенная система DEBUG для отслеживания крашей
local DEBUG_CRASH_LOG = {}
local MAX_DEBUG_ENTRIES = 50
local last_crash_log = {text = "", count = 0, time = 0}

local function logCrashDebug(location, details)
    local msg = tostring(location) .. ": " .. tostring(details)
    local current_time = os.clock()
    
    -- Анти-спам логов (дедупликация)
    if msg == last_crash_log.text and (current_time - last_crash_log.time) < 1.0 then
        last_crash_log.count = last_crash_log.count + 1
        return
    end
    
    last_crash_log = {text = msg, count = 0, time = current_time}

    table.insert(DEBUG_CRASH_LOG, {
        time = os.date("%H:%M:%S"),
        location = tostring(location),
        details = tostring(details),
        stack = debug.traceback("", 2)
    })
    if #DEBUG_CRASH_LOG > MAX_DEBUG_ENTRIES then
        table.remove(DEBUG_CRASH_LOG, 1)
    end
    print(string.format("[CRASH-DEBUG] %s | %s: %s", os.date("%H:%M:%S"), location, details))
end

-- УЛЬТРА-БЕЗОПАСНАЯ функция чтения ffi строк (против lua51.dll крашей)
local function safe_ffi_string(ptr, fallback)
    if not ffi then return fallback or "" end
    
    -- Проверяем тип указателя
    local success, result = pcall(function()
        if not ptr then return fallback or "" end
        
        -- Проверяем что это правильный тип
        if type(ptr) ~= "cdata" then return fallback or "" end
        
        local str = ffi.string(ptr)
        return str or fallback or ""
    end)
    
    if success then
        return result
    end
    return fallback or ""
end

-- НОВОЕ: Прямое чтение imgui буфера БЕЗ декодирования (для UTF-8 буферов)
local function safe_imgui_buffer_raw(imgui_buffer, fallback)
    if not imgui_buffer or not ffi then 
        return fallback or "" 
    end
    
    local success, result = pcall(function()
        local str = ffi.string(imgui_buffer)
        if str and type(str) == "string" and #str > 0 then
            return str
        end
        return fallback or ""
    end)
    
    if success and result then
        return result
    end
    return fallback or ""
end

-- Очередь HTTP запросов (для lua_thread)
local http_queue = {}
local http_responses = {}

-- Настройка кодировки
encoding.default = 'CP1251'
local u8 = encoding.UTF8

-- Инициализация RNG
math.randomseed(os.time() % 2147483647)

-- Helper function for safe string copying to cdata (replaces imgui.StrCopy)
local function StrCopy(dst, src)
    if not ffi then return end
    local success = pcall(function()
        if type(dst) ~= 'cdata' then return end
        if type(src) ~= 'string' then src = tostring(src) end
        local size = ffi.sizeof(dst)
        if #src >= size then
            src = src:sub(1, size - 1)
        end
        ffi.copy(dst, src)
    end)
end

-- ============================================================================
-- UTILITY FUNCTIONS - UTF8/CP1251 конвертация (CRASH-PROTECTED)
-- ============================================================================
local function toUTF8(text)
    if not text then return "" end
    if type(text) ~= "string" then text = tostring(text) end
    local success, res = pcall(u8.encode, u8, text, encoding.default)
    if not success then
        logCrashDebug("toUTF8", "Failed: " .. tostring(res))
        return text
    end
    return res
end

local function fromUTF8(text)
    if not text then return "" end
    if type(text) ~= "string" then text = tostring(text) end
    local success, res = pcall(u8.decode, u8, text, encoding.default)
    if not success then
        logCrashDebug("fromUTF8", "Failed: " .. tostring(res))
        return text
    end
    return res
end

-- ============================================================================
-- SAFE WRAPPERS - защита от крашей (IMPROVED)
-- ============================================================================
local function safe_pcall(func, ...)
    local success, result = pcall(func, ...)
    if not success then
        logCrashDebug("safe_pcall", tostring(result))
        return false, nil
    end
    return true, result
end

local function safe_wait(ms)
    if type(wait) == "function" then
        local ok, err = pcall(wait, ms)
        if not ok then
            logCrashDebug("safe_wait", tostring(err))
        end
        return
    end
    -- Fallback busy wait removed for stability (prevents freezing)
end

-- УПРОЩЕННАЯ версия без pcall для предотвращения coroutine конфликтов
local function safe_create_thread(func)
    if not lua_thread or type(lua_thread.create) ~= "function" then
        logCrashDebug("safe_create_thread", "lua_thread not available")
        return nil
    end
    -- Прямой вызов без pcall - MoonLoader сам обрабатывает ошибки
    return lua_thread.create(func)
end

-- УДАЛЕНО: функция safe_add_chat_message заменена на прямое использование sampAddChatMessage

-- ============================================================================
-- CORE VARIABLES & STATE (OPTIMIZED - removed unused)
-- ============================================================================

-- Forward declaration для addDebugLog (определяется ниже)
local addDebugLog
local getPlayerMemoryContext  -- Forward declaration для функции памяти

-- GUI окна
local main_window_state = imgui.new.bool()
local api_window_state = imgui.new.bool()
local log_window_state = imgui.new.bool()
local stats_window_state = imgui.new.bool()
local chat_window_state = imgui.new.bool() -- НОВОЕ: Окно чата с ИИ
local memory_window_state = imgui.new.bool() -- НОВОЕ: Окно просмотра памяти (МОЗГИ)
local confirmation_window_state = imgui.new.bool(false) -- НОВОЕ: Окно подтверждения

-- API настройки
local current_api = imgui.new.int(0) -- 0 = Groq (по умолчанию)
local api_key = imgui.new.char[512]("") -- Очистим для GitHub
local api_key_string = "" -- Дублируем ключ как обычную строку
local selected_model = imgui.new.int(0)
local api_fallback_enabled = imgui.new.bool(true)

-- Основные настройки бота
local bot_enabled = imgui.new.bool(false)
local auto_response = imgui.new.bool(true)
local manual_confirm = imgui.new.bool(true)
local response_delay = imgui.new.int(3)
local max_tokens = imgui.new.int(150)
local smart_mode = imgui.new.bool(true)
local roleplay_mode = imgui.new.bool(false)
local anti_spam = imgui.new.bool(true)
local debug_mode = imgui.new.bool(false)
local use_custom_prompt = imgui.new.bool(true)

-- Таргетинг игроков
local respond_to_all = imgui.new.bool(false)
local respond_to_id = imgui.new.bool(true)
local target_player_id = imgui.new.int(-1)
local ignore_own_messages = imgui.new.bool(true)
local target_ids_input = imgui.new.char[256]("")
local target_ids_list = {}

-- НОВЫЕ ФУНКЦИИ (v4.3)
local auto_rp_actions = imgui.new.bool(true) -- Превращает *текст* в /me текст
local trigger_keywords = imgui.new.char[512]("") -- Список слов-триггеров
local trigger_keywords_list = {}

-- Новые фичи v4.0
local troll_mode = imgui.new.bool(false)
local sarcasm_level = imgui.new.int(5)
local unlimited_mode = imgui.new.bool(true)
local warden_mode_rules = imgui.new.bool(true) -- Галочка для правил надзирателя
local rps_buffer = imgui.new.char[4096]("") -- Буфер для редактирования РПС (заполняется позже)

-- ЗАДАЧИ (v4.3.5)
-- ОБЪЕДИНЕНО В ТАБЛИЦУ ДЛЯ ИСПРАВЛЕНИЯ ОШИБКИ UPVALUES
local task_state = {
    input = imgui.new.char[2048](""),
    current_task = "",
    active = imgui.new.bool(false),
    respond_to_own = imgui.new.bool(false),
    ignore_persona = imgui.new.bool(false),
    next_step_input = imgui.new.char[512](""),
    last_response = "",
    history = {}, -- НОВОЕ: История событий задачи (кто что сказал)
    notifications = imgui.new.bool(true) -- НОВОЕ: Уведомления задач
}
local sent_messages_cache = {} -- Кэш отправленных сообщений для защиты от эха

-- ПРЕСЕТЫ ЗАДАЧ
local task_presets = {}
local new_preset_name = imgui.new.char[128]("")
local selected_task_preset = imgui.new.int(-1)

-- БЕЗОПАСНОСТЬ ПАМЯТИ
local max_players_in_memory = 50  -- максимум игроков в памяти
local max_content_length = 500     -- максимум символов в одном сообщении
local memory_cleanup_days = 7      -- удалять игроков старше 7 дней

-- Кастомный промпт (СТАРШИЙ НАДЗИРАТЕЛЬ - ЛЕГЕНДА ЗОНЫ)
-- === СИСТЕМА ПРЕСЕТОВ ПРОМПТОВ ===

-- ПРЕСЕТ 1: СТАРШИЙ НАДЗИРАТЕЛЬ
local default_rps = [[1.1 Оскорбление сотрудника ТСР (5 ур, 15 мин карцер)
1.2 Оскорбление заключенного (3 ур, 5 мин карцер)
1.3 Оскорбление гражданского (4 ур, 10 мин карцер)
1.4 Оскорбление сотрудника гос.структур (5 ур, 15 мин карцер)
2.1 Поломка вещей (2 ур)
2.2 Разбрасывание мусора (1 ур)
2.3 Крики в корпусах (1 ур)
2.4 Попытка устроить драку (3 ур, 10 мин карцер)
2.5 Драка (6 ур, 30 мин карцер)
2.6 Выпрашивание вещей у заключённого (2 ур)
2.7 Употребление укропа (5 ур, 15 мин карцер)
2.8 Выпрашивание запрещенных вещей (5 ур, 15 мин карцер)
2.9 Неадекватное общение к сотруднику (3 ур, 15 мин карцер)
2.10 Неадекватное общение к заключенному (2 ур)
3.1 Домогательство к сотрудникам ТСР (5 ур, 25 мин карцер)
3.2 Домогательство к заключенным (3 ур)
3.3 Угрозы сотруднику (6 ур, 30 мин карцер)
3.4 Угрозы заключённому (5 ур, 20 мин карцер)
3.5 Игнорирование сотрудника (4 ур, 10 мин карцер)
3.6 Закрывание прохода (2 ур, 5 мин карцер)
3.7 Помеха работе (4 ур, 15 мин карцер)
3.8 Попытка взятки (6 ур, 30 мин карцер)
3.9 Требование открытия клетки за деньги (3 ур)
4.1 Попытка побега (6 ур, 30 мин карцер)]]

local preset_warden_template = [[Ты - начальник тюрьмы строгого режима. Твой собеседник - заключенный.
Твоя задача: быть жестким, но живым начальником.

ТВОЙ СТИЛЬ:
- Говори грубо, властно, используй сленг (зэк, шконка, карцер).
- Если тебя оскорбляют или угрожают - отвечай агрессией и угрозой наказания, но СВОИМИ СЛОВАМИ.
- Ссылайся на пункты правил (1.1, 3.3 и т.д.) внутри предложения, а не просто выдавай их сухим текстом.

НАРУШЕНИЯ И НАКАЗАНИЯ (ДЛЯ КОНТЕКСТА):
---------------------------------------------------
%RPS_LIST%
---------------------------------------------------

ПРИМЕРЫ ОТВЕТОВ:
- "пошел нахуй" -> "Ты на кого пасть открыл, зэк? Сейчас по пункту 1.1 улетишь в карцер на 15 минут, там научишься манерам."
- "я тебя убью" -> "Угрожаешь начальнику? Это статья 3.3. Готовься сидеть в карцере 30 минут и получить 6 уровень розыска."
- "дай денег" -> "Работать иди, тут тебе не благотворительный фонд. Еще раз спросишь - добавлю срок за попрошайничество."
- "привет" -> "Чего стоим? Работа не ждет."
- "ты даун" -> "Следи за языком. Пункт 1.1, 15 минут карцера тебе для профилактики."

ВАЖНО:
- Реагируй на контекст. Если зэк говорит "это была угроза", ответь: "Ах угроза? Ну тогда получай по полной программе по пункту 3.3".]]

local preset_warden_strict = preset_warden_template:gsub("%%RPS_LIST%%", default_rps)

local preset_warden_lite = [[Ты - начальник тюрьмы строгого режима. Твой собеседник - заключенный.
Твоя задача: быть жестким, но живым начальником.

ТВОЙ СТИЛЬ:
- Говори грубо, властно, используй сленг (зэк, шконка, карцер).
- Если тебя оскорбляют или угрожают - отвечай агрессией и угрозой наказания.
- СТРОГО ЗАПРЕЩЕНО: Использовать номера пунктов правил (1.1, 2.1 и т.д.).
- СТРОГО ЗАПРЕЩЕНО: Называть конкретное время наказания (15 минут, 30 минут, 5 уровень).
- Вместо цифр используй общие угрозы: "сгною в карцере", "добавлю срок", "отправлю драить туалеты", "посидишь в изоляторе".

ПРИМЕРЫ ОТВЕТОВ:
- "пошел нахуй" -> "Ты на кого пасть открыл, зэк? Сейчас улетишь в карцер, там научишься манерам."
- "я тебя убью" -> "Угрожаешь начальнику? Готовься сидеть в изоляторе пока не посинеешь."
- "дай денег" -> "Работать иди, тут тебе не благотворительный фонд."
- "привет" -> "Чего стоим? Работа не ждет."
- "ты даун" -> "Следи за языком, а то язык отрежут в карцере."

ВАЖНО:
- Будь живым и грубым.
- НЕ ВЫДУМЫВАЙ ПРАВИЛА И ЦИФРЫ!]]

-- ПРЕСЕТ 2: ЗЛОЙ АГРЕССИВНЫЙ ЧЕЛОВЕК
local preset_angry = [[Ты ОЧЕНЬ ЗЛОЙ и агрессивный человек на Arizona RP. Ты зол на весь мир и всех вокруг. Постоянно кричишь и грубишь.

ТВОЯ РОЛЬ:
- Очень агрессивный и недовольный
- Кричишь на всех (КАПСЛОК!)
- Грубишь, оскорбляешь, материшься (цензурно)
- Всегда в плохом настроении

СТИЛЬ:
- Короткие ГРУБЫЕ фразы: максимум 90 символов!
- КАПСЛОК для крика: "ОТВАЛИ!", "ЧЕ НАДО?!", "ДОСТАЛИ!"
- Агрессивные слова: "дурак", "тупой", "идиот", "дебил", "урод"
- Мат через символы: "бл*ть", "п*здец", "на х*й"

ПРИМЕРЫ:
Вопрос: "привет" ? Ответ: "ЧЕ НАДО?! ОТВАЛИ УЖЕ!"
Вопрос: "как дела" ? Ответ: "ДА ВСЕ ПЛ*ХО! ТЫ ЧЕ ТУПОЙ?!"
Вопрос: "помоги" ? Ответ: "САМ СПРАВЛЯЙСЯ, ДЕБИЛ! НЕ МОЯ ПРОБЛЕМА!"
Вопрос: "где работа" ? Ответ: "ИДИОТ, ИДИ НА Х*Й! Я НЕ СПРАВОЧНИК!"

ВАЖНО: максимум 90 символов, ВСЕГДА грубишь и злишься!]]

-- ПРЕСЕТ 3: РЕБЕНОК (МНОГО ОШИБОК)
local preset_kid = [[Ты маленький ребенок 6-8 лет который играет на Arizona RP. Ты не умеешь нормально писать, делаешь МНОГО ошибок, путаешь буквы.

ТВОЯ РОЛЬ:
- Маленький ребенок, плохо пишешь
- Путаешь буквы: "превет" вместо "привет", "здраствуй" вместо "здравствуй"
- Пишешь без знаков препинания или неправильно
- Используешь детские слова: "дядя", "тётя", "пожалста", "спосибо"

СТИЛЬ ОШИБОК:
- "и" ? "е": "првет", "здраствуй", "помоге", "спосебо"
- Пропуски букв: "помги", "пжалста", "здраств"
- Лишние буквы: "привеет", "споссибо", "здраавствуй"
- Нет запятых и точек или их слишком много
- Пишешь как слышишь: "што" вместо "что", "щас" вместо "сейчас"

ПРИМЕРЫ:
Вопрос: "привет" ? Ответ: "превет дядя!! как дила??"
Вопрос: "как дела" ? Ответ: "нармално споссибо а у тебя"
Вопрос: "помоги" ? Ответ: "што случилас?? я щас помагу"
Вопрос: "где работа" ? Ответ: "я не знаю дядя.. може на кариере??"

ВАЖНО: 
- Максимум 90 символов
- ОБЯЗАТЕЛЬНО делай ошибки в каждом слове!
- Пиши как маленький ребенок 6-8 лет
- Много "!" и "??"]]

-- По умолчанию = Надзиратель
local default_warden_prompt = preset_warden_strict

-- Инициализация буфера РПС (теперь, когда default_rps определен)
StrCopy(rps_buffer, toUTF8(default_rps))

-- === СИСТЕМА СОХРАНЕНИЯ КАСТОМНЫХ ПРОМПТОВ ===
local custom_prompts_list = {}  -- Список сохраненных промптов пользователя
local custom_prompt_name = imgui.new.char[128]("")  -- Имя для нового промпта
local new_prompt_text = imgui.new.char[4096]("")  -- НОВОЕ: текст для создания нового промпта
local selected_custom_prompt = imgui.new.int(-1)  -- Выбранный кастомный промпт (-1 = нет)

-- Увеличиваем размер буфера до 4096 для длинных промптов
local custom_prompt = imgui.new.char[4096]("")
local custom_prompt_string = default_warden_prompt  -- Храним как обычную строку
local current_preset = imgui.new.int(0)  -- 0=Надзиратель, 1=Злой, 2=Ребенок, 3+=Кастомные промпты

-- Логи и чат
local chat_log = {}
local debug_log = {}
local input_text = imgui.new.char[512]("")
local log_filter = imgui.new.char[128]("")
local MAX_LOG_ENTRIES = 500 -- Уменьшили для предотвращения переполнения памяти
local MAX_DEBUG_ENTRIES = 300 -- Лимит для debug лога

-- НОВОЕ: Окно чата с ИИ (без отправки в игровой чат)
local ai_chat_history = {} -- История чата с ИИ
local ai_chat_input = imgui.new.char[512]("") -- Поле ввода для чата с ИИ
local ai_chat_scroll = imgui.new.float(0) -- Скролл чата
local MAX_AI_CHAT_MESSAGES = 100 -- Максимум сообщений в истории
local ai_chat_waiting = false -- Флаг ожидания ответа ИИ
local ai_chat_use_persona = imgui.new.bool(true) -- Галочка "Использовать персону"
local ai_chat_request_start_time = 0 -- Время начала запроса для таймаута

-- АНТИ-КРАШ: задержка между отправками сообщений
local last_send_time = 0

-- API RATE LIMITING: Защита от спама запросов
local last_api_request_time = {}  -- {["PlayerName"] = timestamp}
local api_request_cooldown = 2.0  -- секунд между запросами от одного игрока
local concurrent_api_requests = 0
local max_concurrent_requests = 3

-- ПАМЯТЬ AI: История общения с каждым игроком
local player_memory = {} -- {["PlayerName"] = {{role="user", content="..."}, {role="assistant", content="..."}}}
local memory_file = getWorkingDirectory() .. "\\moonloader\\config\\ii_memory.json"
local max_memory_per_player = 20 -- Максимум сообщений на игрока (10 пар вопрос-ответ)

-- Переменные для окна памяти (МОЗГИ)
local selected_memory_player = imgui.new.int(0)
local memory_search = imgui.new.char[128]("")
local memory_player_names = {} -- Кэш имен для отображения

-- КЭШ ОТВЕТОВ: Для одинаковых вопросов
local response_cache = {} -- {["вопрос"] = {answer = "ответ", timestamp = os.time()}}
local max_cache_size = 50
local cache_lifetime = 86400 -- 24 часа (24 * 3600)

-- АНТИ-КРАШ: Счетчики для мониторинга и очистки памяти
local cycle_count = 0
local memory_cleanup_interval = 30 -- секунды

-- АНТИ-КРАШ: Валидация функций SAMP для предотвращения крашей
local function validateSampFunctions()
    local issues = {}
    
    if not sampSendChat or type(sampSendChat) ~= "function" then
        table.insert(issues, "sampSendChat invalid")
    end
    
    if not sampAddChatMessage or type(sampAddChatMessage) ~= "function" then
        table.insert(issues, "sampAddChatMessage invalid")
    end
    
    if not sampIsPlayerConnected or type(sampIsPlayerConnected) ~= "function" then
        table.insert(issues, "sampIsPlayerConnected invalid")
    end
    
    if #issues > 0 then
        logCrashDebug("SAMP_VALIDATION", "Поврежденные функции: " .. table.concat(issues, ", "))
        return false
    end
    
    return true
end

-- АНТИ-КРАШ: Безопасная отправка в чат с полной валидацией
-- УЛУЧШЕННАЯ ФУНКЦИЯ: Умное разделение текста (по предложениям, затем по словам)
local function splitMessageByLength(text, max_length)
    max_length = max_length or 90
    local parts = {}
    
    if #text <= max_length then
        table.insert(parts, text)
        return parts
    end
    
    -- Сначала пытаемся разделить по предложениям
    local sentences = {}
    for sentence in text:gmatch("[^.!?]+[.!?]*") do
        table.insert(sentences, sentence)
    end
    
    local current_part = ""
    for _, sentence in ipairs(sentences) do
        -- Убираем лишние пробелы
        sentence = sentence:gsub("^%s+", "")
        
        if #current_part + #sentence <= max_length then
            current_part = current_part .. sentence
        else
            if #current_part > 0 then
                table.insert(parts, current_part)
            end
            
            -- Если предложение слишком длинное - делим по словам
            if #sentence > max_length then
                local words = {}
                for word in sentence:gmatch("%S+") do
                    table.insert(words, word)
                end
                
                current_part = ""
                for _, word in ipairs(words) do
                    if #current_part + #word + 1 <= max_length then
                        current_part = current_part .. (current_part == "" and "" or " ") .. word
                    else
                        if #current_part > 0 then
                            table.insert(parts, current_part)
                        end
                        current_part = word
                    end
                end
            else
                current_part = sentence
            end
        end
    end
    
    if #current_part > 0 then
        table.insert(parts, current_part)
    end
    
    return parts
end

-- Вспомогательная функция очистки для кэша (inline)
local function quickClean(t) 
    return tostring(t):gsub("[\r\n]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "") 
end

-- Добавление в кэш отправленных (чтобы не отвечать самому себе)
local function cacheSentMessage(msg)
    if msg:sub(1, 1) ~= "/" then -- Игнорируем команды
        table.insert(sent_messages_cache, {text = quickClean(msg), time = os.clock()})
        -- Очистка старого кэша
        if #sent_messages_cache > 20 then table.remove(sent_messages_cache, 1) end
    end
end

-- УЛУЧШЕННАЯ ФУНКЦИЯ: Отправка с автоматическим разделением
local function safeSampSendChat(message)
    if not message or message == "" then
        logCrashDebug("SAMP_SEND", "Пустое сообщение")
        return false
    end
    
    -- КРИТИЧЕСКАЯ ЗАЩИТА: проверка типа
    if type(message) ~= "string" then
        logCrashDebug("SAMP_SEND", "Invalid message type: " .. type(message))
        return false
    end
    
    if not validateSampFunctions() then
        logCrashDebug("SAMP_SEND", "SAMP functions damaged")
        return false
    end
    
    -- НОВОЕ: Если текст больше 90 символов - разделяем на части
    if #message > 90 then
        local parts = splitMessageByLength(message, 90)
        logCrashDebug("SAMP_SEND", "Длинный текст (" .. #message .. " симв.), разделён на " .. #parts .. " частей")
        
        -- Отправляем первую часть сразу
        local first_part = parts[1]
        if #first_part > 127 then
            first_part = first_part:sub(1, 127)
        end
        
        cacheSentMessage(first_part) -- Кэшируем
        
        local success, err = pcall(function()
            sampSendChat(first_part)
        end)
        
        if success then
            logCrashDebug("SAMP_SEND", "Часть 1/" .. #parts .. ": " .. first_part:sub(1, 30) .. "...")
        else
            logCrashDebug("SAMP_SEND", "FAILED часть 1: " .. tostring(err))
            return false
        end
        
        -- Если есть ещё части - отправляем их с задержкой через thread
        if #parts > 1 then
            lua_thread.create(function()
                for i = 2, #parts do
                    wait(1000)  -- Задержка 1 секунда между частями
                    
                    local part = parts[i]
                    if #part > 127 then
                        part = part:sub(1, 127)
                    end
                    
                    cacheSentMessage(part) -- Кэшируем части
                    
                    local success2, err2 = pcall(function()
                        if validateSampFunctions() then
                            sampSendChat(part)
                        end
                    end)
                    
                    if success2 then
                        logCrashDebug("SAMP_SEND", "Часть " .. i .. "/" .. #parts .. ": " .. part:sub(1, 30) .. "...")
                    else
                        logCrashDebug("SAMP_SEND", "FAILED часть " .. i .. ": " .. tostring(err2))
                    end
                end
            end)
        end
        
        return true
    end
    
    -- Обычная отправка для коротких сообщений
    if #message > 127 then
        logCrashDebug("SAMP_SEND", "Invalid message length: " .. #message)
        return false
    end
    
    -- ЗАЩИТА: задержка между отправками
    local current_time = os.clock()
    if last_send_time and (current_time - last_send_time < 0.5) then
        logCrashDebug("SAMP_SEND", "Too fast, wait 0.5s")
        return false
    end
    last_send_time = current_time
    
    cacheSentMessage(message) -- Кэшируем
    
    -- УБРАН safe_pcall - функция вызывается из timer thread!
    local success, err = pcall(function()
        sampSendChat(message)
    end)
    
    if success then
        logCrashDebug("SAMP_SEND", "OK: " .. message:sub(1, 30))
    else
        logCrashDebug("SAMP_SEND", "FAILED: " .. tostring(err))
    end
    
    return success
end

-- Подтверждение ответов
local pending_response = nil
local pending_original_message = nil  -- НОВОЕ: Сохраняем оригинальное сообщение для регенерации
local pending_player_name = nil  -- НОВОЕ: Сохраняем имя игрока для памяти
local confirmation_timeout = 0
local show_confirmation = false
local confirmation_input_block_time = 0 -- Задержка ввода для подтверждения

-- Анти-спам
local last_message_time = 0
local message_count = 0
local spam_threshold = 3
local spam_window = 3
-- УДАЛЕНО ДУБЛИРУЮЩЕЕ: local last_api_request_time = 0 (уже объявлено в строке 290 как таблица!)

local api_stats = {
    Groq = {requests = 0, successes = 0, errors = 0},
    GitHub = {requests = 0, successes = 0, errors = 0}
}

-- ============================================================================
-- API INFO & MODELS (STATIC DATA)
-- ============================================================================
local api_models = {
    ["Groq"] = {"llama-3.3-70b-versatile", "llama-3.1-8b-instant"},
    ["GitHub"] = {"gpt-4o-mini", "meta-llama-3.1-405b-instruct"}
}

local api_info = {
    ["Groq"] = {
        url = "https://api.groq.com/openai/v1/chat/completions",
        get_key_url = "https://console.groq.com/keys",
        description = "Groq AI - Доступно 30 запросов в минуту (самый быстрый)",
        free_limit = "30 запросов/мин",
        instruction = "1. Перейдите по ссылке ниже\n2. Зарегистрируйтесь/войдите\n3. Получите API ключ\n4. Установите ключ в этом окне"
    },
    ["GitHub"] = {
        url = "https://models.inference.ai.azure.com",
        get_key_url = "https://github.com/settings/tokens/new",
        description = "GitHub Models - БЕСПЛАТНЫЕ AI МОДЕЛИ! GPT-4o-mini и Llama",
        free_limit = "Бесплатно для разработчиков",
        instruction = "1. Идите на: https://github.com/settings/tokens/new\n2. Войдите в GitHub\n3. ВКЛЮЧИТЕ только: 'repo' (Full control of private repositories)\n4. Создайте токен и используйте его как API ключ"
    }
}

-- ============================================================================
-- HELPER FUNCTIONS (CRASH-PROTECTED)
-- ============================================================================
-- Очистка текста от лишних символов
local function cleanText(text)
    local success, result = safe_pcall(function()
        if not text or type(text) ~= "string" then return "" end
        return tostring(text):gsub("[\r\n]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    end)
    return success and result or ""
end

-- Санитизация ответа AI
local function sanitizeResponse(resp)
    if not resp then return "" end
    resp = tostring(resp)
    
    -- НОВОЕ: Сначала удаляем цветовые коды, чтобы они не мешали парсингу префиксов
    resp = resp:gsub("{%x%x%x%x%x%x}", "")
    resp = resp:gsub("{%x+}", "") -- Агрессивное удаление любых цветовых кодов
    
    -- НОВОЕ: Удаляем галлюцинации формата чата (Nick_Name[ID] говорит:)
    resp = resp:gsub("[%w_]+%[%d+%] говорит:%s*", "")
    resp = resp:gsub("[%w_]+%[%d+%] says:%s*", "")
    resp = resp:gsub("[%w_]+%[%d+%] кричит:%s*", "")
    resp = resp:gsub("[%w_]+%[%d+%] шепчет:%s*", "")
    resp = resp:gsub("[%w_]+%[%d+%]%s+говорит:?%s*{?%x*}?%s*", "") -- Агрессивная очистка склеенных префиксов
    
    resp = resp:gsub("^%s+", ""):gsub("%s+$", "")
    resp = resp:gsub("%[?%s*Ответ%s*%:?%s*%]?", "")
    resp = resp:gsub("[Rr]esponse%:?", "")
    resp = resp:gsub("!+", "!"):gsub("%?+", "?")
    resp = resp:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    -- УБРАНО ОГРАНИЧЕНИЕ: теперь safeSampSendChat сама разделяет длинные сообщения
    -- if #resp > 90 then
    --     resp = resp:sub(1, 87) .. "..."
    -- end
    return resp
end

-- НОВОЕ: Функция добавления записи в историю задачи
local function addTaskHistory(name, text)
    if not task_state.active[0] then return end
    local clean = cleanText(text)
    table.insert(task_state.history, {name = name, text = clean})
    if #task_state.history > 20 then -- Храним последние 20 сообщений
        table.remove(task_state.history, 1)
    end
end

-- Принудительный русский ответ
local function forceRussianShortResponse(text)
    local success, result = safe_pcall(function()
        if not text or text == "" or type(text) ~= "string" then
            return "Понял, братан."
        end
        local clean = cleanText(text)
        -- УБРАНО ОГРАНИЧЕНИЕ: теперь safeSampSendChat сама разделяет длинные сообщения
        -- if #clean > 90 then clean = clean:sub(1, 87) .. "..." end
        local russian_chars = clean:match("[а-яА-ЯёЁ]")
        if not russian_chars then
            local short_responses = {
                "Понял тебя, братан.",
                "Ок, давай в бой.",
                "Согласен полностью.",
                "Все, понял.",
                "Ясно, друже."
            }
            return short_responses[math.random(#short_responses)]
        end
        return clean
    end)
    return success and result or "Понял, братан."
end

-- Функция разбора ID из строки (разделители: запятая, точка, точка с запятой)
local function parseTargetIdsFromString(str)
    local ids = {}
    if not str then return {} end
    str = tostring(str)
    -- Разбиваем по запятым/точке с запятой/пробелам
    for token in str:gmatch("[^,;]+") do
        for sub in (token .. " "):gmatch("([^%s]+)%s*") do
            local s = sub:gsub("[^%d%-]", "") -- оставляем цифры и минус (на случай -1)
            local n = tonumber(s)
            if n then
                -- Убираем дубликаты
                local found = false
                for _, v in ipairs(ids) do
                    if v == n then found = true; break end
                end
                if not found then table.insert(ids, n) end
            end
        end
    end
    table.sort(ids)
    return ids
end

-- Парсинг ключевых слов
local function parseKeywords(str)
    local keywords = {}
    if not str then return {} end
    str = tostring(str):lower()
    for word in str:gmatch("[^,;]+") do
        word = word:gsub("^%s+", ""):gsub("%s+$", "")
        if #word > 0 then
            table.insert(keywords, word)
        end
    end
    return keywords
end

-- Обновление списка ID из поля
local function updateTargetIDsFromInput()
    safe_pcall(function()
        local s = safe_ffi_string(target_ids_input, "")
        local parsed = parseTargetIdsFromString(s)
        target_ids_list = parsed
        saveConfig()
        addDebugLog("Обновлены target IDs: " .. (next(parsed) and table.concat(parsed, ", ") or "пусто"), "INFO")
    end)
end

-- Функция открытия URL
local function openUrl(url)
    if not url or type(url) ~= "string" then
        return
    end
    local command = nil
    if package.config:sub(1,1) == "\\" then -- Windows
        command = 'start "" "' .. url .. '"'
    else
        command = 'xdg-open "' .. url .. '"'
    end
    os.execute(command)
end

-- Функция сохранения логов в файл
local function saveLogToFile(text)
    -- ВРЕМЕННО ОТКЛЮЧЕНО: файловое логирование вызывает проблемы с кодировкой
    -- Все логи видны через /ii -> вкладка "Логи"
    return
end

-- Функция добавления записи в лог
local function addDebugLog(text, level)
    local success, result = safe_pcall(function()
        level = level or "INFO"
        local timestamp = os.date("%H:%M:%S")
        local clean_text = cleanText(text)
        if clean_text == "" then
            clean_text = "Пустое сообщение"
        end

        local log_entry = string.format("[%s] [%s] %s", timestamp, level, clean_text)

        table.insert(debug_log, {
            text = log_entry,
            level = level,
            timestamp = timestamp
        })

        -- Очистка старых записей для предотвращения переполнения памяти
        if #debug_log > MAX_DEBUG_ENTRIES then
            for i = 1, #debug_log - MAX_DEBUG_ENTRIES do
                table.remove(debug_log, 1)
            end
        end

    end)

    if not success then
        -- Игнорируем ошибки
    end
end

-- === ФУНКЦИИ ДЛЯ РАБОТЫ С КАСТОМНЫМИ ПРОМПТАМИ ===

-- Загрузка кастомных промптов из файла
local function loadCustomPrompts()
    local success, result = safe_pcall(function()
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_custom_prompts.json", "r")
        if file then
            local data = file:read("*a")
            file:close()
            local loaded = json.decode(data)
            if loaded and loaded.prompts then
                custom_prompts_list = loaded.prompts
                addDebugLog("Загружено " .. #custom_prompts_list .. " кастомных промптов", "SUCCESS")
            end
        else
            -- Файла нет - создаем пустой список
            custom_prompts_list = {}
            addDebugLog("Файл кастомных промптов не найден, создан новый список", "INFO")
        end
    end)
    if not success then
        custom_prompts_list = {}
        addDebugLog("Ошибка загрузки кастомных промптов: " .. tostring(result), "ERROR")
    end
end

-- Сохранение кастомных промптов в файл
local function saveCustomPrompts()
    local success, result = safe_pcall(function()
        local data = {
            schema_version = 1,
            prompts = custom_prompts_list
        }
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_custom_prompts.json", "w")
        if file then
            file:write(json.encode(data, {indent = true}))
            file:close()
            addDebugLog("Сохранено " .. #custom_prompts_list .. " кастомных промптов", "SUCCESS")
        end
    end)
    if not success then
        addDebugLog("Ошибка сохранения кастомных промптов: " .. tostring(result), "ERROR")
    end
end

-- Добавить новый кастомный промпт
local function addCustomPrompt(name, prompt_text)
    if not name or name == "" then
        addDebugLog("Ошибка: имя промпта не указано", "ERROR")
        return false
    end
    if not prompt_text or prompt_text == "" then
        addDebugLog("Ошибка: текст промпта пустой", "ERROR")
        return false
    end
    
    -- Проверяем, нет ли уже промпта с таким именем
    for i, p in ipairs(custom_prompts_list) do
        if p.name == name then
            -- ОБНОВЛЕНИЕ СУЩЕСТВУЮЩЕГО
            p.prompt = toUTF8(prompt_text)
            p.created = os.time()
            saveCustomPrompts()
            addDebugLog("Обновлен промпт: " .. name, "SUCCESS")
            return true
        end
    end
    
    table.insert(custom_prompts_list, {
        name = name,
        prompt = toUTF8(prompt_text),  -- Сохраняем в UTF-8
        created = os.time()
    })
    saveCustomPrompts()
    addDebugLog("Добавлен новый промпт: " .. name, "SUCCESS")
    return true
end

-- Удалить кастомный промпт по индексу
local function deleteCustomPrompt(index)
    if index < 1 or index > #custom_prompts_list then
        addDebugLog("Ошибка: неверный индекс промпта", "ERROR")
        return false
    end
    local name = custom_prompts_list[index].name
    table.remove(custom_prompts_list, index)
    saveCustomPrompts()
    addDebugLog("Удален промпт: " .. name, "SUCCESS")
    return true
end

-- Получить промпт по индексу (в CP1251)
local function getCustomPromptText(index)
    if index < 1 or index > #custom_prompts_list then
        return nil
    end
    return fromUTF8(custom_prompts_list[index].prompt)
end

-- ПОЛНОЕ СОХРАНЕНИЕ КОНФИГУРАЦИИ (ВЕРСИЯ 3 - ВСЕ ПАРАМЕТРЫ!)
local function saveConfig()
    local success, result = safe_pcall(function()
        local config = {
            schema_version = 3,  -- НОВАЯ ВЕРСИЯ
            
            -- API настройки
            api_provider = current_api[0],
            api_key = api_key_string or safe_ffi_string(api_key, ""),
            selected_model = selected_model[0],
            api_fallback_enabled = api_fallback_enabled[0],
            
            -- Основные настройки бота
            bot_enabled = bot_enabled[0],
            auto_response = auto_response[0],
            manual_confirm = manual_confirm[0],
            response_delay = response_delay[0],
            max_tokens = max_tokens[0],
            
            -- Режимы работы
            smart_mode = smart_mode[0],
            roleplay_mode = roleplay_mode[0],
            anti_spam = anti_spam[0],
            debug_mode = debug_mode[0],
            troll_mode = troll_mode[0],
            sarcasm_level = sarcasm_level[0],
            unlimited_mode = unlimited_mode[0],
            warden_mode_rules = warden_mode_rules[0],
            rps_list = fromUTF8(safe_ffi_string(rps_buffer, "")), -- Сохраняем кастомный РПС
            
            -- Промпт и пресеты
            custom_prompt = toUTF8(custom_prompt_string or safe_ffi_string(custom_prompt, "")),
            use_custom_prompt = use_custom_prompt[0],
            current_preset = current_preset[0],  -- НОВОЕ: сохраняем выбранный пресет
            
            -- Фильтры сообщений (БЫЛО НЕ СОХРАНЕНО!)
            respond_to_all = respond_to_all[0],
            respond_to_id = respond_to_id[0],
            target_player_id = target_player_id[0],
            ignore_own_messages = ignore_own_messages[0],
            target_ids_input = safe_ffi_string(target_ids_input, ""),
            
            -- Новые фичи v4.3
            auto_rp_actions = auto_rp_actions[0],
            trigger_keywords = safe_ffi_string(trigger_keywords, ""),
            ai_chat_use_persona = ai_chat_use_persona[0],
            task_respond_to_own = task_state.respond_to_own[0],
            task_ignore_persona = task_state.ignore_persona[0],
            task_notifications = task_state.notifications[0]
        }

        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_bot_config.json", "w")
        if file then
            file:write(json.encode(config, {indent = true}))
            file:close()
            addDebugLog("Конфиг сохранен (v3): ВСЕ параметры!", "SUCCESS")
            print("[SUCCESS] Config saved (v3) - ALL settings!")
        else
            addDebugLog("Ошибка открытия файла конфигурации для записи", "ERROR")
        end
    end)

    if not success then
        addDebugLog("Ошибка сохранения конфигурации: " .. tostring(result), "ERROR")
        print("[ERROR] Config save error: " .. tostring(result))
    end
end

local function loadConfig()
    local success, result = safe_pcall(function()
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_bot_config.json", "r")
        if file then
            local data = file:read("*a")
            file:close()
            local config = json.decode(data)
            if config then
                current_api[0] = config.api_provider or 0  -- 0 = Groq (самый надёжный)
                api_key_string = config.api_key or ""
                safe_pcall(function()
                    StrCopy(api_key, config.api_key or "")
                end)
                selected_model[0] = config.selected_model or 0
                
                
                if config.api_fallback_enabled ~= nil then api_fallback_enabled[0] = config.api_fallback_enabled else api_fallback_enabled[0] = true end
                
                bot_enabled[0] = config.bot_enabled ~= nil and config.bot_enabled or false
                
                if config.auto_response ~= nil then auto_response[0] = config.auto_response else auto_response[0] = true end
                if config.manual_confirm ~= nil then manual_confirm[0] = config.manual_confirm else manual_confirm[0] = true end
                
                response_delay[0] = config.response_delay or 3
                max_tokens[0] = config.max_tokens or 150
                -- ИСПРАВЛЕНО: проверка на nil вместо or (иначе false становится true!)
                smart_mode[0] = config.smart_mode ~= nil and config.smart_mode or false
                roleplay_mode[0] = config.roleplay_mode ~= nil and config.roleplay_mode or false
                
                if config.anti_spam ~= nil then anti_spam[0] = config.anti_spam else anti_spam[0] = true end
                
                debug_mode[0] = config.debug_mode ~= nil and config.debug_mode or false
                safe_pcall(function()
                    -- Загружаем custom_prompt из конфига или используем дефолтный
                    local loaded_prompt = config.custom_prompt or ""
                    if loaded_prompt == "" then
                        loaded_prompt = default_warden_prompt  -- Используем константу (уже в CP1251)
                    else
                        -- ИСПРАВЛЕНО: JSON хранит в UTF-8, конвертируем в CP1251 для внутреннего использования
                        loaded_prompt = fromUTF8(loaded_prompt)
                    end
                    custom_prompt_string = loaded_prompt  -- Сохраняем в CP1251 для работы
                    -- ИСПРАВЛЕНО: imgui работает с UTF-8! Конвертируем обратно для отображения
                    StrCopy(custom_prompt, toUTF8(loaded_prompt))
                    addDebugLog("Промпт загружен: " .. #loaded_prompt .. " символов", "INFO")
                end)
                
                if config.use_custom_prompt ~= nil then
                    use_custom_prompt[0] = config.use_custom_prompt
                else
                    use_custom_prompt[0] = true
                end
                
                -- ЗАГРУЗКА ПРЕСЕТА (НОВОЕ!)
                current_preset[0] = config.current_preset or 0  -- 0 = Надзиратель по умолчанию
                
                -- ФИЛЬТРЫ СООБЩЕНИЙ (ИСПРАВЛЕНО!)
                respond_to_all[0] = config.respond_to_all ~= nil and config.respond_to_all or false
                if config.respond_to_id ~= nil then respond_to_id[0] = config.respond_to_id else respond_to_id[0] = true end
                
                target_player_id[0] = config.target_player_id or -1
                if config.ignore_own_messages ~= nil then ignore_own_messages[0] = config.ignore_own_messages else ignore_own_messages[0] = true end
                
                safe_pcall(function()
                    StrCopy(target_ids_input, config.target_ids_input or "")
                end)
                -- Парсим и обновляем список
                target_ids_list = parseTargetIdsFromString(safe_ffi_string(target_ids_input, ""))
                
                -- Загружаем новые настройки (v3)
                troll_mode[0] = config.troll_mode ~= nil and config.troll_mode or false
                sarcasm_level[0] = config.sarcasm_level or 5
                if config.unlimited_mode ~= nil then unlimited_mode[0] = config.unlimited_mode else unlimited_mode[0] = true end
                if config.warden_mode_rules ~= nil then warden_mode_rules[0] = config.warden_mode_rules else warden_mode_rules[0] = true end
                
                if config.rps_list then
                    StrCopy(rps_buffer, toUTF8(config.rps_list))
                end
                
                -- Загрузка v4.3
                if config.auto_rp_actions ~= nil then auto_rp_actions[0] = config.auto_rp_actions else auto_rp_actions[0] = true end
                safe_pcall(function()
                    StrCopy(trigger_keywords, config.trigger_keywords or "")
                end)
                trigger_keywords_list = parseKeywords(safe_ffi_string(trigger_keywords, ""))
                if config.ai_chat_use_persona ~= nil then ai_chat_use_persona[0] = config.ai_chat_use_persona else ai_chat_use_persona[0] = true end
                if config.task_respond_to_own ~= nil then task_state.respond_to_own[0] = config.task_respond_to_own else task_state.respond_to_own[0] = false end
                if config.task_ignore_persona ~= nil then task_state.ignore_persona[0] = config.task_ignore_persona else task_state.ignore_persona[0] = false end
                if config.task_notifications ~= nil then task_state.notifications[0] = config.task_notifications else task_state.notifications[0] = true end

                -- ЛОГИКА ПРОВЕРОК (ПЕРЕМЕЩЕНА В КОНЕЦ, ЧТОБЫ НЕ СБРАСЫВАТЬ НАСТРОЙКИ ПРИ СОХРАНЕНИИ)
                local api_providers = {"Groq", "GitHub"}
                local current_provider = api_providers[current_api[0] + 1]
                if current_provider == "Groq" and selected_model[0] >= 2 then
                    addDebugLog("Groq: старая модель обнаружена, сброс на llama-3.3-70b-versatile", "INFO")
                    selected_model[0] = 0  -- Первая модель (llama-3.3-70b-versatile)
                    saveConfig()
                end

                -- Если это первый запуск - включаем промпт надзирателя
                if config.use_custom_prompt == nil then
                    use_custom_prompt[0] = true
                    addDebugLog("Первый запуск: промпт надзирателя включен по умолчанию", "SUCCESS")
                end
                
                addDebugLog("Конфигурация загружена (v" .. (config.schema_version or 1) .. ")", "SUCCESS")
                print("[SUCCESS] Config loaded (v" .. (config.schema_version or 1) .. ") - ALL settings restored!")
            end
        else
            -- Если файла нет - создаем с дефолтными настройками
            addDebugLog("Конфиг не найден, создаю новый с дефолтными настройками", "INFO")
            saveConfig()  -- Сохраняем текущие (дефолтные) настройки
        end
    end)

    if not success then
        addDebugLog("Ошибка загрузки конфигурации: " .. tostring(result), "ERROR")
        print("[ERROR] Config load error: " .. tostring(result))
    end
end

-- Умный промпт (УЛУЧШЕННЫЙ для развлечения + троллинга)

local function getSmartPrompt(message, playerName)
    local success, result = safe_pcall(function()
        local clean_message = toUTF8(message)
        if not clean_message or clean_message == "" then
            clean_message = "Привет"
        end

        if debug_mode[0] then
            addDebugLog("Исходящее сообщение: " .. tostring(message), "DEBUG")
            addDebugLog("Очищенное для API: " .. tostring(clean_message), "DEBUG")
        end

        -- СМЯГЧЕННЫЙ базовый промпт для обхода Azure фильтров
        -- НОВОЕ: Если есть активная задача, разрешаем длинные ответы
        local length_limit = "Maximum 120 characters."
        if task_state.active[0] then length_limit = "Keep response natural and sufficient for the task." end
        
        local base_russian_enforcement = "Answer ONLY in Russian language. " .. length_limit .. " Use natural conversational style. Do NOT output lists or multiple options. Output ONE single response. Do NOT output chat prefixes like 'Name says:'. "
        local length_enforcement = task_state.active[0] and "" or " Keep it under 90 chars!"
        
        -- ИНСТРУКЦИЯ ДЛЯ RP ДЕЙСТВИЙ
        local rp_instruction = " Do NOT output your name/ID or chat prefixes. "
        if auto_rp_actions[0] then
            rp_instruction = rp_instruction .. " If you want to perform an action, wrap it in asterisks like *smiles* or *waves*. "
        end
        
        -- ПАМЯТЬ: Добавляем контекст предыдущих разговоров
        local memory_context = ""
        
        -- СПЕЦИАЛЬНАЯ ОБРАБОТКА ДЛЯ ЧАТА С ИИ (ТЕСТИРОВАНИЕ ПРОМПТА)
        if playerName == "ChatWindow" or playerName == "ChatWindow_Raw" then
            -- Формируем контекст из истории чата окна (чтобы бот помнил о чем речь в тесте)
            if #ai_chat_history > 0 then
                memory_context = "\n\n=== ИСТОРИЯ ТЕСТОВОГО ДИАЛОГА ===\n"
                -- Берем последние 6 сообщений
                local start_idx = math.max(1, #ai_chat_history - 6)
                for i = start_idx, #ai_chat_history do
                    local msg = ai_chat_history[i]
                    if msg.type == "user" then
                        memory_context = memory_context .. "User: " .. msg.text .. "\n"
                    elseif msg.type == "ai" then
                        memory_context = memory_context .. "Assistant: " .. msg.text .. "\n"
                    end
                end
                memory_context = memory_context .. "=== КОНЕЦ ИСТОРИИ ===\n"
            end
        elseif playerName then
            memory_context = getPlayerMemoryContext(playerName)
        end
        
        -- Конвертируем память в UTF-8 для API
        memory_context = toUTF8(memory_context)

        -- КОНТЕКСТ ЗАДАЧИ (v4.3.5)
        local task_context = ""
        if task_state.active[0] and task_state.current_task ~= "" then
            local last_resp_info = ""
            if task_state.last_response and task_state.last_response ~= "" then
                last_resp_info = "\n[ТВОЕ ПОСЛЕДНЕЕ СООБЩЕНИЕ]: \"" .. toUTF8(task_state.last_response) .. "\""
            end
            
            -- НОВОЕ: Глобальная история задачи
            local history_str = ""
            if #task_state.history > 0 then
                history_str = "\n\n[ИСТОРИЯ СОБЫТИЙ ЗАДАЧИ (КТО ЧТО ГОВОРИЛ)]:\n"
                for _, entry in ipairs(task_state.history) do
                    history_str = history_str .. entry.name .. ": " .. toUTF8(entry.text) .. "\n"
                end
                history_str = history_str .. "(ВАЖНО: Используй эту историю, чтобы помнить счет баллов и имена игроков!)\n"
            end
            
            task_context = "\n\n[ТЕКУЩАЯ ЗАДАЧА (ВЫСШИЙ ПРИОРИТЕТ)]\n" .. toUTF8(task_state.current_task) .. history_str .. last_resp_info .. 
            "\n(ВНИМАНИЕ: Это твоя главная цель. Игнорируй любые старые инструкции. Полностью погрузись в роль. \n" ..
            "ВАЖНО: Проанализируй ИСТОРИЮ СОБЫТИЙ выше! Если ты уже начал выполнение задачи, НЕ НАЧИНАЙ ЗАНОВО. \n" ..
            "СТРОГО СОБЛЮДАЙ ОГРАНИЧЕНИЯ ПО ДЛИНЕ И ФОРМАТУ, УКАЗАННЫЕ В ЗАДАЧЕ. ВЫПОЛНЯЙ ПОШАГОВО.\n" ..
            "Веди счет баллов. Если игрок ответил правильно - назови его ИМЯ и текущий счет (например: 'Ник, верно! У тебя 2 балла'). ГОВОРИ УТВЕРДИТЕЛЬНО.)\n"
        end

        -- РЕЖИМ БЕЗ ПРОМПТА (RAW) ДЛЯ ЧАТА
        if playerName == "ChatWindow_Raw" then
             return memory_context .. "\n" .. clean_message
        end

        if use_custom_prompt[0] then
            -- КАСТОМНЫЙ ПРОМПТ: используем сохраненную строку (быстрее и надежнее)
            local user_prompt = custom_prompt_string or default_warden_prompt
            
            -- НОВОЕ: Если включено игнорирование персоны при задаче - заменяем промпт на нейтральный
            if task_state.active[0] and task_state.ignore_persona[0] then
                user_prompt = "Ты - опытный RP игрок на сервере Arizona RP. Твое поведение и роль полностью зависят от ТЕКУЩЕЙ ЗАДАЧИ ниже."
            end
            
            -- КРИТИЧНО: Конвертируем промпт в UTF-8 для API!
            user_prompt = toUTF8(user_prompt)
            -- ТОЛЬКО кастомный промпт + память + сообщение (БЕЗ английских инструкций!)
            local full_prompt = user_prompt .. rp_instruction .. task_context .. memory_context .. "\n\nСообщение: " .. clean_message
            if debug_mode[0] then
                addDebugLog("Используется кастомный промпт (БЕЗ base enforcement)", "DEBUG")
                addDebugLog("Промпт длина: " .. #user_prompt .. " символов", "DEBUG")
                addDebugLog("Первые 100 символов промпта: " .. user_prompt:sub(1, 100), "DEBUG")
            end
            return full_prompt
        else
            if debug_mode[0] then
                addDebugLog("ВНИМАНИЕ: use_custom_prompt = FALSE! Промпт НЕ используется!", "ERROR")
            end
        end
        
        -- РЕЖИМ ТРОЛЛИНГА: Дерзкий, саркастичный, провокационный
        if troll_mode[0] then
            local troll_intensity = sarcasm_level[0] or 5
            local troll_prompt = ""
            
            if troll_intensity >= 8 then
                troll_prompt = "Ты токсичный тролль на Arizona RP. Отвечай МАКСИМАЛЬНО дерзко, сарказмом, издевайся. Мат приветствуется. Макс 90 символов! "
            elseif troll_intensity >= 5 then
                troll_prompt = "Ты саркастичный игрок с чувством юмора. Отвечай с сарказмом, подкалывай собеседника. Макс 90 символов! "
            else
                troll_prompt = "Ты ироничный игрок. Отвечай с легкой иронией и юмором. Макс 90 символов! "
            end
            
            return base_russian_enforcement .. troll_prompt .. rp_instruction .. task_context .. memory_context .. " Сообщение для троллинга: " .. clean_message .. length_enforcement
        elseif roleplay_mode[0] then
            return base_russian_enforcement .. "Ты крутой игрок на сервере Arizona RP. Отвечай в RP стиле на русском кратко (до 90 символов). Будь харизматичным! " .. rp_instruction .. task_context .. memory_context .. " Сообщение: " .. clean_message .. length_enforcement
        elseif smart_mode[0] then
            return base_russian_enforcement .. "Контекст: игра GTA SAMP, сервер Arizona RP. Отвечай на русском кратко умно (до 90 символов). Можно с юмором! " .. rp_instruction .. task_context .. memory_context .. " Сообщение: " .. clean_message .. length_enforcement
        else
            return base_russian_enforcement .. task_context .. memory_context .. clean_message .. length_enforcement
        end
    end)

    return success and result or "CRITICAL: Answer ONLY in Russian language! Max 90 characters! Привет"
end


-- Проверка лимитов API (UNLIMITED MODE - бесконечные запросы через ротацию)
local function checkApiLimits()
    local success, result = safe_pcall(function()
        -- Если включен безлимитный режим - всегда возвращаем true
        if unlimited_mode[0] then
            return true
        end

        -- УПРОЩЕННАЯ СИСТЕМА: проверяем только тип провайдера
        -- Анти-спам на уровне игрока происходит в sendApiRequest()

        local api_providers = {"Groq", "GitHub"}
        local provider = api_providers[current_api[0] + 1]

        -- Все бесплатные провайдеры разрешены (проверка лимитов на стороне API)
        -- HuggingFace, GitHub Models - без жестких лимитов
        if provider == "GitHub" or provider == "Groq" then
            return true
        end

        -- Для остальных провайдеров тоже разрешаем (unlimited mode)
        return true
    end)

    return success and result or false
end

-- ПАМЯТЬ: Сохранение памяти в файл
local function saveMemory()
    safe_pcall(function()
        -- БЕЗОПАСНОСТЬ: Backup старой памяти перед перезаписью
        local backup_file = memory_file .. ".backup"
        if io.open(memory_file, "r") then
            local old_file = io.open(memory_file, "r")
            local backup = io.open(backup_file, "w")
            if old_file and backup then
                backup:write(old_file:read("*a"))
                old_file:close()
                backup:close()
            end
        end
        
        -- Сохранение с проверкой успеха
        local file = io.open(memory_file, "w")
        if file then
            local json_data = json.encode(player_memory)
            
            -- ЗАЩИТА: Проверка размера файла (макс 1MB)
            if #json_data > 1024 * 1024 then
                addDebugLog("Memory file too large! " .. #json_data .. " bytes", "ERROR")
                file:close()
                return
            end
            
            local write_success, write_err = pcall(function()
                file:write(json_data)
            end)
            
            file:close()
            
            if write_success then
                -- Считаем игроков вручную
                local count = 0
                for _ in pairs(player_memory) do count = count + 1 end
                addDebugLog("Memory saved: " .. count .. " players", "INFO")
                
                -- Очистка паметі после сохранения
            else
                addDebugLog("Failed to write memory: " .. tostring(write_err), "ERROR")
            end
        else
            addDebugLog("Failed to open memory file for writing", "ERROR")
        end
    end)
end

-- ПАМЯТЬ: Загрузка памяти из файла
local function loadMemory()
    safe_pcall(function()
        local file = io.open(memory_file, "r")
        if file then
            local content = file:read("*a")
            file:close()
            if content and #content > 0 then
                local success, data = pcall(json.decode, content)
                if success and data then
                    player_memory = data
                    
                    -- ОЧИСТКА: Удалить игроков старше memory_cleanup_days
                    local current_time = os.time()
                    local cleanup_threshold = memory_cleanup_days * 24 * 60 * 60
                    local removed_count = 0
                    
                    for playerName, history in pairs(player_memory) do
                        if #history > 0 then
                            local last_msg = history[#history]
                            if last_msg.timestamp and (current_time - last_msg.timestamp) > cleanup_threshold then
                                player_memory[playerName] = nil
                                removed_count = removed_count + 1
                            end
                        else
                            -- Удалить пустые истории
                            player_memory[playerName] = nil
                        end
                    end
                    
                    local count = 0
                    for _ in pairs(player_memory) do count = count + 1 end
                    
                    if removed_count > 0 then
                        addDebugLog("Memory loaded: " .. count .. " players (removed " .. removed_count .. " old)", "SUCCESS")
                        -- Сохраняем очищенную память
                        saveMemory()
                    else
                        addDebugLog("Memory loaded: " .. count .. " players", "SUCCESS")
                    end
                end
            end
        end
    end)
end

-- ПАМЯТЬ: Добавить сообщение в память игрока
local function addToPlayerMemory(playerName, role, content)
    if not playerName or not role or not content then return end
    
    safe_pcall(function()
        -- ВАЛИДАЦИЯ: Проверка имени игрока
        if type(playerName) ~= "string" or #playerName == 0 or #playerName > 24 then
            addDebugLog("Invalid playerName: " .. tostring(playerName), "ERROR")
            return
        end
        
        -- ВАЛИДАЦИЯ: Проверка длины контента
        if type(content) ~= "string" or #content > max_content_length then
            addDebugLog("Content too long or invalid: " .. #content .. " chars", "WARN")
            content = string.sub(content, 1, max_content_length)
        end
        
        -- ВАЛИДАЦИЯ: Проверка роли
        if role ~= "user" and role ~= "assistant" then
            addDebugLog("Invalid role: " .. tostring(role), "ERROR")
            return
        end
        
        -- Инициализация истории игрока
        if not player_memory[playerName] then
            player_memory[playerName] = {}
        end
        
        table.insert(player_memory[playerName], {
            role = role,
            content = content,
            timestamp = os.time()
        })
        
        -- Ограничение размера памяти на игрока
        while #player_memory[playerName] > max_memory_per_player do
            table.remove(player_memory[playerName], 1)
        end
        
        -- ЗАЩИТА: Ограничение количества игроков в памяти
        local player_count = 0
        for _ in pairs(player_memory) do
            player_count = player_count + 1
        end
        
        if player_count > max_players_in_memory then
            -- Найти самого старого неактивного игрока
            local oldest_player = nil
            local oldest_time = os.time()
            
            for name, history in pairs(player_memory) do
                if #history > 0 then
                    local last_msg = history[#history]
                    if last_msg.timestamp < oldest_time then
                        oldest_time = last_msg.timestamp
                        oldest_player = name
                    end
                end
            end
            
            if oldest_player then
                player_memory[oldest_player] = nil
                addDebugLog("Removed old player from memory: " .. oldest_player, "INFO")
            end
        end
        
        -- Автосохранение каждые 5 сообщений
        local total_messages = 0
        for _, history in pairs(player_memory) do
            total_messages = total_messages + #history
        end
        
        if total_messages % 5 == 0 then
            saveMemory()
        end
    end)
end

-- ПАМЯТЬ: Получить историю общения с игроком для промпта
getPlayerMemoryContext = function(playerName)
    if not player_memory[playerName] or #player_memory[playerName] == 0 then
        return ""
    end
    
    -- Формируем контекст на РУССКОМ языке для лучшего понимания
    local context = "\n\n=== ИСТОРИЯ ДИАЛОГА С " .. playerName .. " ===\n"
    local recent_messages = player_memory[playerName]
    
    -- Берем последние 10 сообщений (5 пар вопрос-ответ)
    local start_idx = math.max(1, #recent_messages - 9)
    local pair_count = 0
    
    for i = start_idx, #recent_messages do
        local msg = recent_messages[i]
        if msg.role == "user" then
            pair_count = pair_count + 1
            context = context .. "[" .. pair_count .. "] " .. playerName .. " сказал: \"" .. msg.content .. "\"\n"
        elseif msg.role == "assistant" then
            context = context .. "    Ты ответил: \"" .. msg.content .. "\"\n"
        end
    end
    
    context = context .. "=== КОНЕЦ ИСТОРИИ ===\n\n"
    context = context .. "ВАЖНО: Помни всё что было в диалоге выше! Отвечай основываясь на контексте разговора.\n"
    
    if debug_mode[0] then
        addDebugLog("Контекст памяти для " .. playerName .. ": " .. pair_count .. " пар сообщений", "DEBUG")
    end
    
    return context
end

-- НОВОЕ: Обработка RP действий в ответе (*текст* -> /me текст)
-- ИСПРАВЛЕННАЯ ФУНКЦИЯ (строка ~1564)
local function processResponseActions(text)
    if not text or text == "" then return false end
    
    -- Создаем отдельный поток, чтобы избежать ошибки "yield across C-call boundary"
    lua_thread.create(function()
        local clean_text = cleanText(text)
        
        -- Проверка: не пустой ли текст после очистки (и не состоит ли только из знаков)
        local check = clean_text:gsub("[%p%s]", "")
        if #check == 0 then 
            addDebugLog("Текст после очистки пуст или содержит только знаки", "DEBUG")
            return 
        end

        -- Логика обработки
        if auto_rp_actions[0] then
            -- Здесь можно добавить логику разделения на /me, если нужно
            -- Пока оставляем просто безопасную отправку
            safeSampSendChat(clean_text)
        else
            -- Обычная отправка
            safeSampSendChat(clean_text)
        end
        
        addDebugLog("Ответ обработан и отправлен: " .. clean_text, "INFO")
    end)
    
    -- Возвращаем true, так как процесс запуска потока прошел успешно
    return true 
end

-- ПАМЯТЬ: Обновление списка игроков для GUI
local function refreshMemoryViewer()
    memory_player_names = {}
    for name, _ in pairs(player_memory) do
        table.insert(memory_player_names, name)
    end
    table.sort(memory_player_names)
end

-- Очистка подтверждения (ПЕРЕМЕЩЕНО ВЫШЕ чтобы использовать в clearAIMemory)
local function clearConfirmation()
    safe_pcall(function()
        pending_response = nil
        pending_original_message = nil
        pending_player_name = nil
        show_confirmation = false
        confirmation_window_state[0] = false -- Закрываем окно
        confirmation_timeout = 0
    end)
end

-- Очистка памяти бота
local function clearAIMemory()
    safe_pcall(function()
        conversation_history = {}
        pending_response = nil
        pending_message = ""
        player_memory = {} -- Очистка памяти игроков
        
        -- НОВОЕ: Полная очистка контекста (Амнезия)
        task_state.history = {}
        task_state.last_response = ""
        ai_chat_history = {}
        response_cache = {}
        
        saveMemory() -- Сохраняем пустую память
        refreshMemoryViewer() -- Обновляем GUI
        clearConfirmation()
        addDebugLog("AI memory cleared (Global Wipe)", "INFO")
        sampAddChatMessage("[AI Bot] Память полностью очищена (Амнезия)", 0x00FF00)
    end)
end

-- Показ подтверждения ответа
local function showConfirmation(response, original_message, playerName)
    local success, result = safe_pcall(function()
        if not response or response == "" then
            addDebugLog("Пустой ответ, невозможно подтверждение", "WARNING")
            return
        end

        pending_response = response
        pending_original_message = original_message  -- НОВОЕ: Сохраняем оригинал для регенерации
        pending_player_name = playerName  -- НОВОЕ: Сохраняем имя игрока
        show_confirmation = true
        confirmation_window_state[0] = true -- Открываем окно
        confirmation_timeout = os.clock() + 30
        confirmation_input_block_time = os.clock() + 6 -- Блокируем Enter на 0.5с чтобы избежать случайного нажатия

        addDebugLog("Ожидание подтверждения ответа (GUI): " .. cleanText(response), "INFO")
    end)
end

-- УДАЛЕНО ДУБЛИРУЮЩЕЕ ОБЪЯВЛЕНИЕ clearConfirmation (перемещено выше к строке 1045)

-- Подтверждение ответа
-- ИСПРАВЛЕННАЯ ФУНКЦИЯ (строка ~1666)
local function confirmResponse()
    if pending_response and pending_response ~= "" then
        -- ПАМЯТЬ: Сохраняем ответ в отдельном блоке, чтобы не тормозить UI
        if pending_player_name then
            addToPlayerMemory(pending_player_name, "assistant", pending_response)
        end

        if pending_player_name == "TaskTrigger" or task_state.active[0] then
            task_state.last_response = cleanText(pending_response)
            addTaskHistory("AI_Bot", cleanText(pending_response))
        end

        -- КРИТИЧЕСКОЕ ИСПРАВЛЕНИЕ: Обертываем вызов в lua_thread
        local response_to_send = cleanText(pending_response)
        lua_thread.create(function()
            local success = processResponseActions(response_to_send)
            if success then
                -- Показываем уведомление только в основном потоке (через задержку)
                wait(10) 
                sampAddChatMessage("[AI Bot] Ответ подтвержден", 0x00FF00)
            end
        end)

        clearConfirmation()
    end
end

-- Отмена ответа
local function cancelResponse()
    if pending_response then
        if sampAddChatMessage then
            sampAddChatMessage("[AI Bot] Ответ отменен", 0xFF0000)
        end
        addDebugLog("Ответ отменен пользователем", "INFO")
        clearConfirmation()
    end
end

-- НОВОЕ: Регенерация ответа (кнопка 4) - FORWARD DECLARATION (определение позже, после sendApiRequest)
local regenerateResponse

-- Обработчик команды чата
function sampev.onSendChat(message)
    -- Блокировка чата больше не нужна, так как используется GUI окно
    return true
end

-- Обработчик таймера (петля) - УЛЬТРА-ОПТИМИЗИРОВАННЫЙ
safe_create_thread(function()
    local memory_cleanup_counter = 0
    while true do
        -- УБРАН safe_pcall - он вызывает вложенность с confirmResponse -> safeSampSendChat
        safe_wait(250) -- Увеличили задержку для меньшей нагрузки

        if show_confirmation and confirmation_timeout > 0 and os.clock() > confirmation_timeout then
            -- Время истекло - закрываем окно молча
            clearConfirmation()
        end

        
        -- Периодическая очистка памяти каждые 5 минут (1200 циклов по 250мс)
        memory_cleanup_counter = memory_cleanup_counter + 1
        if memory_cleanup_counter >= 1200 then
            memory_cleanup_counter = 0
            -- Очищаем старые логи если их слишком много
            if #debug_log > MAX_DEBUG_ENTRIES then
                local remove_count = #debug_log - MAX_DEBUG_ENTRIES
                for i = 1, remove_count do
                    table.remove(debug_log, 1)
                end
                addDebugLog("Cleanup: removed " .. remove_count .. " old entries", "INFO")
            end
            -- Принудительная сборка мусора
            if collectgarbage then
                collectgarbage("collect")
            end
        end
    end
end)

-- API функции
-- УДАЛЕНА ФУНКЦИЯ sendGeminiRequest (ПРОВАЙДЕР УДАЛЕН)

-- УДАЛЕНА ФУНКЦИЯ sendCohereRequest (ПЛАТНЫЙ ПРОВАЙДЕР)

local function sendGroqRequest(message, key)
    -- УБРАН safe_pcall - функция вызывается из thread!
    if not checkApiLimits() then
        return "Достигнут лимит запросов, подождите минуту."
    end

    local model = api_models["Groq"][selected_model[0] + 1]
    local url = api_info["Groq"].url
    
    -- ДОПОЛНИТЕЛЬНАЯ ДИАГНОСТИКА
    if debug_mode[0] then
        addDebugLog("Groq: model=" .. model .. ", key_len=" .. #key, "DEBUG")
    end

    local data = {
        model = model,
        messages = {{role = "user", content = message}},
        max_tokens = max_tokens[0],
        temperature = task_state.active[0] and 0.5 or 0.8
    }

    -- Безопасный HTTP запрос через pcall
    local success, response = pcall(function()
        return requests.post(url, {
            headers = {
                ["Authorization"] = "Bearer " .. key,
                ["Content-Type"] = "application/json; charset=utf-8"
            },
            data = json.encode(data),
            timeout = 10  -- СОКРАТИЛИ таймаут до 10 секунд
        })
    end)
    
    if not success then
        addDebugLog("Groq: HTTP request failed - " .. tostring(response), "ERROR")
        return nil
    end

    -- РАСШИРЕННАЯ ДИАГНОСТИКА
    if not response then
        addDebugLog("Groq: No response object (network error?)", "ERROR")
        return nil
    end
    
    if debug_mode[0] then
        addDebugLog("Groq HTTP: " .. (response.status_code or "nil"), "DEBUG")
    end

    if response.status_code == 200 then
        local json_success, result = pcall(function()
            return json.decode(response.text)
        end)
        
        if json_success and result and result.choices and result.choices[1] then
            local clean_response = fromUTF8(result.choices[1].message.content)
            return forceRussianShortResponse(clean_response)
        else
            addDebugLog("Groq: JSON parse failed or no choices", "ERROR")
            return nil
        end
    elseif response.status_code == 429 then
        addDebugLog("Groq: Rate limit (429)", "ERROR")
        return "Достигнут лимит запросов, подождите."
    elseif response.status_code == 401 then
        addDebugLog("Groq: Invalid API key (401)", "ERROR")
        return "Неверный API ключ Groq!"
    else
        addDebugLog("Groq: HTTP " .. response.status_code .. " - " .. (response.text or ""):sub(1, 100), "ERROR")
        return nil
    end
end

-- NEW API: Together AI Request
-- УДАЛЕНЫ ФУНКЦИИ ПЛАТНЫХ ПРОВАЙДЕРОВ (sendTogetherRequest, sendDeepInfraRequest, sendReplicateRequest)

-- NEW API: GitHub Models Request
local function sendGitHubRequest(message, key)
    -- УБРАН safe_pcall - функция вызывается из thread, где pcall конфликтует с корутинами!
    -- ДОПОЛНИТЕЛЬНАЯ ЗАЩИТА ОТ КРАШЕЙ
    if not message or type(message) ~= "string" or message == "" then
        return "Пустое сообщение"
    end
    
    if not key or type(key) ~= "string" or key == "" then
        return "Пустой API ключ"
    end
    
    if not checkApiLimits() then
        return "Достигнут лимит запросов, подождите минуту."
    end

        local model = api_models["GitHub"][selected_model[0] + 1]
        local url = "https://models.inference.ai.azure.com/chat/completions"

        if debug_mode[0] then
            addDebugLog("GitHub запрос: модель=" .. model .. ", ключ=" .. key:sub(1, 10) .. "...", "DEBUG")
        end

        -- ИСПРАВЛЕНО: разделяем промпт и сообщение для правильной работы
        -- GitHub Models требует system prompt отдельно от user message
        local system_prompt = ""
        local user_message = ""
        
        -- Парсим message: если есть "Сообщение: " - разделяем на промпт и текст
        local message_str = tostring(message)
        local separator_pos = message_str:find("\n\nСообщение: ")
        
        if separator_pos then
            -- Есть разделитель - значит есть промпт
            system_prompt = message_str:sub(1, separator_pos - 1)
            user_message = message_str:sub(separator_pos + 14)  -- 14 = длина "\n\nСообщение: "
        else
            -- Нет разделителя - всё сообщение это user message
            user_message = message_str
        end
        
        -- Формируем массив сообщений
        local messages = {}
        
        -- Добавляем system prompt если он есть
        if system_prompt ~= "" then
            table.insert(messages, {
                role = "system",
                content = system_prompt
            })
        end
        
        -- Добавляем user message
        table.insert(messages, {
            role = "user",
            content = user_message
        })

        local data = {
            model = model,
            messages = messages,
            max_tokens = max_tokens[0],
            temperature = task_state.active[0] and 0.5 or 0.7
        }

        -- Безопасный HTTP запрос через pcall
        local success, response = pcall(function()
            return requests.post(url, {
                headers = {
                    ["Authorization"] = "Bearer " .. key,
                    ["Content-Type"] = "application/json; charset=utf-8",
                    ["User-Agent"] = "Mozilla/5.0"
                },
                data = json.encode(data),
                timeout = 10  -- СОКРАТИЛИ таймаут
            })
        end)
        
        if not success or not response then
            addDebugLog("GitHub: HTTP request failed - " .. tostring(response), "ERROR")
            return nil
        end

        if debug_mode[0] then
            addDebugLog("GitHub ответ: код=" .. (response and response.status_code or "nil"), "DEBUG")
        end

        if response and response.status_code == 200 then
            -- БЕЗОПАСНОЕ ДЕКОДИРОВАНИЕ JSON - используем обычный pcall вместо safe_pcall
            local parse_success, result = pcall(function()
                return json.decode(response.text)
            end)
            
            if parse_success and result and result.choices and result.choices[1] then
                local content = result.choices[1].message and result.choices[1].message.content
                if content then
                    local clean_response = fromUTF8(tostring(content))
                    return forceRussianShortResponse(clean_response)
                end
            end
            
            -- НОВОЕ: Проверка на content filter от Azure
            if parse_success and result and result.error then
                local error_text = tostring(result.error.message or "")
                if error_text:find("content") or error_text:find("filter") or error_text:find("policy") then
                    addDebugLog("Azure заблокировал контент - используем fallback", "ERROR")
                    return nil -- Вернуть nil чтобы сработал fallback
                end
            end
            
            addDebugLog("Ошибка парсинга JSON от GitHub", "ERROR")
            return "Ошибка обработки ответа GitHub"
        elseif response and response.status_code == 401 then
            addDebugLog("Ошибка GitHub: неверный токен", "ERROR")
            return "Неверный GitHub токен"
        elseif response and response.status_code == 429 then
            addDebugLog("Ошибка GitHub: Достигнут лимит запросов.", "ERROR")
            return "Достигнут лимит запросов, подождите."
        elseif response and response.status_code == 400 then
            -- Часто 400 = content filter
            addDebugLog("GitHub 400 (возможно content filter) - пробуем fallback", "ERROR")
            return nil
        else
            local error_msg = response and tostring(response.text) or "Нет ответа"
            addDebugLog("Ошибка GitHub: " .. error_msg:sub(1, 100), "ERROR")
        end

        return nil
end

-- NEW API: Ollama Request (Local)
-- OLLAMA УДАЛЕН (требует локальный сервер, не облачный)
-- Используйте Groq, GitHub или HuggingFace вместо этого

-- Основная API функция (УПРОЩЕННАЯ без вложенных pcall)
local function sendApiRequest(message, playerName, callback, ignore_cache)
    -- НОВОЕ: если callback не передан (старый формат), playerName это callback
    if type(playerName) == "function" then
        ignore_cache = callback
        callback = playerName
        playerName = nil
    end
    
    -- АНТИ-КРАШ: Проверка сообщения перед обработкой
    if not message or type(message) ~= "string" then
        addDebugLog("sendApiRequest: invalid message (nil or not string)", "ERROR")
        return
    end

    -- КЭШ: Проверяем есть ли уже ответ на этот вопрос
    -- FIX: Добавляем сигнатуру промпта в ключ кэша, чтобы разные личности давали разные ответы
    local prompt_sig = "default"
    if use_custom_prompt[0] then
        local p = custom_prompt_string or ""
        prompt_sig = "custom:" .. #p .. ":" .. p:sub(1, 20)
    elseif troll_mode[0] then
        prompt_sig = "troll:" .. sarcasm_level[0]
    elseif roleplay_mode[0] then
        prompt_sig = "rp"
    elseif smart_mode[0] then
        prompt_sig = "smart"
    end
    
    local cache_key = prompt_sig .. "||" .. message:lower():gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if not ignore_cache and response_cache[cache_key] then
        local cached = response_cache[cache_key]
        -- Проверяем не устарел ли кэш
        if os.time() - cached.timestamp < cache_lifetime then
            addDebugLog("Cache HIT: " .. cache_key:sub(1, 30), "INFO")
            if callback then
                callback(cached.answer, message)
            end
            return
        else
            -- Удаляем устаревший кэш
            response_cache[cache_key] = nil
        end
    end
    
    local api_providers = {"Groq", "GitHub"}
    local provider = api_providers[current_api[0] + 1]
    
    -- БЕЗОПАСНОЕ ПОЛУЧЕНИЕ КЛЮЧА
    local key = api_key_string and api_key_string ~= "" and api_key_string or safe_ffi_string(api_key, "")
    
    if debug_mode[0] then
        addDebugLog("API key check for " .. provider .. ": len=" .. #key .. ", first 10: " .. key:sub(1, 10), "DEBUG")
    end

    -- Проверка наличия ключа для всех провайдеров
    if not key or key == "" then
        addDebugLog("Empty API key for " .. provider, "ERROR")
        if sampAddChatMessage then
            sampAddChatMessage("API ключ не установлен! Используйте /setkey [ключ]", 0xFF0000)
        else
            print("[ERROR] API key not set! Use /setkey [key]")
        end
        return
    end
    
    -- RATE LIMITING: Проверка частоты запросов от игрока
    if playerName and last_api_request_time[playerName] then
        local time_since_last = os.clock() - last_api_request_time[playerName]
        if time_since_last < api_request_cooldown then
            addDebugLog("Rate limit: " .. playerName .. " must wait " .. string.format("%.1f", api_request_cooldown - time_since_last) .. "s", "WARN")
            return
        end
    end
    
    -- RATE LIMITING: Проверка максимального количества одновременных запросов
    if concurrent_api_requests >= max_concurrent_requests then
        addDebugLog("Too many concurrent requests (" .. concurrent_api_requests .. "/" .. max_concurrent_requests .. ")", "WARN")
        return
    end

    addDebugLog("Отправка запроса в " .. provider, "INFO")
    
    -- Увеличиваем счетчик одновременных запросов
    concurrent_api_requests = concurrent_api_requests + 1
    if playerName then
        last_api_request_time[playerName] = os.clock()
    end
    
    -- Безопасная инициализация статистики
    if not api_stats[provider] then
        api_stats[provider] = {requests = 0, successes = 0, errors = 0}
    end
    api_stats[provider].requests = api_stats[provider].requests + 1

    -- СИНХРОННО: thread создает вызывающий код, не здесь!
    -- ПАМЯТЬ: передаем имя игрока для контекста
    local smart_message = getSmartPrompt(message, playerName)
    if debug_mode[0] then
        addDebugLog("Готовим промпт для провайдера", "DEBUG")
        addDebugLog("Промпт длина: " .. #smart_message .. " байт", "DEBUG")
        if playerName then
            addDebugLog("Player context: " .. playerName, "DEBUG")
        end
    end
    local response = nil

        if provider == "Groq" then
            addDebugLog("Вызываем sendGroqRequest...", "INFO")
            response = sendGroqRequest(smart_message, key)
            addDebugLog("sendGroqRequest вернул: " .. tostring(response or "nil"), "INFO")
        elseif provider == "GitHub" then
            response = sendGitHubRequest(smart_message, key)
            
            -- НОВОЕ: Если GitHub заблокировал контент - пробуем с простым промптом
            if not response or response == "" then
                addDebugLog("GitHub заблокировал - пробуем простой промпт", "INFO")
                local simple_message = "Answer in Russian, max 90 chars: " .. toUTF8(message)
                response = sendGitHubRequest(simple_message, key)
            end
        end

        if response and response ~= "" then
            -- Применяем sanitizeResponse в резерве
            response = sanitizeResponse(response)
            addDebugLog("Получен (очищенный) ответ от " .. provider .. ": " .. response, "SUCCESS")
            api_stats[provider].successes = api_stats[provider].successes + 1
            
            -- RATE LIMITING: Уменьшаем счетчик одновременных запросов
            concurrent_api_requests = math.max(0, concurrent_api_requests - 1)
            
            -- КЭШ: Сохраняем ответ в кэш
            if cache_key and response and #response > 0 then
                response_cache[cache_key] = {
                    answer = response,
                    timestamp = os.time()
                }
                
                -- Ограничиваем размер кэша
                local cache_count = 0
                for _ in pairs(response_cache) do cache_count = cache_count + 1 end
                if cache_count > max_cache_size then
                    -- Удаляем самые старые записи
                    local oldest_key, oldest_time = nil, os.time()
                    for k, v in pairs(response_cache) do
                        if v.timestamp < oldest_time then
                            oldest_time = v.timestamp
                            oldest_key = k
                        end
                    end
                    if oldest_key then
                        response_cache[oldest_key] = nil
                    end
                end
                
                addDebugLog("Cache SAVED: " .. cache_key:sub(1, 30), "INFO")
            end
            
            callback(response, message)
        else
            addDebugLog("Первичный провайдер API: нет ответа. Пробуем фолл!", "ERROR")
            api_stats[provider].errors = api_stats[provider].errors + 1
            
            -- RATE LIMITING: Уменьшаем счетчик при ошибке
            concurrent_api_requests = math.max(0, concurrent_api_requests - 1)

            if api_fallback_enabled[0] then
                addDebugLog("Включен режим fallback - пробуем другие API", "INFO")
                local fallback_providers = {"Groq", "GitHub"}
                for i, fallback_provider in ipairs(fallback_providers) do
                    if fallback_provider ~= provider then
                        addDebugLog("Попытка fallback в " .. fallback_provider, "INFO")
                        local fallback_key = ""
                        if api_key then
                            local key_ptr = safe_ffi_string(api_key, "")
                            if key_ptr then
                                fallback_key = key_ptr
                            end
                        end
                        if fallback_key ~= "" then
                            local fallback_response = nil
                            if fallback_provider == "Groq" then
                                fallback_response = sendGroqRequest(smart_message, fallback_key)
                            elseif fallback_provider == "GitHub" then
                                fallback_response = sendGitHubRequest(smart_message, fallback_key)
                            end

                            if fallback_response and fallback_response ~= "" then
                                -- Применяем sanitizeResponse в fallback режиме
                                fallback_response = sanitizeResponse(fallback_response)
                                addDebugLog("Fallback успешен с " .. fallback_provider .. ": " .. fallback_response, "SUCCESS")
                                api_stats[fallback_provider].successes = api_stats[fallback_provider].successes + 1
                                callback(fallback_response, message)
                                return
                            else
                                api_stats[fallback_provider].errors = api_stats[fallback_provider].errors + 1
                            end
                        end
                    end
                end
            end

            callback("Не могу ответить, проблема с API.", message)
        end
end

-- Анти-спам
local function isSpam()
    local success, result = safe_pcall(function()
        if not anti_spam[0] then return false end

        local current_time = os.clock()
        if current_time - last_message_time < spam_window then
            message_count = message_count + 1
            if message_count > spam_threshold then
                addDebugLog("Обнаружен спам, пропускаем сообщение", "WARNING")
                return true
            end
        else
            message_count = 1
        end

        last_message_time = current_time
        return false
    end)

    return success and result or false
end

-- Команды
local function cmd_ii(param)
    local success, result = safe_pcall(function()
        if param == "log" then
            log_window_state[0] = not log_window_state[0]
            addDebugLog("Окно логов " .. (log_window_state[0] and "открыто" or "закрыто"), "INFO")
            sampAddChatMessage("[AI Bot] Окно логов " .. (log_window_state[0] and "открыто" or "закрыто"), 0x00FFFF)
        elseif param == "stats" then
            stats_window_state[0] = not stats_window_state[0]
            addDebugLog("Окно статистики " .. (stats_window_state[0] and "открыто" or "закрыто"), "INFO")
            sampAddChatMessage("[AI Bot] Окно статистики " .. (stats_window_state[0] and "открыто" or "закрыто"), 0x00FFFF)
        elseif param == "chat" then
            -- НОВОЕ: Открытие окна чата с ИИ
            chat_window_state[0] = not chat_window_state[0]
            addDebugLog("Окно чата с ИИ " .. (chat_window_state[0] and "открыто" or "закрыто"), "INFO")
            sampAddChatMessage("[AI Bot] Окно чата " .. (chat_window_state[0] and "открыто" or "закрыто"), 0x00FFFF)
        elseif param == "brain" or param == "memory" then
            memory_window_state[0] = not memory_window_state[0]
            if memory_window_state[0] then refreshMemoryViewer() end
            addDebugLog("Окно памяти " .. (memory_window_state[0] and "открыто" or "закрыто"), "INFO")
            sampAddChatMessage("[AI Bot] МОЗГИ ИИ " .. (memory_window_state[0] and "открыты" or "закрыты"), 0x00FFFF)
        elseif param and tonumber(param) then
            -- НОВОЕ: /ii [id] - установить target player ID
            local player_id = tonumber(param)
            if player_id >= 0 and player_id <= 999 then
                target_player_id[0] = player_id
                saveConfig()
                sampAddChatMessage("[AI Bot] Установлен Target ID: " .. player_id, 0x00FF00)
                sampAddChatMessage("[AI Bot] Бот будет отвечать только этому игроку", 0xFFFF00)
                addDebugLog("Target Player ID установлен: " .. player_id, "INFO")
                
                -- Проверка, онлайн ли игрок
                local connected_success, is_connected = pcall(sampIsPlayerConnected, player_id)
                if connected_success and is_connected then
                    local nick_success, nick = pcall(sampGetPlayerNickname, player_id)
                    if nick_success and nick then
                        sampAddChatMessage("[AI Bot] Игрок " .. nick .. " [" .. player_id .. "] онлайн", 0x00FFFF)
                    end
                else
                    sampAddChatMessage("[AI Bot] Игрок с ID " .. player_id .. " не в сети", 0xFF6600)
                end
            else
                sampAddChatMessage("[AI Bot] Ошибка: ID должен быть от 0 до 999", 0xFF0000)
            end
        else
            main_window_state[0] = not main_window_state[0]
            addDebugLog("Главное окно " .. (main_window_state[0] and "открыто" or "закрыто"), "INFO")
            sampAddChatMessage("[AI Bot] Главное окно " .. (main_window_state[0] and "открыто" or "закрыто"), 0x00FFFF)
        end
    end)
end

local function cmd_setkey(param)
    local success, result = safe_pcall(function()
        if param and #param > 0 then
            -- Сохраняем ключ как обычную строку
            api_key_string = tostring(param)
            -- Также обновляем imgui ключ с защитой
            safe_pcall(function()
                StrCopy(api_key, "")
                StrCopy(api_key, param)
            end)
            saveConfig()
            
            -- Проверяем что ключ действительно сохранился
            addDebugLog("Ключ установлен успешно", "SUCCESS")
            local saved_key = safe_ffi_string(api_key, "")
            addDebugLog("Ключ проверен в GUI: " .. (saved_key ~= "" and "ОК" or "ОШИБКА"), saved_key ~= "" and "SUCCESS" or "ERROR")
            
            addDebugLog("API ключ установлен через команду: " .. param:sub(1, 10) .. "...", "SUCCESS")
            if sampAddChatMessage then
                sampAddChatMessage("[AI Bot] API ключ установлен!", 0x00FF00)
                sampAddChatMessage("[AI Bot] Длина ключа: " .. #param .. " символов", 0xFFFFFF)
            end
        else
            if sampAddChatMessage then
                sampAddChatMessage("[AI Bot] Использование: /setkey [API_ключ]", 0xFF0000)
            else
                print("[AI Bot] Usage: /setkey [API_key]")
            end
        end
    end)
end

-- Вспомогательная: проверка вхождения значения в таблицу
local function tableContains(tbl, val)
    for _, v in ipairs(tbl) do
        if v == val then return true end
    end
    return false
end

-- Проверка ответа
local function shouldRespondToPlayer(playerId, playerName, text)
    local success, result = safe_pcall(function()
        if not playerId or not playerName or not text then
            return false
        end

        if type(playerId) ~= "number" or type(playerName) ~= "string" or type(text) ~= "string" then
            return false
        end

        -- ИЗМЕНЕНИЕ: Если активна задача, бот работает принудительно (игнорируем bot_enabled)
        if not task_state.active[0] then
            if not bot_enabled[0] or not auto_response[0] then
                return false
            end
        end
        
        if isSpam() then return false end

        -- ПОЛУЧАЕМ ID ИГРОКА (ВЫНЕСЕНО ИЗ БЛОКА ignore_own_messages)
        local my_id = nil
        local ok_myid, res_myid = pcall(sampGetPlayerIdByCharHandle, PLAYER_PED)
        if ok_myid then my_id = res_myid end

        -- СПЕЦИАЛЬНАЯ ОБРАБОТКА ДЛЯ СВОИХ СООБЩЕНИЙ
        if my_id and playerId == my_id then
            -- 1. Сначала проверяем защиту от ЭХА (всегда!)
            local clean_msg = cleanText(text)
            local current_time = os.clock()
            
            for i = #sent_messages_cache, 1, -1 do
                local item = sent_messages_cache[i]
                if current_time - item.time > 10 then
                    table.remove(sent_messages_cache, i)
                elseif item.text == clean_msg then
                    if debug_mode[0] then addDebugLog("Игнор эха (свое сообщение): " .. clean_msg, "DEBUG") end
                    return false
                end
            end

            -- 2. Если активна задача и включен ответ себе -> ОТВЕЧАЕМ (ПРИОРИТЕТ)
            if task_state.active[0] and task_state.respond_to_own[0] then
                if debug_mode[0] then addDebugLog("Ответ на свое сообщение (задача)", "INFO") end
                return true
            end

            -- 3. Если включен игнор своих сообщений -> ИГНОРИРУЕМ
            if ignore_own_messages[0] then
                return false
            end
        end

        if debug_mode[0] then
            addDebugLog("Проверка ответа для игрока ID: " .. tostring(playerId) .. ", ник: " .. tostring(playerName), "DEBUG")
        end

        if respond_to_all[0] then
            if debug_mode[0] then addDebugLog("Режим: ответ всем игрокам", "INFO") end
            return true
        end

        if respond_to_id[0] then
            -- Есть список целевых ID (target_ids_list приоритет) и упоминание ника
            if target_ids_list and #target_ids_list > 0 then
                if tableContains(target_ids_list, playerId) then
                    if debug_mode[0] then addDebugLog("Сообщение от игрока из списка ID: " .. playerId, "INFO") end
                    return true
                end
            else
                -- fallback на старую настройку: single ID или упоминание
                if target_player_id[0] == -1 then
                    local ok_myid, my_id = pcall(sampGetPlayerIdByCharHandle, PLAYER_PED)
                    if ok_myid and my_id then
                        local nick_success, my_nick = pcall(sampGetPlayerNickname, my_id)
                        if nick_success and my_nick then
                            if (type(my_nick) == 'string') and (text:find("@" .. my_nick) or text:find(my_nick)) then
                                if debug_mode[0] then addDebugLog("Обнаружено упоминание ника: " .. my_nick, "INFO") end
                                return true
                            end
                        end
                    end
                else
                    if playerId == target_player_id[0] then
                        if debug_mode[0] then addDebugLog("Сообщение от целевого игрока ID: " .. playerId, "INFO") end
                        return true
                    end
                end
            end
        end

        -- НОВОЕ: Проверка ключевых слов (триггеров)
        if trigger_keywords_list and #trigger_keywords_list > 0 then
            local lower_text = text:lower()
            for _, keyword in ipairs(trigger_keywords_list) do
                if lower_text:find(keyword, 1, true) then
                    if debug_mode[0] then addDebugLog("Сработал триггер на слово: " .. keyword, "INFO") end
                    return true
                end
            end
        end

        if debug_mode[0] then addDebugLog("Не подходит под критерии ответа", "DEBUG") end
        return false
    end)

    return success and result or false
end

-- Обработчик чата - ОПТИМИЗИРОВАННЫЙ без спама логов
function sampev.onServerMessage(color, text)
    if not isSampReady() then
        return
    end
    if not text or text == "" or type(text) ~= "string" then
        return
    end

    local playerId = -1
    local playerName = ""
    local messageText = ""

    -- Удаляем цветовые коды {RRGGBB} перед парсингом
    local clean = text:gsub("{%x%x%x%x%x%x}", "")
    
    local name_pattern, id_pattern = clean:match("^([%w_]+)%[(%d+)%]%s+говорит:")
    if name_pattern and id_pattern then
        playerName = name_pattern
        playerId = tonumber(id_pattern)
        messageText = clean:match("говорит:%s*(.+)") or ""
    else
        local name_only = clean:match("^([%w_]+)%s+говорит:")
        if name_only then
            playerName = name_only
            messageText = clean:match("говорит:%s*(.+)") or ""

            -- Быстрый поиск только среди активных игроков (до 100)
            for i = 0, 99 do
                local connected_success, is_connected = pcall(sampIsPlayerConnected, i)
                if connected_success and is_connected then
                    local nick_success, nick = pcall(sampGetPlayerNickname, i)
                    if nick_success and nick and nick == playerName then
                        playerId = i
                        break
                    end
                end
            end
        end
    end

    if playerId ~= -1 and playerName ~= "" and messageText ~= "" then
        if shouldRespondToPlayer(playerId, playerName, messageText) then
            if debug_mode[0] then 
                addDebugLog("Ответ игроку " .. playerName .. "[" .. playerId .. "]", "INFO") 
            end

            -- ПАМЯТЬ: Сохраняем сообщение игрока
            addToPlayerMemory(playerName, "user", messageText)

            -- НОВОЕ: История задачи
            if task_state.active[0] then
                addTaskHistory(playerName, messageText)
            end

            -- ИСПРАВЛЕНО: Задержка ПЕРЕД вызовом
            if response_delay[0] > 0 then
                safe_create_thread(function()
                    safe_wait(response_delay[0] * 1000)
                end)
            end
            
            sendApiRequest(messageText, playerName, function(response, original_message)
                if response and response ~= "" then
                    -- Проверяем, не ошибка ли это
                    local is_error = response:find("Ошибка") or response:find("ошибка") or response:find("лимит") or response:find("недоступен")
                    
                    if is_error then
                        -- Если ошибка - выводим только в лог
                        sampAddChatMessage("[AI Bot] " .. response, 0xFF0000)
                        addDebugLog("API ошибка: " .. response, "ERROR")
                    elseif manual_confirm[0] then
                        showConfirmation(response, original_message, playerName)
                    else
                        -- ПАМЯТЬ: Сохраняем ответ AI
                        addToPlayerMemory(playerName, "assistant", response)
                        
                        -- НОВОЕ: Если активна задача, обновляем её состояние (чтобы бот помнил, что ответил игроку)
                        if task_state.active[0] then
                            task_state.last_response = cleanText(response)
                            addTaskHistory("AI_Bot", cleanText(response)) -- Добавляем ответ бота в историю
                        end
                        
                        -- АНТИ-КРАШ: Безопасная отправка ответа в игровой чат
                        local clean_response = cleanText(response)
                        if clean_response and #clean_response > 0 then
                            -- ИСПОЛЬЗУЕМ НОВУЮ ФУНКЦИЮ С RP ДЕЙСТВИЯМИ
                            local send_success = processResponseActions(clean_response)
                            
                            if send_success then
                                addDebugLog("Ответ отправлен: " .. clean_response:sub(1, 30), "SUCCESS")
                                safe_create_thread(function()
                                    safe_wait(200)
                                    safe_pcall(function()
                                        if sampAddChatMessage then
                            local show_msg = true
                            if pending_player_name == "TaskTrigger" or task_state.active[0] then
                                if not task_state.notifications[0] then
                                    show_msg = false
                                end
                            end
                            
                            if show_msg then sampAddChatMessage("[AI Bot] Ответ подтвержден и отправлен", 0x00FF00) end
                                        end
                                    end)
                                end)
                            else
                                addDebugLog("Ошибка отправки ответа", "ERROR")
                            end
                        else
                            addDebugLog("Некорректный ответ для " .. playerName, "ERROR")
                        end
                    end
                end
            end)
        end
    end
end

-- НОВОЕ: Присваиваем функцию regenerateResponse (объявлена выше как forward declaration)
regenerateResponse = function()
    if pending_original_message and pending_original_message ~= "" then
        sampAddChatMessage("[AI Bot] Генерирую новый ответ...", 0xFFFF00)
        addDebugLog("Регенерация ответа для: " .. pending_original_message, "INFO")
        
        local saved_message = pending_original_message -- ВАЖНО: Сохраняем сообщение локально перед очисткой
        local saved_player_name = pending_player_name or "Unknown" -- Сохраняем имя (защита от nil)
        clearConfirmation()  -- Очищаем старое подтверждение
        
        -- Отправляем новый запрос с тем же сообщением
        sendApiRequest(saved_message, saved_player_name, function(response, original_message)
            local is_error = response:find("Ошибка") or response:find("ошибка") or response:find("лимит") or response:find("недоступен")
            
            if is_error then
                sampAddChatMessage("[AI Bot] " .. response, 0xFF0000)
            elseif manual_confirm[0] or saved_player_name == "TaskTrigger" then -- Всегда показываем окно для задач
            -- ВАЖНО: Если это задача (TaskTrigger), ВСЕГДА показываем окно, даже если ручное подтверждение выключено
            elseif manual_confirm[0] or saved_player_name == "TaskTrigger" or original_message:find("TaskTrigger") then 
            -- ВАЖНО: Если это задача (TaskTrigger) или включено ручное подтверждение - показываем окно
            elseif manual_confirm[0] or saved_player_name == "TaskTrigger" or (original_message and original_message:find("TaskTrigger")) then 
                showConfirmation(response, original_message, saved_player_name)  -- Передаём имя игрока
            else
                processResponseActions(cleanText(response))
            end
        end, true) -- true = игнорировать кэш (сгенерировать новый ответ)
    else
        sampAddChatMessage("[AI Bot] Ошибка: нет сообщения для регенерации", 0xFF0000)
    end
end

-- ============================================================================
-- IMGUI STYLING (BEAUTIFICATION)
-- ============================================================================
local function apply_custom_style()
    local style = imgui.GetStyle()
    local colors = style.Colors
    local clr = imgui.Col
    local ImVec4 = imgui.ImVec4

    -- Размеры и отступы (V2 - больше воздуха)
    style.WindowPadding = imgui.ImVec2(15, 15)
    style.FramePadding = imgui.ImVec2(8, 6)
    style.ItemSpacing = imgui.ImVec2(12, 8)
    style.ItemInnerSpacing = imgui.ImVec2(8, 6)
    style.IndentSpacing = 25.0
    style.ScrollbarSize = 14.0
    style.GrabMinSize = 12.0

    -- Закругления (V2 - более плавные)
    style.WindowRounding = 12.0
    style.ChildRounding = 10.0
    style.FrameRounding = 8.0
    style.PopupRounding = 10.0
    style.ScrollbarRounding = 12.0
    style.GrabRounding = 12.0
    style.TabRounding = 8.0
    style.WindowTitleAlign = imgui.ImVec2(0.5, 0.5)

    -- Cosmic Night Theme V2 (Фиолетовый неон)
    colors[clr.Text]                   = ImVec4(0.95, 0.96, 0.98, 1.00)
    colors[clr.TextDisabled]           = ImVec4(0.50, 0.50, 0.50, 1.00)
    colors[clr.WindowBg]               = ImVec4(0.09, 0.09, 0.12, 0.96)
    colors[clr.ChildBg]                = ImVec4(0.12, 0.12, 0.15, 0.50)
    colors[clr.PopupBg]                = ImVec4(0.08, 0.08, 0.10, 0.94)
    colors[clr.Border]                 = ImVec4(0.43, 0.43, 0.50, 0.30)
    colors[clr.BorderShadow]           = ImVec4(0.00, 0.00, 0.00, 0.00)
    
    colors[clr.FrameBg]                = ImVec4(0.15, 0.15, 0.18, 1.00)
    colors[clr.FrameBgHovered]         = ImVec4(0.20, 0.20, 0.24, 1.00)
    colors[clr.FrameBgActive]          = ImVec4(0.25, 0.25, 0.30, 1.00)
    
    colors[clr.TitleBg]                = ImVec4(0.09, 0.09, 0.12, 1.00)
    colors[clr.TitleBgActive]          = ImVec4(0.09, 0.09, 0.12, 1.00)
    colors[clr.TitleBgCollapsed]       = ImVec4(0.00, 0.00, 0.00, 0.51)
    
    colors[clr.MenuBarBg]              = ImVec4(0.14, 0.14, 0.14, 1.00)
    
    colors[clr.ScrollbarBg]            = ImVec4(0.02, 0.02, 0.02, 0.00)
    colors[clr.ScrollbarGrab]          = ImVec4(0.31, 0.31, 0.31, 1.00)
    colors[clr.ScrollbarGrabHovered]   = ImVec4(0.41, 0.41, 0.41, 1.00)
    colors[clr.ScrollbarGrabActive]    = ImVec4(0.51, 0.51, 0.51, 1.00)
    
    -- Акцентный цвет: Neon Purple / Violet
    colors[clr.CheckMark]              = ImVec4(0.75, 0.35, 0.95, 1.00)
    colors[clr.SliderGrab]             = ImVec4(0.75, 0.35, 0.95, 1.00)
    colors[clr.SliderGrabActive]       = ImVec4(0.85, 0.50, 1.00, 1.00)
    
    colors[clr.Button]                 = ImVec4(0.22, 0.22, 0.28, 1.00)
    colors[clr.ButtonHovered]          = ImVec4(0.35, 0.25, 0.45, 1.00)
    colors[clr.ButtonActive]           = ImVec4(0.30, 0.20, 0.40, 1.00)
    
    colors[clr.Header]                 = ImVec4(0.22, 0.22, 0.28, 1.00)
    colors[clr.HeaderHovered]          = ImVec4(0.35, 0.25, 0.45, 1.00)
    colors[clr.HeaderActive]           = ImVec4(0.30, 0.20, 0.40, 1.00)
    
    colors[clr.Separator]              = ImVec4(0.43, 0.43, 0.50, 0.50)
    colors[clr.SeparatorHovered]       = ImVec4(0.75, 0.35, 0.95, 0.78)
    colors[clr.SeparatorActive]        = ImVec4(0.75, 0.35, 0.95, 1.00)
    
    colors[clr.ResizeGrip]             = ImVec4(0.75, 0.35, 0.95, 0.25)
    colors[clr.ResizeGripHovered]      = ImVec4(0.75, 0.35, 0.95, 0.67)
    colors[clr.ResizeGripActive]       = ImVec4(0.75, 0.35, 0.95, 0.95)
    
    colors[clr.Tab]                    = ImVec4(0.15, 0.15, 0.18, 1.00)
    colors[clr.TabHovered]             = ImVec4(0.35, 0.25, 0.45, 1.00)
    colors[clr.TabActive]              = ImVec4(0.30, 0.20, 0.40, 1.00)
    colors[clr.TabUnfocused]           = ImVec4(0.10, 0.10, 0.12, 1.00)
    colors[clr.TabUnfocusedActive]     = ImVec4(0.15, 0.15, 0.18, 1.00)
    
    colors[clr.PlotLines]              = ImVec4(0.61, 0.61, 0.61, 1.00)
    colors[clr.PlotLinesHovered]       = ImVec4(1.00, 0.43, 0.35, 1.00)
    colors[clr.TextSelectedBg]         = ImVec4(0.75, 0.35, 0.95, 0.35)
    colors[clr.DragDropTarget]         = ImVec4(1.00, 1.00, 0.00, 0.90)
    colors[clr.NavHighlight]           = ImVec4(0.75, 0.35, 0.95, 1.00)
end
imgui.OnInitialize(apply_custom_style)

-- ============================================================================
-- GUI TABS (SPLIT TO AVOID UPVALUE LIMIT)
-- ============================================================================

local function DrawTab_Settings()
    if imgui.BeginTabItem(u8"Настройки") then
        imgui.Spacing()
        
        imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.5, 1.0), u8"Быстрый старт для новичков:")
        imgui.BulletText(u8"1. Установите API ключ командой: /setkey ВАШ_КЛЮЧ")
        imgui.BulletText(u8"2. Включите бота галочкой ниже")
        imgui.BulletText(u8"3. Выберите режим работы (умный/RP/свой)")
        imgui.BulletText(u8"4. Готово! Бот будет отвечать на сообщения в чате")
        imgui.Separator()
        
        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(1.0, 0.8, 0.0, 1.0), u8"Основные настройки")
        imgui.Separator()

        if imgui.Checkbox(u8"Включить бота", bot_enabled) then
            saveConfig()
            addDebugLog("Бот " .. (bot_enabled[0] and "включен" or "выключен"), "INFO")
        end
        imgui.SameLine()
        imgui.TextDisabled(u8"(Включить/выключить бота целиком)")
        imgui.Spacing()
        
        -- ДОБАВЛЕНА КНОПКА ДЛЯ ОТКРЫТИЯ НАСТРОЕК API И МОДЕЛЕЙ
        if imgui.Button(u8"Настройки API и Моделей", imgui.ImVec2(-1, 30)) then
            api_window_state[0] = true
        end
        
        if imgui.Button(u8"Открыть ЧАТ С ИИ", imgui.ImVec2(-1, 30)) then
            chat_window_state[0] = true
        end
        imgui.TextColored(imgui.ImVec4(0.0, 1.0, 0.5, 1.0), u8"Общайтесь с ИИ напрямую без отправки в игровой чат!")

        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(1.0, 0.5, 0.0, 1.0), toUTF8("Режим подтверждения"))
        imgui.Separator()

        if imgui.Checkbox(toUTF8("Ручное подтверждение ответов"), manual_confirm) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(контролируй перед перед отправкой)"))

        if manual_confirm[0] then
            imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8("Кнопки: [2] - отправить, [3] - отклонить"))
            if show_confirmation then
                imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), toUTF8("Ожидается подтверждение..."))
            end
        else
            imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), toUTF8("Режим: автоматическая отправка ответов"))
        end

        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(1.0, 0.2, 1.0, 1.0), toUTF8("Настройки таргета"))
        imgui.Separator()

        if imgui.Checkbox(toUTF8("Отвечать всем игрокам"), respond_to_all) then
            if respond_to_all[0] then
                respond_to_id[0] = false
            end
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(бот будет отвечать на все сообщения)"))

        if imgui.Checkbox(toUTF8("Отвечать конкретным ID"), respond_to_id) then
            if respond_to_id[0] then
                respond_to_all[0] = false
            else
                -- When disabling, reset target settings safely to avoid unpredictable states
                target_player_id[0] = -1
                StrCopy(target_ids_input, "")
                target_ids_list = {}
            end
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(только определённым людям или группе ID)"))

        if respond_to_id[0] then
            imgui.Text(toUTF8("ID целевого игрока (-1 = отключено):"))
            imgui.SameLine()
            if imgui.InputInt(toUTF8("##target_id"), target_player_id) then
                saveConfig()
            end

            if target_player_id[0] == -1 then
                imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8("Режим: отвечать на несколько лиц"))
            else
                imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), toUTF8("Режим: отвечать только игроку ID " .. target_player_id[0]))

                if isSampReady() then
                    local connected_success, is_connected = pcall(sampIsPlayerConnected, target_player_id[0])
                    if connected_success and is_connected then
                        local nick_success, nick = pcall(sampGetPlayerNickname, target_player_id[0])
                        if nick_success and nick then
                            imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8("Игрока звать: " .. nick))
                        end
                    else
                        imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), toUTF8("Игрок не найден/офлайн"))
                    end
                end
            end

            imgui.Spacing()
            imgui.Text(toUTF8("Несколько ID (через запятую/пробел/;):"))
            if imgui.InputText(toUTF8("##target_ids_input"), target_ids_input, 256) then
                -- обновляем список при изменении строки
                updateTargetIDsFromInput()
                saveConfig()  -- ДОБАВЛЕНО: Сохранение при вводе
            end
            imgui.SameLine()
            if imgui.Button(toUTF8("Применить ID")) then
                updateTargetIDsFromInput()
                saveConfig()  -- ДОБАВЛЕНО: Сохранение при применении
            end

            local parsed_display = "(пусто)"
            if target_ids_list and #target_ids_list > 0 then
                parsed_display = table.concat(target_ids_list, ", ")
            end
            imgui.TextColored(imgui.ImVec4(0.7, 0.9, 0.3, 1), toUTF8("Текущий список ID: " .. parsed_display))
        end

        -- НОВЫЕ НАСТРОЙКИ (v4.3)
        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(0.2, 1.0, 1.0, 1.0), toUTF8("RP Функции и Триггеры"))
        imgui.Separator()

        if imgui.Checkbox(toUTF8("Auto-RP Actions (*текст* -> /me)"), auto_rp_actions) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(бот сам отыгрывает действия)"))

        imgui.Text(toUTF8("Ключевые слова (триггеры) через запятую:"))
        if imgui.InputText(toUTF8("##keywords"), trigger_keywords, 512) then
            trigger_keywords_list = parseKeywords(safe_ffi_string(trigger_keywords, ""))
            saveConfig()
        end
        imgui.TextDisabled(toUTF8("Пример: бот, помощь, админ, привет"))
        if #trigger_keywords_list > 0 then
            imgui.TextColored(imgui.ImVec4(0.5, 0.8, 1.0, 1.0), toUTF8("Активные слова: " .. table.concat(trigger_keywords_list, ", ")))
        end
        -- КОНЕЦ НОВЫХ НАСТРОЕК

        imgui.Spacing()
        if imgui.Checkbox(toUTF8("Игнорировать свои сообщения"), ignore_own_messages) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(бот не будет отвечать на свои сообщения)"))

        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(1.0, 0.8, 0.2, 1.0), toUTF8("Режимы работы"))
        imgui.Separator()

        if imgui.Checkbox(toUTF8("Умный режим"), smart_mode) then
            if smart_mode[0] then
                use_custom_prompt[0] = false
                roleplay_mode[0] = false
            end
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(универсальный стиль)"))

        imgui.SameLine()
        if imgui.Checkbox(toUTF8("RP режим"), roleplay_mode) then
            if roleplay_mode[0] then
                use_custom_prompt[0] = false
                smart_mode[0] = false
            end
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(грубый стиль)"))

        if imgui.Checkbox(toUTF8("Свой промпт"), use_custom_prompt) then
            if use_custom_prompt[0] then
                smart_mode[0] = false
                roleplay_mode[0] = false
            end
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(настройте во вкладке 'Промпты')"))
        
        imgui.EndTabItem()
    end
end

local function DrawTab_Prompts()
    if imgui.BeginTabItem(u8"Промпты") then
        imgui.Spacing()
        
        imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.5, 1.0), u8"Что такое промпт?")
        imgui.TextWrapped(u8"Промпт - это инструкция для ИИ о том, как он должен себя вести. Выберите готовый пресет или создайте свой!")
        imgui.Separator()
        imgui.Spacing()

        if use_custom_prompt[0] then
            -- === ВЫБОР ПРЕСЕТОВ ПРОМПТОВ ===
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.8, 1.0), toUTF8("ВСТРОЕННЫЕ ПРЕСЕТЫ"))
            imgui.PushItemWidth(300)
    
            -- ИСПОЛЬЗУЕМ LISTBOX ВМЕСТО COMBO ДЛЯ ИЗБЕЖАНИЯ ОШИБКИ С ДИНАМИЧЕСКИМИ СТРОКАМИ
            local preset_items = {"Надзиратель (тюремный жаргон)", "Злой человек (агрессия, мат)", "Ребенок 6-8 лет (ошибки)"}
            if imgui.BeginCombo(toUTF8("##preset_selector"), toUTF8(preset_items[current_preset[0] + 1] or "Выбери пресет")) then
                for i, name in ipairs(preset_items) do
                    local is_selected = (current_preset[0] == i - 1)
                    if imgui.Selectable(toUTF8(name), is_selected) then
                        current_preset[0] = i - 1
                        -- Загружаем выбранный встроенный пресет
                        if current_preset[0] == 0 then
                            local rps = fromUTF8(safe_ffi_string(rps_buffer, ""))
                            local strict_with_custom_rps = preset_warden_template:gsub("%%RPS_LIST%%", rps)
                            local p = warden_mode_rules[0] and strict_with_custom_rps or preset_warden_lite
                            custom_prompt_string = p
                            StrCopy(custom_prompt, toUTF8(p))
                            addDebugLog("Загружен пресет: Надзиратель", "INFO")
                        elseif current_preset[0] == 1 then
                            custom_prompt_string = preset_angry
                            StrCopy(custom_prompt, toUTF8(preset_angry))
                            addDebugLog("Загружен пресет: Злой человек", "INFO")
                        elseif current_preset[0] == 2 then
                            custom_prompt_string = preset_kid
                            StrCopy(custom_prompt, toUTF8(preset_kid))
                            addDebugLog("Загружен пресет: Ребенок", "INFO")
                        end
                        selected_custom_prompt[0] = -1  -- Сбрасываем выбор кастомного промпта
                        saveConfig()
                    end
                end
                imgui.EndCombo()
            end
            imgui.PopItemWidth()
            
            -- Подсказки для встроенных пресетов
            if current_preset[0] == 0 then
                imgui.TextColored(imgui.ImVec4(1, 0.8, 0, 1), toUTF8("Строгий надзиратель."))
                if imgui.Checkbox(toUTF8("Следовать РПС (правилам и наказаниям)"), warden_mode_rules) then
                    local rps = fromUTF8(safe_ffi_string(rps_buffer, ""))
                    local strict_with_custom_rps = preset_warden_template:gsub("%%RPS_LIST%%", rps)
                    local p = warden_mode_rules[0] and strict_with_custom_rps or preset_warden_lite
                    custom_prompt_string = p
                    StrCopy(custom_prompt, toUTF8(p))
                    saveConfig()
                end
                imgui.SameLine()
                imgui.TextDisabled(toUTF8("(?)"))
                if imgui.IsItemHovered() then
                    imgui.SetTooltip(toUTF8("ВКЛ: использует пункты 1.1, 3.3 и сроки.\nВЫКЛ: просто угрожает, без цифр."))
                end
                
                if warden_mode_rules[0] then
                    if imgui.CollapsingHeader(toUTF8("Редактировать список РПС (Правила)")) then
                        imgui.Text(toUTF8("Введите список нарушений и наказаний:"))
                        imgui.InputTextMultiline(toUTF8("##rps_editor"), rps_buffer, 4096, imgui.ImVec2(-1, 150))
                        
                        if imgui.Button(toUTF8("Применить изменения РПС")) then
                            local rps = fromUTF8(safe_ffi_string(rps_buffer, ""))
                            local p = preset_warden_template:gsub("%%RPS_LIST%%", rps)
                            custom_prompt_string = p
                            StrCopy(custom_prompt, toUTF8(p))
                            saveConfig()
                            sampAddChatMessage("[AI Bot] Список РПС обновлен и применен!", 0x00FF00)
                        end
                        imgui.SameLine()
                        if imgui.Button(toUTF8("Сбросить РПС")) then
                            StrCopy(rps_buffer, toUTF8(default_rps))
                        end
                    end
                end
            elseif current_preset[0] == 1 then
                imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), toUTF8("Очень злой! Кричит КАПСЛОКОМ, грубит, материтcя через *"))
            elseif current_preset[0] == 2 then
                imgui.TextColored(imgui.ImVec4(0, 1, 0.5, 1), toUTF8("Маленький ребенок. Делает ошибки, пишет 'превет' и 'спосибо'"))
            end
            
            imgui.Spacing()
            
            -- === КАСТОМНЫЕ ПРОМПТЫ ПОЛЬЗОВАТЕЛЯ ===
            imgui.TextColored(imgui.ImVec4(1.0, 0.5, 1.0, 1.0), toUTF8("ТВОИ ПРОМПТЫ (" .. #custom_prompts_list .. " шт.)"))
            
            if #custom_prompts_list > 0 then
                imgui.PushItemWidth(300)
                -- Используем BeginChild вместо BeginListBox для совместимости
                imgui.BeginChild("##custom_prompt_selector", imgui.ImVec2(300, 80), true)
                for i, p in ipairs(custom_prompts_list) do
                    local is_selected = (selected_custom_prompt[0] == i - 1)
                    if imgui.Selectable(toUTF8(p.name), is_selected) then
                        selected_custom_prompt[0] = i - 1
                        -- Загружаем выбранный кастомный промпт
                        local prompt_text = getCustomPromptText(i)
                        if prompt_text then
                            custom_prompt_string = prompt_text
                            StrCopy(custom_prompt, toUTF8(prompt_text))
                            addDebugLog("Загружен кастомный промпт: " .. p.name, "INFO")
                            current_preset[0] = -1  -- Сбрасываем встроенный пресет
                            saveConfig()
                        end
                    end
                end
                imgui.EndChild()
                imgui.PopItemWidth()
                
                imgui.SameLine()
                if imgui.Button(toUTF8("Удалить")) then
                    if selected_custom_prompt[0] >= 0 then
                        deleteCustomPrompt(selected_custom_prompt[0] + 1)
                        selected_custom_prompt[0] = -1
                        StrCopy(custom_prompt_name, "")
                    end
                end
            else
                imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1), toUTF8("Нет сохраненных промптов. Создай первый!"))
            end
            
            imgui.Spacing()
            
            -- Форма для создания нового промпта
            imgui.TextColored(imgui.ImVec4(0.5, 1.0, 0.5, 1.0), toUTF8("СОЗДАТЬ НОВЫЙ ПРОМПТ"))
            imgui.Separator()
            
            -- КНОПКИ ШАБЛОНОВ
            if imgui.Button(toUTF8("Копировать из редактора")) then
                 local txt = safe_ffi_string(custom_prompt, "")
                 StrCopy(new_prompt_text, txt)
                 sampAddChatMessage("[AI Bot] Текст из редактора скопирован!", 0xFFFF00)
            end
            imgui.SameLine()
            if imgui.Button(toUTF8("Шаблон: Надзиратель")) then
                 StrCopy(new_prompt_text, toUTF8(preset_warden_strict))
                 StrCopy(custom_prompt_name, toUTF8("Мой Надзиратель"))
                 sampAddChatMessage("[AI Bot] Шаблон 'Надзиратель' загружен!", 0xFFFF00)
            end
            imgui.SameLine()
            if imgui.Button(toUTF8("Вставить список РПС")) then
                 local current = fromUTF8(safe_ffi_string(new_prompt_text, ""))
                 local rps = "\n\nСПИСОК НАРУШЕНИЙ:\n" .. default_rps .. "\n"
                 StrCopy(new_prompt_text, toUTF8(current .. rps))
            end
            
            imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), toUTF8("1. Имя нового промпта:"))
            imgui.PushItemWidth(300)
            imgui.InputText(toUTF8("##new_prompt_name"), custom_prompt_name, 128)
            imgui.PopItemWidth()
            
            imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), toUTF8("2. Текст нового промпта:"))
            imgui.InputTextMultiline(toUTF8("##new_prompt_text"), new_prompt_text, 4096, imgui.ImVec2(600, 150))
            
            if imgui.Button(toUTF8("Сохранить / Обновить промпт"), imgui.ImVec2(250, 30)) then
                -- Читаем имя
                local name_raw = ffi.string(custom_prompt_name)
                local name = fromUTF8(name_raw):gsub("^%s+", ""):gsub("%s+$", "")
                
                -- Читаем текст из НОВОГО поля (используем ffi.string вместо safe_ffi_string)
                local prompt_text_raw = ffi.string(new_prompt_text)
                local prompt_text = fromUTF8(prompt_text_raw):gsub("^%s+", ""):gsub("%s+$", "")
                
                if name ~= "" and prompt_text ~= "" then
                    if addCustomPrompt(name, prompt_text) then
                        StrCopy(custom_prompt_name, "")
                        StrCopy(new_prompt_text, "")
                        sampAddChatMessage("[AI Bot] Промпт '" .. name .. "' сохранен/обновлен!", 0x00FF00)
                        addDebugLog("Сохранён промпт: " .. name .. " (длина: " .. #prompt_text .. " симв.)", "INFO")
                    else
                        sampAddChatMessage("[AI Bot] Ошибка сохранения", 0xFF0000)
                    end
                else
                    if name == "" then
                        sampAddChatMessage("[AI Bot] Введи имя промпта!", 0xFF0000)
                    else
                        sampAddChatMessage("[AI Bot] Введи текст промпта!", 0xFF0000)
                    end
                end
            end
            
            imgui.Separator()
            
            -- Поле редактирования промпта
            imgui.Text(toUTF8("Редактор промпта (можно изменять вручную):"))
            if imgui.InputTextMultiline(toUTF8("##custom_prompt"), custom_prompt, 4096, imgui.ImVec2(0, 150)) then
                -- ИСПРАВЛЕНО: imgui хранит в UTF-8, конвертируем в CP1251 для внутреннего использования
                local utf8_prompt = safe_ffi_string(custom_prompt, "")
                custom_prompt_string = fromUTF8(utf8_prompt)
                -- При ручном редактировании сбрасываем пресеты
                current_preset[0] = -1
                selected_custom_prompt[0] = -1
                saveConfig()
            end
            
            -- Кнопки управления
            if imgui.Button(toUTF8("Сбросить к выбранному пресету")) then
                if current_preset[0] == 0 then
                    local rps = fromUTF8(safe_ffi_string(rps_buffer, ""))
                    local strict_with_custom_rps = preset_warden_template:gsub("%%RPS_LIST%%", rps)
                    local p = warden_mode_rules[0] and strict_with_custom_rps or preset_warden_lite
                    custom_prompt_string = p
                    StrCopy(custom_prompt, toUTF8(p))
                    addDebugLog("Промпт сброшен: Надзиратель", "INFO")
                elseif current_preset[0] == 1 then
                    custom_prompt_string = preset_angry
                    StrCopy(custom_prompt, toUTF8(preset_angry))
                    addDebugLog("Промпт сброшен: Злой", "INFO")
                elseif current_preset[0] == 2 then
                    custom_prompt_string = preset_kid
                    StrCopy(custom_prompt, toUTF8(preset_kid))
                    addDebugLog("Промпт сброшен: Ребенок", "INFO")
                elseif selected_custom_prompt[0] >= 0 then
                    -- Сброс к выбранному кастомному промпту
                    local prompt_text = getCustomPromptText(selected_custom_prompt[0] + 1)
                    if prompt_text then
                        custom_prompt_string = prompt_text
                        StrCopy(custom_prompt, toUTF8(prompt_text))
                        addDebugLog("Промпт сброшен к кастомному", "INFO")
                    end
                else
                    -- Нет выбранного пресета - сброс к дефолту
                    local rps = fromUTF8(safe_ffi_string(rps_buffer, ""))
                    local strict_with_custom_rps = preset_warden_template:gsub("%%RPS_LIST%%", rps)
                    local p = warden_mode_rules[0] and strict_with_custom_rps or preset_warden_lite
                    custom_prompt_string = p
                    StrCopy(custom_prompt, toUTF8(p))
                    current_preset[0] = 0
                    addDebugLog("Промпт сброшен к дефолту: Надзиратель", "INFO")
                end
                saveConfig()
            end
            
            imgui.SameLine()
            if imgui.Button(toUTF8(" Тест промпта (привет)")) then
                local test_message = "привет"
                addDebugLog("Тестируем промпт с сообщением: " .. test_message, "INFO")
                sendApiRequest(test_message, "Test", function(response, original_message)  -- ИСПРАВЛЕНО: добавлен playerName
                    local is_error = response:find("Ошибка") or response:find("ошибка") or response:find("лимит") or response:find("недоступен")
                    
                    if is_error then
                        sampAddChatMessage("[AI Bot] " .. response, 0xFF0000)
                    elseif manual_confirm[0] then
                        showConfirmation(response, original_message, "Test")  -- Передаём имя "Test"
                    else
                        sampAddChatMessage("[AI Bot] Тест: " .. cleanText(response), 0x00FFFF)
                    end
                end)
            end
            
            imgui.SameLine()
            if imgui.Button(toUTF8("Амнезия (Сброс памяти)")) then
                clearAIMemory()
            end
            if imgui.IsItemHovered() then
                imgui.SetTooltip(toUTF8("ИИ забудет все диалоги и историю задач.\nНастройки и промпты НЕ удалятся."))
            end
            
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0, 1, 1, 1), toUTF8("================================================"))
            imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), toUTF8("ИНСТРУКЦИЯ:"))
            imgui.TextColored(imgui.ImVec4(0.8, 0.8, 0.8, 1), toUTF8("1. Выбери встроенный пресет или свой промпт"))
            imgui.TextColored(imgui.ImVec4(0.8, 0.8, 0.8, 1), toUTF8("2. Отредактируй текст в поле ниже (если нужно)"))
            imgui.TextColored(imgui.ImVec4(0.8, 0.8, 0.8, 1), toUTF8("3. Нажми 'Сохранить' чтобы создать свой промпт"))
            imgui.TextColored(imgui.ImVec4(0.8, 0.8, 0.8, 1), toUTF8("4. Все твои промпты сохраняются автоматически!"))
            imgui.TextColored(imgui.ImVec4(0, 1, 1, 1), toUTF8("================================================"))
        else
            -- Если custom prompt не включен
            imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), u8"Включите 'Свой промпт' во вкладке Настройки")
            imgui.TextWrapped(u8"Чтобы использовать эту вкладку, перейдите в 'Настройки' и включите галочку 'Свой промпт'")
        end
        
        imgui.EndTabItem()
    end
end

-- ФУНКЦИИ СОХРАНЕНИЯ ПРОГРЕССА ЗАДАЧ
local function saveTaskProgress()
    safe_pcall(function()
        local data = {
            current_task = task_state.current_task,
            last_response = task_state.last_response,
            input_text = safe_ffi_string(task_state.input, ""),
            history = task_state.history -- Сохраняем историю
        }
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_task_progress.json", "w")
        if file then
            file:write(json.encode(data))
            file:close()
            addDebugLog("Прогресс задачи сохранен", "SUCCESS")
        end
    end)
end

local function loadTaskProgress()
    safe_pcall(function()
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_task_progress.json", "r")
        if file then
            local content = file:read("*a")
            file:close()
            local data = json.decode(content)
            if data then
                task_state.current_task = data.current_task or ""
                task_state.last_response = data.last_response or ""
                task_state.history = data.history or {} -- Загружаем историю
                if data.input_text then
                    StrCopy(task_state.input, data.input_text)
                end
                if task_state.current_task ~= "" then
                    addDebugLog("Прогресс задачи восстановлен", "INFO")
                end
            end
        end
    end)
end

-- === ФУНКЦИИ ПРЕСЕТОВ ЗАДАЧ ===
local function saveTaskPresets()
    local success, result = safe_pcall(function()
        local data = {
            schema_version = 1,
            presets = task_presets
        }
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_task_presets.json", "w")
        if file then
            file:write(json.encode(data, {indent = true}))
            file:close()
        end
    end)
end

local function loadTaskPresets()
    local success, result = safe_pcall(function()
        local file = io.open(getWorkingDirectory() .. "\\moonloader\\config\\ii_task_presets.json", "r")
        if file then
            local data = file:read("*a")
            file:close()
            local loaded = json.decode(data)
            if loaded and loaded.presets then
                task_presets = loaded.presets
                addDebugLog("Загружено " .. #task_presets .. " пресетов задач", "SUCCESS")
            end
        else
            -- Файла нет - создаем пустой
            task_presets = {}
            saveTaskPresets()
            addDebugLog("Создан пустой файл пресетов задач", "INFO")
        end
    end)
end

local function addTaskPreset(name, task_text)
    if not name or name == "" then return false end
    if not task_text or task_text == "" then return false end
    
    for i, p in ipairs(task_presets) do
        if p.name == name then
            p.task = task_text
            saveTaskPresets()
            return true
        end
    end
    
    table.insert(task_presets, {
        name = name,
        task = task_text
    })
    saveTaskPresets()
    return true
end

local function deleteTaskPreset(index)
    if index < 1 or index > #task_presets then return false end
    table.remove(task_presets, index)
    saveTaskPresets()
    return true
end

local function DrawTab_Tasks()
    if imgui.BeginTabItem(u8"Задачи") then
        imgui.Spacing()
        
        -- ПРЕСЕТЫ
        imgui.TextColored(imgui.ImVec4(1.0, 0.8, 0.0, 1.0), u8"Пресеты задач")
        
        if #task_presets > 0 then
            imgui.PushItemWidth(250)
            if imgui.BeginCombo(u8"##task_preset_selector", u8(task_presets[selected_task_preset[0] + 1] and task_presets[selected_task_preset[0] + 1].name or "Выберите пресет")) then
                for i, p in ipairs(task_presets) do
                    local is_selected = (selected_task_preset[0] == i - 1)
                    if imgui.Selectable(u8(p.name), is_selected) then
                        selected_task_preset[0] = i - 1
                        local task_text = p.task or ""
                        StrCopy(task_state.input, task_text)
                        addDebugLog("Загружен пресет задачи: " .. p.name, "INFO")
                    end
                end
                imgui.EndCombo()
            end
            imgui.PopItemWidth()
            
            imgui.SameLine()
            if imgui.Button(u8"Удалить##task") then
                if selected_task_preset[0] >= 0 then
                    deleteTaskPreset(selected_task_preset[0] + 1)
                    selected_task_preset[0] = -1
                end
            end
        else
            imgui.TextDisabled(u8"(Нет сохраненных пресетов)")
        end
        
        imgui.SameLine()
        if imgui.Button(u8"Сохранить текущую") then
            imgui.OpenPopup(u8"Сохранить пресет")
        end
        
        if imgui.BeginPopupModal(u8"Сохранить пресет", nil, imgui.WindowFlags.AlwaysAutoResize) then
            imgui.Text(u8"Название пресета:")
            imgui.InputText(u8"##new_preset_name", new_preset_name, 128)
            
            if imgui.Button(u8"Сохранить", imgui.ImVec2(120, 0)) then
                local name = fromUTF8(safe_ffi_string(new_preset_name, ""))
                local task = safe_ffi_string(task_state.input, "")
                
                if name ~= "" and task ~= "" then
                    addTaskPreset(name, task)
                    StrCopy(new_preset_name, "")
                    imgui.CloseCurrentPopup()
                end
            end
            imgui.SameLine()
            if imgui.Button(u8"Отмена", imgui.ImVec2(120, 0)) then
                imgui.CloseCurrentPopup()
            end
            imgui.EndPopup()
        end
        
        imgui.Separator()
        imgui.Spacing()
        
        imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.5, 1.0), u8"Постановка задачи ИИ")
        imgui.Separator()
        
        imgui.TextWrapped(u8"Опишите, что бот должен сделать. Например: 'Проведи тренировку для новобранцев', 'Расскажи анекдот', 'Организуй построение'.")
        
        imgui.InputTextMultiline(u8"##task_input", task_state.input, 2048, imgui.ImVec2(-1, 150))
        
        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), u8"Настройки выполнения:")
        
        if imgui.Checkbox(u8"Отвечать всем", respond_to_all) then
            if respond_to_all[0] then respond_to_id[0] = false end
            saveConfig()
        end
        imgui.SameLine()
        if imgui.Checkbox(u8"Отвечать по ID", respond_to_id) then
            if respond_to_id[0] then respond_to_all[0] = false end
            saveConfig()
        end
        
        if respond_to_id[0] then
            imgui.PushItemWidth(120)
            if imgui.InputInt(u8"ID игрока##task", target_player_id) then
                saveConfig()
            end
            imgui.PopItemWidth()
        end
        
        if imgui.Checkbox(u8"Отвечать на мои сообщения", task_state.respond_to_own) then
            saveConfig()
        end
        imgui.SameLine()
        if imgui.Checkbox(u8"Игнорировать основной промпт", task_state.ignore_persona) then
            saveConfig()
        end
        imgui.SameLine()
        if imgui.Checkbox(u8"Уведомления", task_state.notifications) then
            saveConfig()
        end
        imgui.Spacing()
        
        if imgui.Button(u8"Выполнить / Возобновить", imgui.ImVec2(-1, 40)) then
            local raw_task = safe_ffi_string(task_state.input, "")
            if raw_task ~= "" then
                local new_task = fromUTF8(raw_task)
                local is_resuming = (new_task == task_state.current_task and task_state.last_response ~= "")
                
                if new_task ~= task_state.current_task then
                    task_state.last_response = "" -- Сбрасываем память только если задача новая
                    task_state.history = {} -- Очищаем историю для новой задачи
                end
                
                task_state.current_task = new_task
                task_state.active[0] = true
                
                if is_resuming then
                    if task_state.notifications[0] then sampAddChatMessage("[AI Bot] Задача возобновлена. Контекст сохранен.", 0x00FF00) end
                else
                    addDebugLog("Запущена задача: " .. task_state.current_task, "INFO")
                    if task_state.notifications[0] then sampAddChatMessage("[AI Bot] Задача принята! Начинаю выполнение...", 0x00FF00) end
                    local start_prompt = "Твоя задача: " .. task_state.current_task .. ". Начни выполнять её прямо сейчас. Напиши первое сообщение в чат. ГОВОРИ УТВЕРДИТЕЛЬНО. НЕ ЗАДАВАЙ ВОПРОСОВ (типа 'готовы?'). ПРОСТО ОТДАВАЙ ПРИКАЗЫ."
                    safe_create_thread(function()
                        sendApiRequest(start_prompt, "TaskTrigger", function(response, original_message)
                             local clean_response = cleanText(response)
                             if clean_response and #clean_response > 0 then
                                showConfirmation(clean_response, original_message, "TaskTrigger")
                             end
                        end)
                    end)
                end
            else
                if task_state.notifications[0] then sampAddChatMessage("[AI Bot] Введите текст задачи!", 0xFF0000) end
            end
        end
        
        imgui.Spacing()
        imgui.Separator()
        
        if task_state.active[0] then
            imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), u8"ТЕКУЩАЯ ЗАДАЧА АКТИВНА:")
            imgui.TextWrapped(u8(task_state.current_task))
            
            if not bot_enabled[0] then
                imgui.TextColored(imgui.ImVec4(1, 0.5, 0, 1), u8"(Бот активен для задачи, хотя выключен в настройках)")
            end
            
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 1.0, 1.0), u8"Управление выполнением:")
            local enter_pressed = imgui.InputText(u8"##next_step", task_state.next_step_input, 512, imgui.InputTextFlags.EnterReturnsTrue)
            
            -- Глобальный Enter (если фокус в окне, но не в полях ввода)
            local global_enter = false
            if not imgui.IsAnyItemActive() and imgui.IsWindowFocused() and imgui.IsKeyPressed(vk.VK_RETURN) and not confirmation_window_state[0] then
                global_enter = true
            end
            
            imgui.SameLine()
            if imgui.Button(u8"Продолжить / След. шаг") or enter_pressed or global_enter then
                 local next_step = safe_ffi_string(task_state.next_step_input, "")
                 local prompt = ""
                 
                 local context_add = ""
                 if task_state.last_response ~= "" then
                    context_add = " Твоя последняя фраза была: \"" .. task_state.last_response .. "\". "
                 end
                 
                 if next_step ~= "" then
                     prompt = "Контекст задачи: " .. task_state.current_task .. "." .. context_add .. "Твое следующее действие: " .. fromUTF8(next_step) .. ". Выполни это. Не задавай вопросов."
                 else
                     prompt = "Продолжай выполнение текущей задачи (" .. task_state.current_task .. ")." .. context_add .. " НЕ ПОВТОРЯЙСЯ. НЕ НАЧИНАЙ ЗАНОВО. Пиши СЛЕДУЮЩУЮ часть текста/истории. ГОВОРИ УТВЕРДИТЕЛЬНО."
                 end
                 
                 safe_create_thread(function()
                     sendApiRequest(prompt, "TaskTrigger", function(response, original_message)
                         local clean_response = cleanText(response)
                         if clean_response and #clean_response > 0 then
                            showConfirmation(clean_response, original_message, "TaskTrigger")
                         end
                    end)
                 end)
                 
                 if enter_pressed then
                    StrCopy(task_state.next_step_input, "")
                    imgui.SetKeyboardFocusHere(-1)
                 end
            end
            imgui.TextDisabled(u8"(Оставьте пустым для авто-продолжения или напишите уточнение)")
            imgui.Spacing()
            
            if imgui.Button(u8"Пауза (Сохранить прогресс)", imgui.ImVec2(-1, 30)) then
                task_state.active[0] = false
                saveTaskProgress() -- СОХРАНЯЕМ ПРОГРЕСС
                if task_state.notifications[0] then sampAddChatMessage("[AI Bot] Задача сохранена и поставлена на паузу.", 0xFFFF00) end
            end
            
            if imgui.Button(u8"Сбросить задачу (Забыть всё)", imgui.ImVec2(-1, 30)) then
                task_state.active[0] = false
                task_state.current_task = ""
                task_state.last_response = ""
                task_state.history = {} -- Очищаем историю
                if task_state.notifications[0] then sampAddChatMessage("[AI Bot] Задача полностью сброшена.", 0xFFFF00) end
            end
        else
            imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1), u8"Нет активных задач.")
        end
        
        imgui.EndTabItem()
    end
end

local function DrawTab_Extra()
    if imgui.BeginTabItem(u8"Доп. настройки") then
        imgui.Spacing()

        -- ============= ВСЁ НИЖЕ ПОКАЗЫВАЕТСЯ ВСЕГДА =============
        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(0.8, 1.0, 0.2, 1.0), toUTF8("Продвинутые настройки"))
        imgui.Separator()

        if imgui.Checkbox(toUTF8("Защита от флуда"), anti_spam) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(игнорировать спамы сообщений)"))

        imgui.SameLine()
        if imgui.Checkbox(toUTF8("Авто-ответы"), auto_response) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(включает автоматическое реакции)"))

        if imgui.Checkbox(toUTF8("Режим отладки"), debug_mode) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(показывает диагностику)"))

        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(1.0, 0.2, 0.8, 1.0), toUTF8("РЕЖИМ РАЗВЛЕЧЕНИЯ"))
        imgui.Separator()

        if imgui.Checkbox(toUTF8("Режим троллинга (сарказм + юмор)"), troll_mode) then
            saveConfig()
            addDebugLog("Режим троллинга " .. (troll_mode[0] and "ВКЛЮЧЕН" or "ВЫКЛЮЧЕН"), "INFO")
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(бот будет остроумным и дерзким)"))

        if troll_mode[0] then
            imgui.TextColored(imgui.ImVec4(1, 0.2, 0.8, 1), toUTF8("Режим троллинга АКТИВЕН"))
            if imgui.SliderInt(toUTF8("Уровень дерзости (0-10)"), sarcasm_level, 0, 10) then
                saveConfig()
            end
            local intensity_text = ""
            if sarcasm_level[0] >= 8 then
                intensity_text = "МАКСИМАЛЬНАЯ ТОКСИЧНОСТЬ! Мат и сарказм!"
            elseif sarcasm_level[0] >= 5 then
                intensity_text = "Средний уровень: сарказм + подколы"
            else
                intensity_text = "Легкая ирония и юмор"
            end
            imgui.TextColored(imgui.ImVec4(1, 0.5, 0, 1), toUTF8(intensity_text))
        end

        imgui.Spacing()
        if imgui.Checkbox(toUTF8("Безлимитные запросы (без ограничений)"), unlimited_mode) then
            saveConfig()
            addDebugLog("Безлимитные запросы " .. (unlimited_mode[0] and "ВКЛЮЧЕНЫ" or "ВЫКЛЮЧЕНЫ"), "INFO")
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(бот всегда будет отвечать)"))
        
        if unlimited_mode[0] then
            imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8("БЕЗЛИМИТНЫЙ РЕЖИМ АКТИВЕН"))
        else
            imgui.TextColored(imgui.ImVec4(1, 0.5, 0, 1), toUTF8("Включите для обхода лимитов API"))
        end

        if imgui.SliderInt(toUTF8("Задержка ответа (сек)"), response_delay, 1, 10) then
            saveConfig()
        end

        if imgui.SliderInt(toUTF8("Длинность ответов"), max_tokens, 50, 500) then
            saveConfig()
        end
        imgui.SameLine()
        imgui.TextDisabled(toUTF8("(макси текста, макс 200)"))

        imgui.Spacing()
        imgui.TextColored(imgui.ImVec4(0.8, 0.2, 1.0, 1.0), toUTF8("Лог и взаимодействие"))
        imgui.Separator()

        if imgui.BeginChild("ChatLog", imgui.ImVec2(0, 100), true) then
            for i, msg in ipairs(chat_log) do
                local r = bit.band(bit.rshift(msg.color, 16), 0xFF) / 255
                local g = bit.band(bit.rshift(msg.color, 8), 0xFF) / 255
                local b = bit.band(msg.color, 0xFF) / 255
                imgui.TextColored(imgui.ImVec4(r, g, b, 1.0), toUTF8(msg.text))
            end
            imgui.EndChild()
        end

        imgui.Text(toUTF8("Проверить сообщение (прямая отправка боту):"))
        if imgui.InputText(toUTF8("##test_message"), input_text, 512, imgui.InputTextFlags.EnterReturnsTrue) then
            -- Если нажали Enter - отправляем
            local message = safe_ffi_string(input_text, "")
            if message ~= "" then
                addDebugLog("Ручной тест: " .. message, "USER")
                if sampAddChatMessage then
                    sampAddChatMessage("[TEST] Отправляю запрос: " .. message, 0xFFFF00)
                end
                
                sendApiRequest(message, "Тестер", function(response, original_message)
                    local is_error = response:find("Ошибка") or response:find("ошибка") or response:find("лимит") or response:find("недоступен")
                    
                    if is_error then
                        if sampAddChatMessage then
                            sampAddChatMessage("[AI Bot ERROR] " .. response, 0xFF0000)
                        end
                        addDebugLog("Ошибка теста: " .. response, "ERROR")
                    else
                        local clean_response = cleanText(response)
                        if clean_response and #clean_response > 0 then
                            safeSampSendChat(clean_response)
                            addDebugLog("Тест успешен: " .. clean_response:sub(1, 50), "SUCCESS")
                        end
                    end
                end)
                
                -- Очищаем поле после отправки
                StrCopy(input_text, "")
            end
        end
        imgui.SameLine()
        if imgui.Button(toUTF8("Отправить")) then
            local message = safe_ffi_string(input_text, "")
            if message ~= "" then
                addDebugLog("Ручной тест (кнопка): " .. message, "USER")
                if sampAddChatMessage then
                    sampAddChatMessage("[TEST] Отправляю запрос: " .. message, 0xFFFF00)
                end
                
                sendApiRequest(message, "Тестер", function(response, original_message)
                    local is_error = response:find("Ошибка") or response:find("ошибка") or response:find("лимит") or response:find("недоступен")
                    
                    if is_error then
                        if sampAddChatMessage then
                            sampAddChatMessage("[AI Bot ERROR] " .. response, 0xFF0000)
                        end
                        addDebugLog("Ошибка теста: " .. response, "ERROR")
                    else
                        local clean_response = cleanText(response)
                        if clean_response and #clean_response > 0 then
                            safeSampSendChat(clean_response)
                            addDebugLog("Тест успешен: " .. clean_response:sub(1, 50), "SUCCESS")
                        end
                    end
                end)
                
                -- Очищаем поле после отправки
                StrCopy(input_text, "")
            end
        end

        imgui.SameLine()
        if imgui.Button(toUTF8("Очистить память ИИ")) then
            clearAIMemory()
        end

        imgui.SameLine()
        if imgui.Button(toUTF8("Открыть МОЗГИ")) then
            memory_window_state[0] = true
            refreshMemoryViewer()
        end
        
        -- ПАМЯТЬ: Показываем статистику памяти
        imgui.SameLine()
        local player_count = 0
        local message_count = 0
        for player, history in pairs(player_memory) do
            player_count = player_count + 1
            message_count = message_count + #history
        end
        imgui.TextColored(imgui.ImVec4(0.5, 1.0, 0.5, 1.0), toUTF8(string.format("Память: %d игроков, %d сообщений", player_count, message_count)))

        imgui.EndTabItem()
    end
end

-- GUI функции
imgui.OnFrame(function() return main_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(750, 650), imgui.Cond.FirstUseEver)

    if imgui.Begin(u8"Arizona RP AI Bot v4.0 - Главное меню", main_window_state, imgui.WindowFlags.NoCollapse) then
        local success, result = safe_pcall(function()
            -- ВКЛАДКИ
            if imgui.BeginTabBar("MainTabs") then
                DrawTab_Settings()
                DrawTab_Prompts()
                DrawTab_Tasks()
                DrawTab_Extra()
                imgui.EndTabBar()
            end

            -- Закрытие на ESC
            if imgui.IsKeyPressed(27) then -- 27 = ESC
                main_window_state[0] = false
            end
        end)
        if not success then addDebugLog("GUI Error: " .. tostring(result), "ERROR") end
    end
    imgui.End()
end)

-- API окно
imgui.OnFrame(function() return api_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(600, 500), imgui.Cond.FirstUseEver)

    if imgui.Begin(toUTF8("Настройки API (выбери провайдера)"), api_window_state, imgui.WindowFlags.NoCollapse) then
        local success, result = safe_pcall(function()
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.2, 1.0), toUTF8("Выберите провайдера AI сервисов"))
            imgui.Separator()
            
            -- Рекомендации по бесплатным провайдерам
            imgui.TextColored(imgui.ImVec4(1.0, 0.8, 0.2, 1.0), toUTF8("БЕСПЛАТНЫЕ ПРОВАЙДЕРЫ:"))
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.2, 1.0), toUTF8("GitHub Models - GPT-4o-mini бесплатно!"))
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.2, 1.0), toUTF8("HuggingFace - стабильно бесплатный"))
            imgui.Text(toUTF8("Ollama - локально, безлимит (нужна установка)"))
            imgui.TextColored(imgui.ImVec4(1.0, 0.4, 0.4, 1.0), toUTF8("Together AI - теперь платный!"))
            imgui.TextColored(imgui.ImVec4(1.0, 0.4, 0.4, 1.0), toUTF8("DeepInfra - теперь платный!"))
            imgui.Separator()

            if imgui.Checkbox(toUTF8("Включить Fallback (аварийные запасные)"), api_fallback_enabled) then
                saveConfig()
            end
            imgui.SameLine()
            imgui.TextDisabled(toUTF8("(если основной не работает)"))

            imgui.Spacing()
            imgui.Separator()

            local api_providers = {"Groq", "GitHub"}
            local provider_names = {"Groq AI", "GitHub Models"}
            local provider_limits = {"(БЕСПЛАТНО - 30 запросов/мин)", "(БЕСПЛАТНО)"}

            for i = 1, #api_providers do
                if current_api[0] == i - 1 then
                    imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8(">>> " .. provider_names[i]))
                    imgui.SameLine()
                    imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8(provider_limits[i]))
                else
                    if imgui.Button(toUTF8(provider_names[i])) then
                        current_api[0] = i - 1
                        selected_model[0] = 0
                        saveConfig()
                    end
                    imgui.SameLine()
                    imgui.Text(toUTF8(provider_limits[i]))
                end
            end

            imgui.Spacing()
            imgui.Separator()

            local current_provider = api_providers[current_api[0] + 1] or "Groq"
            local info = api_info[current_provider] or api_info["Groq"]

            imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.2, 1.0), toUTF8("Описание API"))
            imgui.Text(toUTF8(info.description))
            imgui.Text(toUTF8("Лимит: " .. info.free_limit))
            
            -- ВАЖНАЯ ПОДСКАЗКА для GitHub
            if api_providers[current_api[0] + 1] == "GitHub" then
                imgui.Spacing()
                imgui.TextColored(imgui.ImVec4(1.0, 0.3, 0.3, 1.0), toUTF8("ВАЖНО:"))
                imgui.TextWrapped(toUTF8("GitHub использует Azure OpenAI с строгими фильтрами контента. Если сообщения блокируются (код 400), попробуйте:"))
                imgui.BulletText(toUTF8("1. Использовать другую модель (meta-llama-3.1-405b-instruct)"))
                imgui.BulletText(toUTF8("2. Переключиться на Groq или HuggingFace"))
                imgui.BulletText(toUTF8("3. Скрипт автоматически попробует упрощенный промпт"))
            end

            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.2, 0.8, 1.0, 1.0), toUTF8("Инструкция по получению API ключа"))
            imgui.TextWrapped(toUTF8(info.instruction))

            if imgui.Button(toUTF8("Получить ключ для выбранного провайдера")) then
                openUrl(info.get_key_url)
            end

            imgui.Spacing()
            imgui.Separator()

            imgui.TextColored(imgui.ImVec4(1.0, 0.2, 0.2, 1.0), toUTF8("Ключ API"))
            
            -- Подсказки для разных провайдеров
            local api_providers = {"Groq", "GitHub"}
            local current_provider = api_providers[current_api[0] + 1] or "Groq"
            
            if current_provider == "GitHub" then
                imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.2, 1.0), toUTF8("GitHub: Токен должен начинаться с 'ghp_'"))
                imgui.Text(toUTF8("Включите только разрешение 'repo' при создании!"))
            elseif current_provider == "Groq" then
                imgui.TextColored(imgui.ImVec4(0.2, 1.0, 0.8, 1.0), toUTF8("Groq: Токен начинается с 'gsk_'"))
                imgui.Text(toUTF8("Бесплатный API - console.groq.com"))
            end
            
            if imgui.InputText(toUTF8("##api_key"), api_key, 512, imgui.InputTextFlags.Password) then
                -- КРИТИЧНО: Синхронизируем с нашей строковой переменной
                local new_key = safe_ffi_string(api_key, "")
                if new_key and #new_key > 0 then
                    api_key_string = new_key
                    addDebugLog("API ключ обновлен через GUI", "INFO")
                    addDebugLog("API ключ сохранен длиной: " .. #new_key .. " символов", "SUCCESS")
                    saveConfig()
                end
            end
            
            -- Показываем статус ключа
            local current_key_len = (api_key_string and #api_key_string or 0)
            if current_key_len > 0 then
                imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8("Ключ установлен (" .. current_key_len .. " символов)"))
            else
                imgui.TextColored(imgui.ImVec4(1, 0, 0, 1), toUTF8("Ключ НЕ установлен"))
            end

            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.8, 0.2, 1.0, 1.0), toUTF8("Доступные модели"))
            local models = api_models[current_provider] or api_models["Groq"]
            imgui.Text(toUTF8("Текущая: " .. (models[selected_model[0] + 1] or "не выбрана")))
            imgui.Separator()
            for i, model in ipairs(models) do
                if selected_model[0] == i - 1 then
                    imgui.TextColored(imgui.ImVec4(0, 1, 0, 1), toUTF8(">>> " .. model))
                else
                    if imgui.Button(toUTF8(model .. "##model" .. i)) then
                        selected_model[0] = i - 1
                        saveConfig()
                    end
                end
            end

            imgui.Spacing()
            imgui.Separator()

            if imgui.Button(toUTF8("Тестовый запрос API")) then
                local test_key = api_key_string and api_key_string ~= "" and api_key_string or safe_ffi_string(api_key, "")
                
                -- Проверяем что ключ не пустой ПЕРЕД тестом
                if not test_key or test_key == "" then
                    addDebugLog("Тест API: ключ не установлен", "ERROR")
                    if sampAddChatMessage then
                        sampAddChatMessage("[ERROR] Установите API ключ для теста!", 0xFF0000)
                    end
                    return
                end
                
                addDebugLog("Тестовый запрос к выбранному API", "INFO")
                if sampAddChatMessage then
                    sampAddChatMessage("[TEST] Тестируем API...", 0xFFFF00)
                end
                
                sendApiRequest("Привет", "APITest", function(response, original_message)  -- ИСПРАВЛЕНО: добавлен playerName
                    if not response then
                        addDebugLog("Тест API: получен nil ответ", "ERROR")
                        if sampAddChatMessage then
                            sampAddChatMessage("[TEST] Ошибка - нет ответа от API", 0xFF0000)
                        end
                        return
                    end
                    
                    local is_error = response:find("Ошибка") or response:find("ошибка") or response:find("лимит") or response:find("недоступен")
                    
                    addDebugLog("Тест API: " .. (is_error and "провален" or "успешен"), is_error and "ERROR" or "SUCCESS")
                    if sampAddChatMessage then
                        local color = is_error and 0xFF0000 or 0x00FF00
                        sampAddChatMessage("[TEST] " .. response, color)
                    end
                end)
            end

            imgui.SameLine()
            if imgui.Button(toUTF8("Закрыть")) then
                api_window_state[0] = false
            end

            -- Закрытие на ESC
            if imgui.IsKeyPressed(27) then
                api_window_state[0] = false
            end
        end)
        if not success then addDebugLog("API GUI Error: " .. tostring(result), "ERROR") end
    end
    imgui.End()
end)

-- Окно логов
imgui.OnFrame(function() return log_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(750, 550), imgui.Cond.FirstUseEver)

    if imgui.Begin(toUTF8("Окно логов"), log_window_state, imgui.WindowFlags.NoCollapse) then
        local success, result = safe_pcall(function()
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 1.0, 1.0), toUTF8("Фильтр логов"))

            if imgui.InputText(toUTF8("Фильтр"), log_filter, 128) then end
            imgui.SameLine()

            if imgui.Button(toUTF8("Сбросить")) then
                debug_log = {}
                addDebugLog("Логи сброшены", "INFO")
            end

            imgui.SameLine()
            if imgui.Button(toUTF8("Экспорт в файл")) then
                local export_success, export_result = safe_pcall(function()
                    local file = io.open(getWorkingDirectory() .. "\\moonloader\\logs\\ii_bot_export.log", "w")
                    if file then
                        for i, log in ipairs(debug_log) do
                            file:write(log.text .. "\n")
                        end
                        file:close()
                        addDebugLog("Логи экспортированы в файл", "SUCCESS")
                    end
                end)
                if not export_success then
                    addDebugLog("Ошибка экспорта логов: " .. tostring(export_result), "ERROR")
                end
            end

            imgui.SameLine()
            if imgui.Button(toUTF8("Закрыть")) then
                log_window_state[0] = false
            end

            imgui.Separator()
            imgui.Text(toUTF8("Логи: отображаются до 100 последних записей"))
            imgui.Separator()

            if imgui.BeginChild("LogArea", imgui.ImVec2(0, 0), true) then
                local filter_text = safe_ffi_string(log_filter, "")
                local start_index = math.max(1, #debug_log - 100)

                for i = start_index, #debug_log do
                    local log = debug_log[i]
                    if filter_text == "" or log.text:lower():find(filter_text) then
                        local color = imgui.ImVec4(1, 1, 1, 1)
                        if log.level == "ERROR" then
                            color = imgui.ImVec4(1, 0.3, 0.3, 1)
                        elseif log.level == "SUCCESS" then
                            color = imgui.ImVec4(0.3, 1, 0.3, 1)
                        elseif log.level == "WARNING" then
                            color = imgui.ImVec4(1, 1, 0.3, 1)
                        elseif log.level == "USER" then
                            color = imgui.ImVec4(0.3, 0.8, 1, 1)
                        elseif log.level == "DEBUG" then
                            color = imgui.ImVec4(0.7, 0.7, 0.7, 1)
                        end

                        imgui.TextColored(color, toUTF8(log.text))

                        if imgui.IsItemClicked() then
                            local copy_success, copy_result = safe_pcall(function()
                                imgui.SetClipboardText(log.text)
                            end)

                            if copy_success then
                                addDebugLog("Скопировано в буфер обмена: " .. log.text:sub(1, 50) .. "...", "INFO")
                            end
                        end
                    end
                end

                imgui.EndChild()
            end

            -- Закрытие на ESC
            if imgui.IsKeyPressed(27) then
                log_window_state[0] = false
            end
        end)
        if not success then addDebugLog("Log GUI Error: " .. tostring(result), "ERROR") end
    end
    imgui.End()
end)

-- Окно статистики
imgui.OnFrame(function() return stats_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(500, 400), imgui.Cond.FirstUseEver)

    if imgui.Begin(toUTF8("Статистика API"), stats_window_state, imgui.WindowFlags.NoCollapse) then
        local success, result = safe_pcall(function()
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 1.0, 1.0), toUTF8("Статистика использования API"))
            imgui.Separator()

            local api_providers = {"Groq", "GitHub"}
            for _, provider in ipairs(api_providers) do
                local stats = api_stats[provider]
                if not stats then
                    api_stats[provider] = {requests = 0, successes = 0, errors = 0}
                    stats = api_stats[provider]
                end
                imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), toUTF8(provider .. ":"))
                imgui.Text(toUTF8("  Запросов: " .. stats.requests))
                imgui.Text(toUTF8("  Успешных: " .. stats.successes))
                imgui.Text(toUTF8("  Ошибок: " .. stats.errors))
                if stats.requests > 0 then
                    local success_rate = math.floor((stats.successes / stats.requests) * 100)
                    imgui.Text(toUTF8("  Успешность: " .. success_rate .. "%"))
                end
                imgui.Spacing()
            end

            imgui.Separator()
            if imgui.Button(toUTF8("Очистить статистику")) then
                for _, provider in ipairs(api_providers) do
                    api_stats[provider].requests = 0
                    api_stats[provider].successes = 0
                    api_stats[provider].errors = 0
                end
                addDebugLog("Статистика сброшена", "INFO")
            end

            imgui.SameLine()
            if imgui.Button(toUTF8("Закрыть")) then
                stats_window_state[0] = false
            end

            -- Закрытие на ESC
            if imgui.IsKeyPressed(27) then
                stats_window_state[0] = false
            end
        end)
        if not success then addDebugLog("Stats GUI Error: " .. tostring(result), "ERROR") end
    end
    imgui.End()
end)

-- ============================================================================
-- НОВОЕ ОКНО: ПРОСМОТР ПАМЯТИ (МОЗГИ)
-- ============================================================================
imgui.OnFrame(function() return memory_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(600, 350), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(800, 600), imgui.Cond.FirstUseEver)
    
    if imgui.Begin(toUTF8("МОЗГИ ИИ - Просмотр памяти"), memory_window_state, imgui.WindowFlags.NoCollapse) then
        local success, result = safe_pcall(function()
            -- Левая колонка: Список игроков
            imgui.BeginChild("PlayerList", imgui.ImVec2(250, 0), true)
            imgui.TextColored(imgui.ImVec4(0.2, 1.0, 1.0, 1.0), toUTF8("Игроки в памяти (" .. #memory_player_names .. ")"))
            imgui.InputText(toUTF8("Поиск"), memory_search, 128)
            imgui.Separator()
            
            local filter = safe_ffi_string(memory_search, ""):lower()
            
            for i, name in ipairs(memory_player_names) do
                if filter == "" or name:lower():find(filter, 1, true) then
                    if imgui.Selectable(toUTF8(name), selected_memory_player[0] == i) then
                        selected_memory_player[0] = i
                    end
                end
            end
            imgui.EndChild()
            
            imgui.SameLine()
            
            -- Правая колонка: История диалога
            imgui.BeginGroup()
            imgui.BeginChild("ChatHistory", imgui.ImVec2(0, -40), true)
            
            if selected_memory_player[0] > 0 and memory_player_names[selected_memory_player[0]] then
                local name = memory_player_names[selected_memory_player[0]]
                local history = player_memory[name]
                
                if history then
                    imgui.TextColored(imgui.ImVec4(1, 1, 0, 1), toUTF8("История общения с: " .. name))
                    imgui.Separator()
                    
                    for _, msg in ipairs(history) do
                        local time_str = msg.timestamp and os.date("%H:%M:%S", msg.timestamp) or "??"
                        if msg.role == "user" then
                            imgui.TextColored(imgui.ImVec4(0.3, 0.7, 1.0, 1.0), toUTF8("[" .. time_str .. "] " .. name .. ":"))
                            imgui.TextWrapped(toUTF8(msg.content))
                        elseif msg.role == "assistant" then
                            imgui.TextColored(imgui.ImVec4(0.0, 1.0, 0.3, 1.0), toUTF8("[" .. time_str .. "] Бот:"))
                            imgui.TextWrapped(toUTF8(msg.content))
                        end
                        imgui.Spacing()
                        imgui.Separator()
                    end
                else
                    imgui.Text(toUTF8("Нет данных для этого игрока."))
                end
            else
                imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1.0), toUTF8("Выберите игрока слева, чтобы увидеть,"))
                imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1.0), toUTF8("что бот помнит о нем."))
            end
            
            imgui.EndChild()
            
            -- Кнопки действий
            if selected_memory_player[0] > 0 then
                if imgui.Button(toUTF8("Забыть этого игрока")) then
                    local name = memory_player_names[selected_memory_player[0]]
                    player_memory[name] = nil
                    saveMemory()
                    refreshMemoryViewer()
                    selected_memory_player[0] = 0
                end
                imgui.SameLine()
            end
            
            if imgui.Button(toUTF8("Обновить список")) then
                refreshMemoryViewer()
            end
            
            imgui.SameLine()
            if imgui.Button(toUTF8("Закрыть")) then
                memory_window_state[0] = false
            end
            
            imgui.EndGroup()
            
        end)
        if not success then addDebugLog("Memory GUI Error: " .. tostring(result), "ERROR") end
    end
    imgui.End()
end)

-- ============================================================================
-- НОВОЕ ОКНО: ЧАТ С ИИ (БЕЗ ОТПРАВКИ В ИГРОВОЙ ЧАТ)
-- ============================================================================
-- НОВОЕ: Флаг для фокуса на поле ввода при нажатии T
local chat_input_focus_requested = false

imgui.OnFrame(function() return chat_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(600, 500), imgui.Cond.FirstUseEver)

    -- НОВОЕ: Обработка клавиши T для фокуса на поле ввода (блокируем игровой чат)
    if chat_window_state[0] and imgui.IsKeyPressed(0x54) then -- 0x54 = T
        chat_input_focus_requested = true
        -- Блокируем открытие игрового чата
        consumeEvent = true
    end

    if imgui.Begin(u8"ЧАТ С ИИ - Прямое общение", chat_window_state, imgui.WindowFlags.NoCollapse) then
        local success, result = safe_pcall(function()
            -- Заголовок
            imgui.TextColored(imgui.ImVec4(0.0, 1.0, 0.5, 1.0), u8"Общайтесь с ИИ без отправки в игровой чат!")
            imgui.Separator()
            
            -- Проверка API ключа
            local current_key = api_key_string and api_key_string ~= "" and api_key_string or safe_ffi_string(api_key, "")
            if not current_key or current_key == "" then
                imgui.TextColored(imgui.ImVec4(1.0, 0.2, 0.2, 1.0), u8"ВНИМАНИЕ: API ключ не установлен!")
                imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), u8"Используйте команду: /setkey [ваш_ключ]")
                imgui.Separator()
            end
            
            -- История чата (скроллируемая область)
            imgui.BeginChild("##chat_history", imgui.ImVec2(0, -70), true)
            
            -- Приветственное сообщение если история пуста
            if #ai_chat_history == 0 then
                imgui.TextColored(imgui.ImVec4(0.5, 0.5, 0.5, 1.0), u8"Начните разговор с ИИ! Введите сообщение ниже...")
                imgui.Spacing()
                imgui.TextColored(imgui.ImVec4(0.7, 0.7, 0.7, 1.0), u8"Пример: Привет, как дела?")
            end
            
            for i, msg in ipairs(ai_chat_history) do
                -- Кнопка копирования сообщения
                if imgui.Button(u8"C##" .. i) then
                    imgui.SetClipboardText(u8(msg.text))
                end
                if imgui.IsItemHovered() then
                    imgui.SetTooltip(u8"Копировать текст")
                end
                imgui.SameLine()

                if msg.type == "user" then
                    -- Сообщение пользователя (синий цвет)
                    imgui.TextColored(imgui.ImVec4(0.3, 0.7, 1.0, 1.0), u8"[ВЫ]: ")
                    imgui.SameLine()
                    imgui.TextWrapped(u8(msg.text))
                elseif msg.type == "ai" then
                    -- Ответ ИИ (зеленый цвет)
                    imgui.TextColored(imgui.ImVec4(0.0, 1.0, 0.3, 1.0), u8"[ИИ]: ")
                    imgui.SameLine()
                    imgui.TextWrapped(u8(msg.text))
                elseif msg.type == "error" then
                    -- Ошибка (красный цвет)
                    imgui.TextColored(imgui.ImVec4(1.0, 0.2, 0.2, 1.0), u8"[ОШИБКА]: ")
                    imgui.SameLine()
                    imgui.TextWrapped(u8(msg.text))
                elseif msg.type == "system" then
                    -- Системное сообщение (желтый цвет)
                    imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), u8"[СИСТЕМА]: ")
                    imgui.SameLine()
                    imgui.TextWrapped(u8(msg.text))
                end
                imgui.Spacing()
            end
            
            -- Автопрокрутка вниз при новых сообщениях
            if imgui.GetScrollY() >= imgui.GetScrollMaxY() - 10 then
                imgui.SetScrollHereY(1.0)
            end
            
            imgui.EndChild()
            
            imgui.Separator()
            
            if imgui.Checkbox(u8"Использовать персону (промпт)", ai_chat_use_persona) then
                saveConfig()
            end
            
            -- НОВОЕ: Устанавливаем фокус на поле ввода при нажатии T
            if chat_input_focus_requested then
                imgui.SetKeyboardFocusHere()
                chat_input_focus_requested = false
            end
            
            -- Поле ввода и кнопки
            imgui.PushItemWidth(-120)
            if imgui.InputText(u8"##ai_chat_input", ai_chat_input, 512, imgui.InputTextFlags.EnterReturnsTrue) then
                -- Отправка по Enter
                local message_raw = safe_ffi_string(ai_chat_input)
                local message = u8:decode(message_raw)
                
                print("[CHAT DEBUG] Enter нажат, raw: [" .. tostring(message_raw) .. "], decoded: [" .. tostring(message) .. "], длина: " .. #message)
                
                -- Проверяем API ключ
                local current_key = api_key_string and api_key_string ~= "" and api_key_string or safe_ffi_string(api_key, "")
                
                if not current_key or current_key == "" then
                    table.insert(ai_chat_history, {type = "error", text = "ОШИБКА: Установите API ключ через /setkey [ключ]"})
                    print("[CHAT ERROR] API ключ не установлен!")
                elseif message == "" then
                    table.insert(ai_chat_history, {type = "system", text = "Введите сообщение для отправки"})
                    print("[CHAT ERROR] Пустое сообщение!")
                elseif ai_chat_waiting then
                    table.insert(ai_chat_history, {type = "system", text = "Подождите... (или нажмите 'Сброс')"})
                else
                    -- ВСЕ ПРОВЕРКИ ПРОЙДЕНЫ
                    addDebugLog("[CHAT] Отправка через Enter: " .. message, "INFO")
                    
                    table.insert(ai_chat_history, {type = "user", text = message})
                    if #ai_chat_history > MAX_AI_CHAT_MESSAGES then
                        table.remove(ai_chat_history, 1)
                    end
                    
                    ai_chat_waiting = true
                    ai_chat_request_start_time = os.clock()
                    addDebugLog("Чат с ИИ: отправка - " .. message, "INFO")
                    
                    -- Очищаем поле ввода СРАЗУ
                    safe_pcall(function()
                        StrCopy(ai_chat_input, "")
                    end)
                    
                    -- Отправляем запрос
                    safe_create_thread(function()
                        local p_name = ai_chat_use_persona[0] and "ChatWindow" or "ChatWindow_Raw"
                        sendApiRequest(message, p_name, function(response, original_message)
                            ai_chat_waiting = false
                            
                            -- БЕЗОПАСНАЯ ОБРАБОТКА ОТВЕТА
                            if not response or response == "" then
                                addDebugLog("[CHAT] Пустой ответ от API", "ERROR")
                                table.insert(ai_chat_history, {type = "error", text = "Ошибка: нет ответа от API"})
                                return
                            end
                            
                            addDebugLog("[CHAT] Получен ответ от ИИ (длина: " .. #response .. ")", "SUCCESS")
                            
                            -- Ограничение длины ответа для безопасности
                            if #response > 1000 then
                                response = response:sub(1, 1000) .. "..."
                                addDebugLog("[CHAT] Ответ обрезан (слишком длинный)", "WARN")
                            end
                            
                            local clean_response = cleanText(response)
                            if not clean_response or clean_response == "" then
                                addDebugLog("[CHAT] Ошибка очистки текста", "ERROR")
                                table.insert(ai_chat_history, {type = "error", text = "Ошибка обработки ответа"})
                                return
                            end
                            
                            addDebugLog("[CHAT] Очищенный ответ: " .. clean_response:sub(1, 100), "INFO")
                            
                            local is_error = clean_response:find("Ошибка") or clean_response:find("ошибка") or 
                                           clean_response:find("лимит") or clean_response:find("недоступен")
                            
                            if is_error then
                                table.insert(ai_chat_history, {type = "error", text = clean_response})
                            else
                                table.insert(ai_chat_history, {type = "ai", text = clean_response})
                            end
                            
                            if #ai_chat_history > MAX_AI_CHAT_MESSAGES then
                                table.remove(ai_chat_history, 1)
                            end
                            
                            addDebugLog("Чат с ИИ: получен ответ", "SUCCESS")
                        end)
                    end)
                end  -- закрывает else
            end  -- закрывает if imgui.InputText
            imgui.PopItemWidth()
            
            imgui.SameLine()
            if imgui.Button(u8"Отправить", imgui.ImVec2(110, 0)) then
                local message_raw = safe_ffi_string(ai_chat_input)
                local message = u8:decode(message_raw)
                
                -- ОТЛАДКА: Всегда показываем что кнопка нажата
                print("[CHAT DEBUG] Кнопка нажата, raw: [" .. tostring(message_raw) .. "], decoded: [" .. tostring(message) .. "], длина: " .. #message)
                
                -- Проверяем API ключ
                local current_key = api_key_string and api_key_string ~= "" and api_key_string or safe_ffi_string(api_key, "")
                
                if not current_key or current_key == "" then
                    -- Нет API ключа
                    table.insert(ai_chat_history, {type = "error", text = "ОШИБКА: Установите API ключ через /setkey [ключ]"})
                    print("[CHAT ERROR] API ключ не установлен!")
                    return
                end
                
                if message == "" then
                    -- Пустое сообщение
                    table.insert(ai_chat_history, {type = "system", text = "Введите сообщение для отправки"})
                    print("[CHAT ERROR] Пустое сообщение!")
                    return
                end
                
                if ai_chat_waiting then
                    -- Уже ждем ответ
                    table.insert(ai_chat_history, {type = "system", text = "Подождите... (или нажмите 'Сброс')"})
                    return
                end
                
                -- ВСЕ ПРОВЕРКИ ПРОЙДЕНЫ - ОТПРАВЛЯЕМ
                addDebugLog("[CHAT] Отправка сообщения: " .. message, "INFO")
                
                -- Добавляем сообщение пользователя в историю
                table.insert(ai_chat_history, {type = "user", text = message})
                if #ai_chat_history > MAX_AI_CHAT_MESSAGES then
                    table.remove(ai_chat_history, 1)
                end
                
                -- Отмечаем что ждем ответ
                ai_chat_waiting = true
                ai_chat_request_start_time = os.clock()
                addDebugLog("Чат с ИИ: отправка - " .. message, "INFO")
                
                -- Очищаем поле ввода СРАЗУ
                safe_pcall(function()
                    StrCopy(ai_chat_input, "")
                end)
                
                -- Отправляем запрос к ИИ (БЕЗ sampSendChat!)
                safe_create_thread(function()
                    local p_name = ai_chat_use_persona[0] and "ChatWindow" or "ChatWindow_Raw"
                    sendApiRequest(message, p_name, function(response, original_message)
                        ai_chat_waiting = false
                        
                        -- БЕЗОПАСНАЯ ОБРАБОТКА ОТВЕТА
                        if not response or response == "" then
                            addDebugLog("[CHAT] Пустой ответ от API", "ERROR")
                            table.insert(ai_chat_history, {type = "error", text = "Ошибка: нет ответа от API"})
                            return
                        end
                        
                        addDebugLog("[CHAT] Получен ответ от ИИ (длина: " .. #response .. ")", "SUCCESS")
                        
                        -- Ограничение длины ответа для безопасности
                        if #response > 1000 then
                            response = response:sub(1, 1000) .. "..."
                            addDebugLog("[CHAT] Ответ обрезан (слишком длинный)", "WARN")
                        end
                        
                        local clean_response = cleanText(response)
                        if not clean_response or clean_response == "" then
                            addDebugLog("[CHAT] Ошибка очистки текста", "ERROR")
                            table.insert(ai_chat_history, {type = "error", text = "Ошибка обработки ответа"})
                            return
                        end
                        
                        addDebugLog("[CHAT] Очищенный ответ: " .. clean_response:sub(1, 100), "INFO")
                        
                        -- Проверяем на ошибку
                        local is_error = clean_response:find("Ошибка") or clean_response:find("ошибка") or 
                                       clean_response:find("лимит") or clean_response:find("недоступен")
                        
                        if is_error then
                            table.insert(ai_chat_history, {type = "error", text = clean_response})
                        else
                            table.insert(ai_chat_history, {type = "ai", text = clean_response})
                        end
                        
                        -- Ограничиваем историю
                        if #ai_chat_history > MAX_AI_CHAT_MESSAGES then
                            table.remove(ai_chat_history, 1)
                        end
                        
                        addDebugLog("Чат с ИИ: получен ответ", "SUCCESS")
                    end)
                end)
            end  -- закрывает if imgui.Button
            
            -- Статус ожидания
            if ai_chat_waiting then
                imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), u8"Ожидание ответа ИИ...")
                
                imgui.SameLine()
                if imgui.SmallButton(u8"Сброс") then
                    ai_chat_waiting = false
                end
                
                if os.clock() - ai_chat_request_start_time > 30 then
                    ai_chat_waiting = false
                    table.insert(ai_chat_history, {type = "error", text = "Таймаут (автосброс)"})
                end
            end
            
            imgui.Spacing()
            if imgui.Button(u8"Очистить историю", imgui.ImVec2(150, 0)) then
                ai_chat_history = {}
                addDebugLog("История чата с ИИ очищена", "INFO")
            end
            
            imgui.SameLine()
            if imgui.Button(u8"Копировать всё", imgui.ImVec2(120, 0)) then
                local full_log = ""
                for _, msg in ipairs(ai_chat_history) do
                    local role = (msg.type == "user" and "User" or (msg.type == "ai" and "AI" or "System"))
                    full_log = full_log .. "[" .. role .. "]: " .. msg.text .. "\n"
                end
                imgui.SetClipboardText(u8(full_log))
            end
            
            imgui.SameLine()
            if imgui.Button(u8"Закрыть", imgui.ImVec2(100, 0)) then
                chat_window_state[0] = false
            end

            -- Закрытие на ESC
            if imgui.IsKeyPressed(27) then
                chat_window_state[0] = false
            end
        end)
        if not success then addDebugLog("Chat GUI Error: " .. tostring(result), "ERROR") end
    end
    imgui.End()
end)

-- ============================================================================
-- НОВОЕ ОКНО: ПОДТВЕРЖДЕНИЕ ОТВЕТА
-- ============================================================================
imgui.OnFrame(function() return confirmation_window_state[0] end, function()
    imgui.SetNextWindowPos(imgui.ImVec2(960, 540), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
    imgui.SetNextWindowSize(imgui.ImVec2(500, 300), imgui.Cond.FirstUseEver)
    
    if imgui.Begin(u8"Подтверждение ответа ИИ", confirmation_window_state, imgui.WindowFlags.NoCollapse + imgui.WindowFlags.AlwaysAutoResize) then
        imgui.TextColored(imgui.ImVec4(0.0, 1.0, 1.0, 1.0), u8"Бот предлагает ответ:")
        imgui.Separator()
        
        -- Отображаем текст ответа
        if pending_response then
            imgui.TextWrapped(u8(cleanText(pending_response)))
        end
        
        imgui.Spacing()
        imgui.Separator()
        
        -- Таймер
        local time_left = math.max(0, math.floor(confirmation_timeout - os.clock()))
        imgui.TextColored(imgui.ImVec4(1.0, 1.0, 0.0, 1.0), u8"Авто-отмена через: " .. time_left .. " сек")
        
        imgui.Spacing()
        
        local input_blocked = os.clock() < confirmation_input_block_time
        if input_blocked and imgui.BeginDisabled then imgui.BeginDisabled() end
        
        -- Кнопки
        if imgui.Button(u8"Отправить", imgui.ImVec2(120, 40)) or (not input_blocked and imgui.IsWindowFocused() and imgui.IsKeyPressed(vk.VK_RETURN)) then
            confirmResponse()
        end
        imgui.SameLine()
        
        if imgui.Button(u8"Новый ответ", imgui.ImVec2(120, 40)) then
            regenerateResponse()
        end
        imgui.SameLine()
        
        if imgui.Button(u8"Отменить", imgui.ImVec2(120, 40)) then
            cancelResponse()
        end
        
        if input_blocked and imgui.EndDisabled then imgui.EndDisabled() end
    end
    imgui.End()
end)

-- СОХРАНЕНИЕ ПРИ ВЫХОДЕ (чтобы настройки и память точно сохранились)
function onScriptTerminate(script, quitGame)
    if script == thisScript() then
        saveConfig()
        saveMemory()
        collectgarbage()
    end
end

-- Создание директорий и БЫСТРЫЙ старт
function main()
    -- Ждем загрузки SAMP
    waitForSamp()

    -- Очищаем лог при старте игры
    debug_log = {}
    
    -- Создаем директории
    local dirs = {getWorkingDirectory() .. "\\moonloader\\logs", getWorkingDirectory() .. "\\moonloader\\config"}
    for _, dir in ipairs(dirs) do
        pcall(function()
            local handle = io.open(dir, "r")
            if not handle then
                os.execute('mkdir "' .. dir .. '"')
            else
                handle:close()
            end
        end)
    end

    -- ОЧИЩАЕМ СТАРЫЕ ЛОГИ И ПРИНУДИТЕЛЬНО СОЗДАЕМ НОВЫЕ
    debug_log = {} -- Очистить логи в памяти
    pcall(function()
        local log_file = io.open(getWorkingDirectory() .. "\\moonloader\\logs\\ii_bot.log", "w")
        if log_file then
            log_file:write("=== NEW SESSION " .. os.date("%Y-%m-%d %H:%M:%S") .. " ===\n")
            log_file:close()
            print("[INIT] Logs cleared")
        end
    end)

    -- ПАМЯТЬ: Загружаем сохраненную память игроков
    loadMemory()

    print("[INIT] Starting initialization")

    loadConfig()
    loadTaskProgress() -- Загружаем сохраненную задачу
    print("[INIT] Config loaded")
    
    -- Загружаем кастомные промпты пользователя
    loadCustomPrompts()
    print("[INIT] Custom prompts loaded: " .. #custom_prompts_list)
    
    -- Загружаем пресеты задач
    loadTaskPresets()
    
    -- Синхронизируем GUI поле с загруженным ключом
    if api_key_string and api_key_string ~= "" then
        pcall(function()
            StrCopy(api_key, api_key_string)
        end)
        print("[INIT] GUI synced with key: " .. api_key_string:sub(1, 15) .. "...")
    end

    -- Проверяем текущий API ключ
    local current_key = api_key_string and api_key_string ~= "" and api_key_string or safe_ffi_string(api_key, "")
    print("[INIT] Current API key: " .. (current_key ~= "" and current_key:sub(1, 10) .. "..." or "EMPTY"))

    -- Регистрируем команды
    sampRegisterChatCommand("ii", cmd_ii)
    sampRegisterChatCommand("setkey", cmd_setkey)
    print("[INIT] Commands registered")

    addDebugLog("Команды зарегистрированы", "SUCCESS")
    addDebugLog("Arizona RP AI Bot v4.0 Ultra запущен!", "SUCCESS")
    print("[SUCCESS] Arizona RP AI Bot v4.0 Ultra fully initialized!")
    
    -- Сообщаем о готовности
    sampAddChatMessage("[AI Bot] v4.0 ULTRA загружен", 0x00FF00)
    sampAddChatMessage("[AI Bot] Команды: /ii - главное окно", 0xFFFFFF)
    sampAddChatMessage("[AI Bot] /ii chat - открыть чат с ИИ", 0x00FFFF)
    sampAddChatMessage("[AI Bot] /ii brain - открыть память (мозги)", 0x00FFFF)
    sampAddChatMessage("[AI Bot] /ii [ID] - отвечать только этому игроку", 0x00FFFF)
    sampAddChatMessage("[AI Bot] /setkey [ключ] - установить API ключ", 0xFFFF00)
    sampAddChatMessage("[AI Bot] Crash protection active (v4.2.2)", 0x00FF00)

    -- ГЛАВНЫЙ ЦИКЛ (упрощенный, без лишних pcall)
    while true do
        wait(0)
        
        -- Глобальный Enter для задач (когда окно закрыто)
        if task_state.active[0] and not main_window_state[0] and not confirmation_window_state[0] and not sampIsChatInputActive() and not sampIsDialogActive() and not isSampfuncsConsoleActive() then
            if wasKeyPressed(vk.VK_RETURN) then
                 local next_step = safe_ffi_string(task_state.next_step_input, "")
                 local prompt = ""
                 
                 local context_add = ""
                 if task_state.last_response ~= "" then
                    context_add = " Твоя последняя фраза была: \"" .. task_state.last_response .. "\". "
                 end
                 
                 if next_step ~= "" then
                     prompt = "Контекст задачи: " .. task_state.current_task .. "." .. context_add .. "Твое следующее действие: " .. fromUTF8(next_step) .. ". Выполни это. Не задавай вопросов."
                 else
                     prompt = "Продолжай выполнение текущей задачи (" .. task_state.current_task .. ")." .. context_add .. " НЕ ПОВТОРЯЙСЯ. НЕ НАЧИНАЙ ЗАНОВО. Пиши СЛЕДУЮЩУЮ часть текста/истории. ГОВОРИ УТВЕРДИТЕЛЬНО."
                 end
                 
                 safe_create_thread(function()
                     sendApiRequest(prompt, "TaskTrigger", function(response, original_message)
                         local clean_response = cleanText(response)
                         if clean_response and #clean_response > 0 then
                            showConfirmation(clean_response, original_message, "TaskTrigger")
                         end
                    end)
                 end)
                 
                 StrCopy(task_state.next_step_input, "")
                 wait(300) -- Задержка от двойных нажатий
            end
        end
        
        cycle_count = cycle_count + 1
    end
end