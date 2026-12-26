package.path = "./?.lua;./?/init.lua;" .. package.path

local shown
local deferred_next_tick, next_tick_callbacks = false, {}
local Menu = {}
function Menu:new(options) return options end

local UIManager = {
    show = function(_, widget) shown = widget end,
    nextTick = function(_, callback)
        if deferred_next_tick then
            next_tick_callbacks[#next_tick_callbacks + 1] = callback
        else
            callback()
        end
    end,
}

local WidgetContainer = {}
function WidgetContainer:extend(definition)
    return setmetatable(definition, { __index = self })
end

local Library = {}
function Library.find(library, book_id)
    for _, book in ipairs(library.books or {}) do
        if book.id == book_id then return book end
    end
end

local stubs = {
    ["ui/widget/confirmbox"] = {},
    datastorage = {},
    device = {},
    dispatcher = {},
    docsettings = {},
    ["ui/event"] = {},
    ["apps/filemanager/filemanager"] = {},
    ["ui/widget/infomessage"] = {},
    ["ui/widget/inputdialog"] = {},
    logger = {},
    luasettings = {},
    ["ui/widget/menu"] = Menu,
    ["ui/network/manager"] = {},
    ["ui/widget/pathchooser"] = {},
    ["ui/trapper"] = {},
    ["ui/uimanager"] = UIManager,
    ["ui/widget/container/widgetcontainer"] = WidgetContainer,
    gettext = function(text) return text end,
    ["fanqielite.export"] = {},
    ["fanqielite.import"] = {},
    ["fanqielite.library"] = Library,
    ["fanqielite.networktask"] = {},
    ["fanqielite.parser"] = {},
    ["fanqielite.persistence"] = {},
    ["fanqielite.search"] = {},
    ["fanqielite.storage"] = {},
}

for name, module in pairs(stubs) do
    package.preload[name] = function() return module end
end

local FanqieLite = assert(loadfile("main.lua"))()
local book_id = "7134567890123456789"
local other_book_id = "7234567890123456789"
local opened_id, opened_index
local save_calls = 0
local book = {
    id = book_id,
    title = "详情页测试书",
    author = "测试作者",
    chapters = {
        { id = "7134567890123456701", title = "第一章" },
        { id = "7134567890123456702", title = "第二章" },
        { id = "7134567890123456703", title = "第三章" },
    },
    current_index = 2,
    directory_updated_at = 100,
}
local plugin = setmetatable({
    library = { version = 1, books = { book } },
    active_book_id = other_book_id,
    storage = { cached_count = function() return 1 end },
    save_state = function()
        save_calls = save_calls + 1
        return true
    end,
    open_chapter = function(_, id, index) opened_id, opened_index = id, index end,
}, { __index = FanqieLite })

plugin:show_book(book_id)
assert(shown and shown.title == "详情页测试书" and shown.subtitle == "测试作者", "book details did not open")
assert(save_calls == 0, "merely viewing book details rewrote persistent settings")
assert(plugin.active_book_id == other_book_id,
    "merely viewing book details changed the persisted legacy active book")
assert(shown.item_table[1].text == "开始阅读（第 2 章）",
    "unread book details do not lead with the start-reading action")
assert(shown.item_table[2].text:find("本地状态：目录 3 章", 1, true),
    "local status did not immediately follow the primary action")
assert(shown.item_table[3].text == "章节目录", "chapter actions changed order")
assert(shown.item_table[4].text == "查找章节（不联网）",
    "book details did not place chapter search beside the catalog")
assert(shown.item_table[5].text == "上一章（第 1 章）"
        and shown.item_table[6].text == "下一章（第 3 章）",
    "middle chapter did not expose both valid adjacent actions")
book.current_index = 3
shown.item_table[5].callback()
assert(opened_id == book_id and opened_index == 1,
    "book previous action did not retain its rendered target chapter")
book.current_index = 1
shown.item_table[6].callback()
assert(opened_id == book_id and opened_index == 3,
    "book next action did not retain its rendered target chapter")
book.current_index = 2
shown.item_table[1].callback()
assert(opened_id == book_id and opened_index == 2,
    "book primary action did not open the current chapter")

local cache_count_tostring_calls = 0
local original_cached_count = plugin.storage.cached_count
plugin.storage.cached_count = function()
    error(setmetatable({}, { __tostring = function()
        cache_count_tostring_calls = cache_count_tostring_calls + 1
        return "CACHE_COUNT_SECRET_CANARY"
    end }))
end
local cache_count_contained = pcall(plugin.show_book, plugin, book_id)
assert(cache_count_contained, "unexpected cache count exception escaped book details")
assert(shown.item_table[2].text:find("缓存状态不可读", 1, true),
    "cache count exception did not degrade to an unknown local status")
assert(cache_count_tostring_calls == 0,
    "cache count exception invoked its unsafe __tostring method")
plugin.storage.cached_count = original_cached_count

book.last_opened_at = 100
plugin:show_book(book_id)
assert(shown.item_table[1].text == "继续阅读（第 2 章）",
    "started book details do not lead with the continue-reading action")
book.last_opened_at = 0

book.imported_progress = { chapter_id = book.chapters[2].id, position = 0.5 }
plugin:show_book(book_id)
assert(shown.item_table[1].text == "继续阅读（第 2 章）",
    "imported reading progress was presented as a fresh start")
book.imported_progress = nil

local function find_item(text)
    for _, item in ipairs(shown.item_table or {}) do
        if item.text == text then return item end
    end
end

local function has_item(text)
    return find_item(text) ~= nil
end

local function has_item_prefix(prefix)
    for _, item in ipairs(shown.item_table or {}) do
        if item.text:sub(1, #prefix) == prefix then return true end
    end
    return false
end

local returned_to_shelf = false
plugin.show_home = function() returned_to_shelf = true end
local return_item = assert(find_item("返回我的本地书架"),
    "book details did not provide a visible return to the bookshelf")
return_item.callback()
assert(returned_to_shelf, "book details return action did not open the bookshelf")
plugin.show_home = FanqieLite.show_home

local refresh_item = assert(find_item("刷新书籍信息与目录"),
    "book details did not expose the directory refresh action")
local refreshed_id, reopened_id
plugin.with_network = function(_, callback) callback() end
plugin.refresh_book = function(_, id)
    refreshed_id = id
    return { id = id, current_index = 2 }
end
plugin.show_book = function(_, id) reopened_id = id end
refresh_item.callback()
assert(refreshed_id == book_id, "refresh action targeted the wrong book")
assert(reopened_id == book_id, "successful refresh left stale book details visible")
plugin.show_book = FanqieLite.show_book

book.current_index = 1
plugin:show_book(book_id)
assert(not has_item_prefix("上一章"), "first chapter exposed an unavailable previous action")
assert(has_item("下一章（第 2 章）"), "first chapter hid the available next action")

book.current_index = 3
plugin:show_book(book_id)
assert(has_item("上一章（第 2 章）"), "last chapter hid the available previous action")
assert(not has_item_prefix("下一章"), "last chapter exposed an unavailable next action")

book.chapters = {}
book.current_index = 1
plugin:show_book(book_id)
assert(shown.item_table[1].text == "联网获取目录并开始阅读",
    "book without a directory does not lead with the safe network action")
assert(shown.item_table[2].text:find("尚未获取目录", 1, true),
    "pending-directory status did not follow the primary action")
assert(shown.item_table[3].text == "联网更新封面")
assert(shown.item_table[4].text:find("清理章节缓存", 1, true),
    "management actions changed order for a pending book")
opened_id, opened_index = nil, nil
deferred_next_tick = true
plugin.with_network = function(self, callback)
    self.network_busy = true
    callback()
    self.network_busy = false
end
plugin.open_chapter = function(self, id, index)
    assert(not self.network_busy, "chapter was opened inside the directory network operation")
    opened_id, opened_index = id, index
end
shown.item_table[1].callback()
assert(refreshed_id == book_id, "pending book refreshed the wrong directory")
assert(opened_id == nil and #next_tick_callbacks == 1,
    "chapter open was not deferred until the directory operation finished")
deferred_next_tick = false
table.remove(next_tick_callbacks, 1)()
assert(opened_id == book_id and opened_index == 2,
    "pending book did not start reading the restored chapter after refresh")

print("book flow tests passed")
