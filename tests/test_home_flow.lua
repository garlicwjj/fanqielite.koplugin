package.path = "./?.lua;./?/init.lua;" .. package.path

local shown
local Menu = {}
function Menu:new(options) return options end
local ConfirmBox = {}
function ConfirmBox:new(options) return options end

local UIManager = {
    show = function(_, widget) shown = widget end,
    nextTick = function(_, callback) callback() end,
}

local WidgetContainer = {}
function WidgetContainer:extend(definition)
    return setmetatable(definition, { __index = self })
end

local parser_result, parser_error
local search_calls = 0
local Parser = {
    book_id = function() return parser_result, parser_error end,
}
local Search = {
    build_url = function(value)
        search_calls = search_calls + 1
        return "https://fanqienovel.com/search", value
    end,
}
local Library = {}
function Library.find(library, book_id)
    for _, book in ipairs(library.books or {}) do
        if book.id == book_id then return book end
    end
end
function Library.sorted(library)
    local books = {}
    for _, book in ipairs(library.books or {}) do books[#books + 1] = book end
    table.sort(books, function(a, b)
        if library.sort == "title" and a.title ~= b.title then return a.title < b.title end
        if a.last_opened_at ~= b.last_opened_at then return a.last_opened_at > b.last_opened_at end
        return a.id < b.id
    end)
    return books
end

local stubs = {
    ["ui/widget/confirmbox"] = ConfirmBox,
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
    ["fanqielite.parser"] = Parser,
    ["fanqielite.persistence"] = {},
    ["fanqielite.search"] = Search,
    ["fanqielite.storage"] = {},
}

for name, module in pairs(stubs) do
    package.preload[name] = function() return module end
end

local FanqieLite = assert(loadfile("main.lua"))()
local info_message
local prompted, imported = false, false
local sort_save_calls = 0
local loaded_book_id, searched_query
local plugin = setmetatable({
    library = { version = 1, sort = "recent", books = {} },
    info = function(_, message) info_message = message end,
    prompt_book = function() prompted = true end,
    choose_import_file = function() imported = true end,
    save_state = function()
        sort_save_calls = sort_save_calls + 1
        return true
    end,
    with_network = function(_, callback) callback() end,
    load_book = function(_, book_id) loaded_book_id = book_id end,
    search_books = function(_, _, query) searched_query = query end,
}, { __index = FanqieLite })

plugin:show_home()
assert(shown and shown.title == "我的本地书架", "home did not open the local bookshelf")
assert(shown.item_table[1].text == "搜索或添加一本书（推荐）",
    "search/add is not the first onboarding entry")
assert(shown.item_table[2].text == "从文件导入书架",
    "file import is not the second onboarding entry")
assert(shown.item_table[3].text == "扫码导入我的番茄书架（实验性）",
    "QR import is not the third onboarding entry")
assert(shown.item_table[1].mandatory=="无需登录")
assert(shown.item_table[4].text=="添加本机文件")
shown.item_table[6].callback()
assert(info_message:find("预载下一章") and info_message:find("官网公开章节"))

shown.item_table[3].callback()
assert(shown.text:find("一次性扫码导入（实验性）", 1, true),
    "QR confirmation did not identify the experimental feature")
assert(shown.text:find("不写入设置、缓存或日志", 1, true),
    "QR confirmation did not explain credential handling")
assert(shown.text:find("不会向账号写入阅读进度", 1, true),
    "QR confirmation did not explain the read-only account boundary")
assert(shown.text:find("导入书架不会解锁正文", 1, true))
assert(shown.text:find("扫码失败、取消或超时不会改变本地书架", 1, true),
    "QR confirmation did not explain local bookshelf safety")
assert(shown.ok_text == "显示二维码", "QR confirmation did not require an explicit start")

plugin:show_home()
shown.item_table[1].callback()
shown.item_table[2].callback()
assert(prompted, "search/add onboarding entry is not wired")
assert(imported, "file-import onboarding entry is not wired")

parser_result, parser_error = nil, "请输入番茄小说官方书籍链接或书籍 ID"
plugin:submit_book_input("https://evil.example/page/7633875868615461950")
assert(info_message == parser_error, "invalid URL did not show the official-link error")
assert(search_calls == 0 and searched_query == nil,
    "invalid URL was incorrectly submitted as a title search")

plugin:submit_book_input("fanqienovel.com/page/7633875868615461950")
assert(info_message == parser_error, "incomplete official URL did not show the link error")
assert(search_calls == 0, "incomplete official URL was incorrectly submitted as a title search")

plugin:submit_book_input(string.rep("9", 65))
assert(info_message == parser_error, "oversized numeric ID did not show the ID error")
assert(search_calls == 0, "oversized numeric ID was incorrectly submitted as a title search")

plugin:submit_book_input("1984")
assert(search_calls == 1 and searched_query == "1984",
    "short numeric book title did not use official search")

plugin:submit_book_input("三体 刘慈欣")
assert(search_calls == 2 and searched_query == "三体 刘慈欣",
    "ordinary title input did not use official search")

parser_result = "7633875868615461950"
plugin:submit_book_input("https://fanqienovel.com/page/7633875868615461950")
assert(loaded_book_id == parser_result, "valid official link did not load the parsed book")

local unread_id = "7134567890123456789"
local recent_id = "7234567890123456789"
local opened_id, opened_index, selected_id
plugin.library = { version = 1, sort = "title", books = {
    {
        id = unread_id, title = "A 未读书", author = "", chapters = {
            { id = "7134567890123456701", title = "第一章" },
        }, current_index = 1, last_opened_at = 0,
    },
    {
        id = recent_id, title = "B 最近阅读", author = "作者乙", chapters = {
            { id = "7234567890123456701", title = "第一章" },
            { id = "7234567890123456702", title = "第二章" },
            { id = "7234567890123456703", title = "第三章" },
        }, current_index = 2, last_opened_at = 900,
    },
} }
plugin.active_book_id = unread_id
plugin.open_chapter = function(_, book_id, index)
    opened_id, opened_index = book_id, index
end
plugin.show_book = function(_, book_id) selected_id = book_id end
plugin:show_home()
assert(shown.item_table[1].bold and shown.item_table[1].text == "继续阅读  B 最近阅读")
assert(shown.item_table[1].mandatory == "第 2 章" and shown.subtitle == "2 本  ·  书名")
shown.item_table[1].callback()
assert(opened_id == recent_id and opened_index == 2)
local home = shown
assert(#home.item_table == 5 and home.item_table[4].text == "A 未读书")
assert(home.item_table[4].mandatory == "未读 · 1 章")
assert(home.item_table[5].mandatory == "2 / 3")
home.item_table[4].callback()
assert(selected_id == unread_id)
home.item_table[2].callback()
assert(shown.item_table[2].text == "从文件导入书架")
assert(shown.item_table[3].text == "扫码导入我的番茄书架（实验性）")
assert(shown.item_table[4].text=="添加本机文件")
shown.item_table[5].callback()
assert(shown.title == "我的本地书架")
home.item_table[3].callback()
assert(shown.item_table[1].text == "查找本地书架（不联网）")
assert(shown.item_table[4].text == "设置与数据")
local sort_item = shown.item_table[2]
local fill = shown.item_table[3]
assert(fill.text == "补齐缺失封面")
local cache, net, old_network = {}, 0, plugin.with_network
plugin.storage = {
    cover_missing = function(_, id) return not cache[id] end,
    write_cover = function(_, id, data, missing)
        assert(missing and data=="valid" and not cache[id])
        cache[id]=true
        return true
    end,
}
plugin.with_network=function(_, cb) net=net+1; cb() end
local cover = require("fanqielite.cover")
local attempts = 0
cover.fetch=function(id)
    attempts=attempts+1
    if attempts==2 then return nil,"stop","cancelled" end
    return "valid"
end
fill.callback()
assert(net==0 and shown.text:find("2 本书") and shown.ok_text=="联网补图")
shown.cancel_callback()
assert(net==0 and shown.title=="我的本地书架")
fill.callback()
shown.ok_callback()
assert(net==1 and cache[unread_id] and not cache[recent_id] and info_message:find("已停止补图"))
fill.callback()
assert(shown.text:find("1 本书"))
shown.ok_callback()
assert(net==2 and attempts==3 and cache[recent_id])
fill.callback()
assert(net==2 and info_message:find("没有缺失") and sort_save_calls==0)
plugin.with_network=old_network
assert(sort_item.mandatory == "书名")
sort_item.callback()
assert(shown.title == "选择书架排序", "sort control did not open a direct choice menu")
assert(#shown.item_table == 4, "sort menu did not expose all three modes and a return action")
assert(shown.item_table[1].text == "最近阅读"
        and shown.item_table[2].text == "书名  [当前]"
        and shown.item_table[3].text == "最近添加",
    "sort menu did not mark the current mode clearly")
assert(shown.item_table[4].text == "返回我的本地书架",
    "sort menu still depends on a hidden back gesture")
shown.item_table[4].callback()
assert(shown.title == "我的本地书架",
    "sort menu return action did not restore the bookshelf")
plugin:show_sort_menu()
shown.item_table[3].callback()
assert(plugin.library.sort == "added", "direct sort choice did not select recent additions")
assert(sort_save_calls == 1, "direct sort choice did not persist exactly once")
assert(shown.title == "我的本地书架", "sort choice did not return to the bookshelf")

plugin.library = { version = 1, sort = "recent", books = {{
    id = unread_id, title = "尚未开始", author = "", chapters = {
        { id = "7134567890123456701", title = "第一章" },
    }, current_index = 1, last_opened_at = 0,
}} }
opened_id, opened_index = nil, nil
plugin:show_home()
assert(shown.item_table[1].text == "开始阅读  尚未开始" and shown.item_table[1].mandatory == "第 1 章",
    "unread book was incorrectly presented as continued reading")
shown.item_table[1].callback()
assert(opened_id == unread_id and opened_index == 1,
    "start-reading action did not open the first current chapter")

local boundary_book = {
    id = recent_id, title = "边界测试书", author = "", chapters = {
        { id = "7234567890123456701", title = "第一章" },
        { id = "7234567890123456702", title = "第二章" },
        { id = "7234567890123456703", title = "第三章" },
    }, current_index = 1, last_opened_at = 900,
}
plugin.library = { version = 1, sort = "recent", books = { boundary_book } }
plugin.current_reader_chapter = function() return boundary_book, boundary_book.current_index end
plugin:show_home()
assert(shown.item_table[2].text == "下一章" and shown.item_table[2].mandatory == "第 2 章",
    "first chapter did not expose its valid next target")
assert(shown.item_table[3].text == "预载下一章" and shown.item_table[4].text == "添加书籍",
    "first chapter exposed an invalid previous action")
shown.item_table[2].callback()
assert(opened_id == recent_id and opened_index == 2,
    "first chapter next action did not capture its target")

boundary_book.current_index = 2
plugin:show_home()
assert(shown.item_table[2].mandatory == "第 3 章" and shown.item_table[3].mandatory == "第 1 章")
shown.item_table[3].callback()
assert(opened_index == 1)
shown.item_table[2].callback()
assert(opened_index == 3)
boundary_book.current_index = 3
shown.item_table[3].callback()
assert(opened_index == 3 and info_message:find("已变化"))
plugin:show_home()
assert(shown.item_table[2].text == "上一章" and shown.item_table[2].mandatory == "第 2 章",
    "last chapter did not expose its valid previous target")
assert(shown.item_table[3].text == "添加书籍",
    "last chapter exposed an invalid next action")
shown.item_table[2].callback()
assert(opened_id == recent_id and opened_index == 2,
    "last chapter previous action did not capture its target")

stubs.device.screen={getHeight=function() return 1448 end,getWidth=function() return 1072 end}
stubs.device.isTouchDevice=function() return true end
package.loaded["fanqielite.covergrid"]={new=function(_,t) return t end}
plugin.continuous={old_home=function() end}
boundary_book.current_index=2
plugin:show_home()
local grid=shown
assert(grid.featured==boundary_book and grid.recent)
grid.add()
assert(shown.title=="添加书籍")
grid.manage()
assert(shown.title=="查找与管理" and shown.item_table[5].text=="返回 KOReader")
grid.list()
assert(shown.item_table[1].text=="返回 Fanqie Lite 书架")
shown.item_table[1].callback()
assert(shown.featured==boundary_book)
opened_index=nil
shown.recent.callback()
assert(not opened_index and #plugin.shelf_pages==0)
plugin.continuous=nil
stubs.device.screen=nil
package.loaded["fanqielite.covergrid"]=nil

plugin.library = { version = 1, sort = "recent", books = {{
    id = unread_id, title = "等待目录", author = "", chapters = {},
    current_index = 1, last_opened_at = 0,
}} }
plugin.current_reader_chapter = nil
selected_id = nil
plugin:show_home()
assert(shown.item_table[1].text == "打开  等待目录" and shown.item_table[1].mandatory == "待获取目录",
    "book without a directory was presented as directly readable")
shown.item_table[1].callback()
assert(selected_id == unread_id, "pending-directory action did not open safe book details")

plugin:show_settings()
assert(shown and shown.title == "设置与数据", "settings menu did not open")
local expected_settings = {
    "从文件导入书架", "导出本地书架", "缓存管理说明",
    "清理全部章节缓存", "可选手势快捷操作", "隐私与使用边界", "完全卸载与安全回退",
    "版本与问题反馈", "返回我的本地书架",
}
for index, expected in ipairs(expected_settings) do
    assert(shown.item_table[index] and shown.item_table[index].text == expected,
        "settings entry order changed at index " .. tostring(index))
end

shown.item_table[5].callback()
assert(info_message:find("不设置手势也能完整使用", 1, true),
    "gesture notice did not preserve the visible-button fallback")
assert(info_message:find("番茄小说：下一章", 1, true)
        and info_message:find("番茄小说：上一章", 1, true)
        and info_message:find("番茄小说：打开本地书架", 1, true),
    "gesture notice did not name the registered reader actions")
assert(info_message:find("工具 → 番茄小说", 1, true)
        and info_message:find("打开书架不会修改章节状态", 1, true),
    "gesture notice did not preserve the visible shelf fallback and state boundary")
assert(info_message:find("当前打开的 Fanqie Lite 章节", 1, true),
    "gesture notice did not explain the safe current-document boundary")

shown.item_table[6].callback()
assert(info_message:find("默认阅读只访问番茄官网公开内容", 1, true),
    "privacy notice did not explain the default public-reading boundary")
assert(info_message:find("实验性扫码导入只用于一次性读取书架", 1, true),
    "privacy notice did not explain the current QR state")
assert(info_message:find("不会保存账号登录", 1, true),
    "privacy notice did not state the credential persistence boundary")

shown.item_table[7].callback()
assert(info_message:find("先导出本地书架", 1, true),
    "uninstall notice did not recommend a recoverable backup")
assert(info_message:find("第 1 项即可停用插件", 1, true),
    "uninstall notice did not distinguish disable from data deletion")
assert(info_message:find("离线章节和对应的 .sdr 阅读位置", 1, true),
    "uninstall notice hid cache and sidecar data loss")
assert(info_message:find("本地书架、目录和阅读进度", 1, true),
    "uninstall notice hid settings data loss")

local returned_to_shelf = false
plugin.show_home = function() returned_to_shelf = true end
shown.item_table[8].callback()
assert(info_message:find(plugin.plugin_version, 1, true))
assert(info_message:find("不要上传二维码", 1, true))
shown.item_table[9].callback()
assert(returned_to_shelf, "settings did not provide a visible return to the bookshelf")

local cache_counts = { [unread_id] = 2, [recent_id] = 3 }
local cleared_ids = {}
plugin.library = { version = 1, sort = "recent", books = {
    { id = unread_id, title = "缓存甲", author = "", chapters = {}, current_index = 1 },
    { id = recent_id, title = "缓存乙", author = "", chapters = {}, current_index = 1 },
} }
plugin.storage = {
    cached_count = function(_, book_id) return cache_counts[book_id] end,
    clear_book = function(_, book_id)
        cleared_ids[#cleared_ids + 1] = book_id
        local count = cache_counts[book_id]
        cache_counts[book_id] = 0
        return count
    end,
}
plugin:confirm_clear_all_caches()
assert(shown.text:find("2 本书的 5 个章节缓存", 1, true),
    "bulk cache confirmation did not show the exact scope")
assert(shown.text:find(".sdr 阅读位置和未知文件不会删除", 1, true),
    "bulk cache confirmation hid preserved data")
assert(shown.ok_text == "全部清理", "bulk cache confirmation was not explicit")

local stale_callback = shown.ok_callback
cache_counts[recent_id] = 4
stale_callback()
assert(#cleared_ids == 0, "stale bulk cache plan deleted files")
assert(info_message:find("确认期间发生变化", 1, true),
    "stale bulk cache plan did not explain the safe stop")

plugin:confirm_clear_all_caches()
assert(shown.text:find("2 本书的 6 个章节缓存", 1, true),
    "refreshed bulk cache plan did not use current counts")
shown.ok_callback()
assert(#cleared_ids == 2, "bulk cache clear did not process each confirmed book")
assert(info_message:find("已清理全部 6 个章节缓存", 1, true),
    "bulk cache clear did not report the exact result")
assert(info_message:find("书架、目录、阅读进度、KOReader .sdr 和未知文件均已保留", 1, true),
    "bulk cache result did not state preserved data")

plugin:confirm_clear_all_caches()
assert(info_message:find("没有数字 XHTML 章节缓存需要清理", 1, true),
    "empty bulk cache action did not stop without confirmation")

print("home flow tests passed")
