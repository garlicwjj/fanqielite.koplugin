package.path = "./?.lua;./?/init.lua;" .. package.path

local registered = {}
local Dispatcher = {
    registerAction = function(_, name, definition)
        registered[name] = definition
    end,
}

local Library = {}
function Library.find(library, book_id)
    for _, book in ipairs(library.books or {}) do
        if book.id == book_id then return book end
    end
end

local WidgetContainer = {}
function WidgetContainer:extend(definition)
    return setmetatable(definition, { __index = self })
end

local stubs = {
    ["ui/widget/confirmbox"] = {},
    datastorage = {},
    device = {},
    dispatcher = Dispatcher,
    docsettings = {},
    ["ui/event"] = {},
    ["apps/filemanager/filemanager"] = {},
    ["ui/widget/infomessage"] = {},
    ["ui/widget/inputdialog"] = {},
    logger = {},
    luasettings = {},
    ["ui/widget/menu"] = {},
    ["ui/network/manager"] = {},
    ["ui/widget/pathchooser"] = {},
    ["ui/trapper"] = {},
    ["ui/uimanager"] = {},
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
FanqieLite:onDispatcherRegisterActions()

local previous_action = registered.fanqielite_previous_chapter
local next_action = registered.fanqielite_next_chapter
local bookshelf_action = registered.fanqielite_open_bookshelf
assert(previous_action and next_action and bookshelf_action,
    "Fanqie reader actions were not registered")
assert(previous_action.event == "FanqieLitePreviousChapter"
        and previous_action.title == "番茄小说：上一章",
    "previous chapter action metadata is not stable")
assert(next_action.event == "FanqieLiteNextChapter"
        and next_action.title == "番茄小说：下一章",
    "next chapter action metadata is not stable")
assert(bookshelf_action.event == "FanqieLiteOpenBookshelf"
        and bookshelf_action.title == "番茄小说：打开本地书架",
    "bookshelf action metadata is not stable")
assert(previous_action.reader == true and next_action.reader == true
        and bookshelf_action.reader == true,
    "Fanqie reader actions were not limited to reader action lists")
assert(not previous_action.general and not next_action.general
        and not bookshelf_action.general,
    "Fanqie reader actions leaked into unrelated general action lists")

local root = "/mock/koreader/fanqielite"
local first_book_id = "7134567890123456789"
local second_book_id = "7234567890123456789"
local chapter_ids = {
    "7134567890123456701",
    "7134567890123456702",
    "7134567890123456703",
}
local first_book = {
    id = first_book_id,
    chapters = {
        { id = chapter_ids[1], title = "第一章" },
        { id = chapter_ids[2], title = "第二章" },
        { id = chapter_ids[3], title = "第三章" },
    },
    current_index = 1,
}
local second_chapter_id = "7234567890123456701"
local second_book = {
    id = second_book_id,
    chapters = {{ id = second_chapter_id, title = "另一册第一章" }},
    current_index = 1,
}

local cache_mode = "valid"
local cache_checks = 0
local storage = {
    root = root,
    cached_chapter = function(_, book_id, chapter_id)
        cache_checks = cache_checks + 1
        if cache_mode == "throw" then error("unsafe storage detail") end
        if cache_mode == "missing" then return nil end
        if cache_mode == "unsafe" then return nil, "unsafe cache detail" end
        return root .. "/" .. book_id .. "/" .. chapter_id .. ".xhtml"
    end,
}

local infos = {}
local opened = {}
local home_calls = 0
local plugin = setmetatable({
    active_book_id = second_book_id,
    library = { books = { first_book, second_book } },
    storage = storage,
    ui = { document = {
        file = root .. "/" .. first_book_id .. "/" .. chapter_ids[2] .. ".xhtml",
    } },
    info = function(_, message) infos[#infos + 1] = message end,
    open_chapter = function(_, book_id, index)
        opened[#opened + 1] = { book_id = book_id, index = index }
    end,
    show_home = function() home_calls = home_calls + 1 end,
}, { __index = FanqieLite })

plugin:onFanqieLiteOpenBookshelf()
assert(home_calls == 1 and #opened == 0 and cache_checks == 0,
    "bookshelf action did not open the local shelf without changing chapter state")

plugin:onFanqieLiteNextChapter()
assert(#opened == 1 and opened[1].book_id == first_book_id and opened[1].index == 3,
    "next action did not follow the chapter actually open in the reader")
plugin:onFanqieLitePreviousChapter()
assert(#opened == 2 and opened[2].book_id == first_book_id and opened[2].index == 1,
    "previous action did not follow the chapter actually open in the reader")
assert(cache_checks == 2, "reader actions did not revalidate the current cache file")

plugin.ui.document.file = root .. "/" .. first_book_id .. "/" .. chapter_ids[1] .. ".xhtml"
plugin:onFanqieLitePreviousChapter()
assert(#opened == 2, "previous action crossed the first-chapter boundary")
assert(infos[#infos]:find("已经是本书第一章", 1, true),
    "first-chapter boundary was not explained")

plugin.ui.document.file = root .. "/" .. first_book_id .. "/" .. chapter_ids[3] .. ".xhtml"
plugin:onFanqieLiteNextChapter()
assert(#opened == 2, "next action crossed the last-chapter boundary")
assert(infos[#infos]:find("已经是本书最后一章", 1, true),
    "last-chapter boundary was not explained")

local checks_before_other_book = cache_checks
plugin.ui.document.file = "/mock/books/ordinary.epub"
plugin:onFanqieLiteNextChapter()
assert(#opened == 2 and cache_checks == checks_before_other_book,
    "ordinary document triggered Fanqie cache inspection or navigation")
assert(infos[#infos]:find("当前打开的不是 Fanqie Lite 章节", 1, true),
    "ordinary document rejection was not actionable")

plugin.ui.document.file = root .. "/" .. first_book_id .. "/" .. chapter_ids[2] .. ".xhtml"
cache_mode = "unsafe"
plugin:onFanqieLiteNextChapter()
assert(#opened == 2, "unsafe cache identity still navigated")
assert(infos[#infos]:find("无法安全确认当前章节缓存", 1, true),
    "unsafe cache identity did not stop with a fixed message")
assert(not infos[#infos]:find("unsafe cache detail", 1, true),
    "unsafe cache detail leaked to the reader action message")

cache_mode = "throw"
local contained = pcall(function() plugin:onFanqieLiteNextChapter() end)
assert(contained and #opened == 2, "cache inspection exception escaped the reader action")
assert(infos[#infos]:find("无法安全确认当前章节缓存", 1, true),
    "cache inspection exception did not use the fixed failure message")

cache_mode = "valid"
plugin.ui.document.file = root .. "/" .. first_book_id .. "/7999999999999999999.xhtml"
plugin:onFanqieLiteNextChapter()
assert(#opened == 2, "unknown chapter path navigated by current_index fallback")
assert(infos[#infos]:find("不在本地目录", 1, true),
    "unknown chapter path did not explain the stale directory state")

-- Simulate KOReader dispatching EndOfBook inside onGotoViewRel. The old
-- reader must still be alive when the rolling handler finishes.
local queue, native = {}, 0
stubs["ui/uimanager"].nextTick = function(_, callback) queue[#queue+1]=callback end
local function tick() assert(#queue==1); table.remove(queue,1)() end
local function path(i) return root .. "/" .. first_book_id .. "/" .. chapter_ids[i] .. ".xhtml" end
local status = {onEndOfBook=function() native=native+1 end}
local rolling = {current_page=2, view={view_mode="page"}}
function rolling:onGotoViewRel(n)
    if n==1 then return status:onEndOfBook() end
    self.current_page=self.current_page+n
end
local finish, turn = status.onEndOfBook, rolling.onGotoViewRel
plugin.ui.status, plugin.ui.rolling = status, rolling
plugin.ui.document.file = "/books/normal.epub"
plugin:onReaderReady()
assert(status.onEndOfBook==finish and rolling.onGotoViewRel==turn)
plugin.ui.document.file=path(2)
cache_mode="unsafe"
plugin:onReaderReady()
assert(status.onEndOfBook==finish)
cache_mode="valid"
plugin:onReaderReady()
local land, opened_path
plugin.open_chapter=nil
plugin.prepare_chapter_open=function() return true end
plugin.open_file=function(_,target,cb) opened_path,land=target,cb; return true end
plugin.with_network=function() error("cached crossing requested Wi-Fi") end
rolling:onGotoViewRel(1)
rolling:onGotoViewRel(1)
assert(not opened_path and native==0)
tick()
assert(opened_path==path(3) and land)
local page, percent
local target={document={file=opened_path},rolling={
    view={view_mode="page"},onGotoPage=function(_,p) page=p end,
    onGotoPercent=function(_,p) percent=p end}}
land(target)
assert(page==1)
opened_path=nil
rolling:onGotoViewRel(-1)
assert(rolling.current_page==1 and #queue==0)
rolling:onGotoViewRel(-1)
tick()
assert(opened_path==path(1))
land(target)
assert(percent==nil)
target.document.file=opened_path
land(target)
assert(percent==100)
opened_path=nil
rolling.view.view_mode="scroll"
rolling.current_pos=0
rolling:onGotoViewRel(-1)
tick()
assert(opened_path==path(1))
opened_path=nil
status:onEndOfBook()
rolling.current_pos=10
tick()
assert(not opened_path)
plugin.network_wait={}
status:onEndOfBook()
assert(#queue==0)
plugin.network_wait=nil
status:onEndOfBook()
plugin:onCloseDocument()
tick()
assert(not opened_path and status.onEndOfBook==finish and rolling.onGotoViewRel==turn)
plugin.ui.document.file=path(3)
plugin:onReaderReady()
status:onEndOfBook()
tick()
assert(not opened_path and infos[#infos]:find("最后一章") and native==0)
plugin:onCloseDocument()
plugin.ui.document.file=path(1)
plugin:onReaderReady()
rolling.current_pos=0
rolling:onGotoViewRel(-1)
tick()
assert(not opened_path and infos[#infos]:find("第一章"))
-- A network callback delivered after leaving the reader cannot switch files.
local deferred
plugin.with_network=function(_,cb) deferred=cb end
storage.cached_chapter=function(_,_,id)
    if id==chapter_ids[1] then return path(1) end
end
status:onEndOfBook()
tick()
assert(deferred)
local fetches=0
plugin.fetch_chapter_xhtml=function() fetches=fetches+1;return "xhtml" end
plugin.write_chapter_cache=function(_,b,i,html,source)
    assert(b==first_book and i==2 and source==chapter_ids[1])
    return path(2)
end
deferred()
tick()
assert(fetches==1 and opened_path==path(2))
opened_path=nil
status:onEndOfBook()
tick()
plugin.shelf_pages={{}}
deferred()
assert(fetches==1 and not opened_path)
plugin.shelf_pages=nil
plugin:onCloseDocument()
deferred()
assert(fetches==1 and not opened_path)
plugin.ui.document.file=path(1)
storage.root="./fanqielite"
stubs.datastorage.getFullDataDir=function() return "/mock/koreader" end
storage.cached_chapter=function(_,b,c) return storage.root.."/"..b.."/"..c..".xhtml" end
plugin:onReaderReady()
assert(plugin.continuous)
plugin:onCloseDocument()
plugin.ui.document.file="/other/fanqielite/"..first_book_id.."/"..chapter_ids[1]..".xhtml"
plugin:onReaderReady()
assert(not plugin.continuous)
local ui, manager = plugin.ui, stubs["ui/uimanager"]
local browser, menu_closed = 0, 0
local function original() browser=browser+1 end
local tab = {callback=original}
ui.menu={menu_items={filemanager=tab},onTapCloseMenu=function() menu_closed=menu_closed+1 end}
ui.onHome=original
ui.document.file=path(1)
plugin:onReaderReady()
local simple_tab=function() browser=browser+2 end
tab.callback=simple_tab
tab.id="filemanager"
ui.menu.tab_item_table={tab}
ui.menu.menu_items.filemanager=nil
tick()
tab.callback()
ui:onHome()
assert(home_calls==3 and menu_closed==2 and browser==0)
require("fanqielite.continuous").leave(plugin)
assert(browser==2)
local frame, ready
WidgetContainer.new=function(_,spec) return spec end
manager.show=function(_,widget) frame=widget end
manager.close=function(_,widget) assert(frame==widget); frame=nil end
ui.simpleui={}
ui._simpleui_reload_patched=true
package.loaded["apps/reader/readerui"]={showReader=function(_,file,provider,seamless,forced,cb)
    assert(file==path(2) and seamless and frame.covers_fullscreen)
    assert(ui.simpleui._suppress_closing_notice)
    ready=cb
end}
plugin.open_file=nil
local function landed() end
assert(plugin:open_file(path(2),landed))
assert(ready==landed and not ui.simpleui._suppress_closing_notice)
tick()
assert(not frame)
package.loaded["apps/reader/readerui"].showReader=function() error("failed") end
assert(not plugin:open_file(path(2),landed))
assert(not frame and not ui.simpleui._suppress_closing_notice)
plugin:onCloseDocument()
assert(tab.callback==simple_tab and ui.onHome==original)
plugin.ui.document.file="/books/ordinary.epub"
plugin:onReaderReady()
assert(tab.callback==simple_tab and ui.onHome==original and #queue==0)
print("reader action tests passed")
