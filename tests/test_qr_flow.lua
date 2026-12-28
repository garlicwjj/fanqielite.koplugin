package.path = "./?.lua;./?/init.lua;" .. package.path

local Library = require("fanqielite.library")
local Session = require("fanqielite.ephemeral_session")

local shown, visible, info_message, home_calls = nil, false, nil, 0
local ConfirmBox = {}
function ConfirmBox:new(options) return options end
local Menu = {}
function Menu:new(options) return options end
local WidgetContainer = {}
function WidgetContainer:extend(definition)
    return setmetatable(definition, { __index = self })
end
local UIManager = {
    show = function(_, widget) shown = widget end,
    nextTick = function(_, callback) callback() end,
}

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
    ["fanqielite.networktask"] = {},
    ["fanqielite.parser"] = {},
    ["fanqielite.persistence"] = {},
    ["fanqielite.search"] = {},
    ["fanqielite.storage"] = {},
}
for name, module in pairs(stubs) do
    package.preload[name] = function() return module end
end

local QrTask = {}
function QrTask.begin()
    return {
        qr_payload = "https://reading.snssdk.com/ucenter_web/app/sdk-next?token=test",
        poll_ticket = "bounded-poll-ticket",
        expires_at = os.time() + 60,
    }
end
function QrTask.finish(ticket)
    assert(visible, "polling must start while the QR is visible")
    assert(ticket == "bounded-poll-ticket")
    return {{
        id = "7134567890123456789",
        title = "扫码导入测试书",
        author = "测试作者",
        cover_url = "https://example.invalid/cover.jpg",
        imported_progress = {
            chapter_id = "7134567890123456701",
            chapter_title = "第一章",
        },
    }}, { logout_ok = true, progress_found = true, duplicates = 1, unsupported = 2 }
end
package.preload["fanqielite.qr_import_task"] = function() return QrTask end

local QRDisplay = {}
function QRDisplay.new()
    return { show = function(_, payload, timeout)
        assert(payload:find("reading.snssdk.com", 1, true))
        assert(timeout >= 1 and timeout <= 60)
        visible = true
        return true
    end, hide = function()
        assert(visible)
        visible = false
        return true
    end }
end
package.preload["fanqielite.qrdisplay"] = function() return QRDisplay end

local FanqieLite = assert(loadfile("main.lua"))()
local plugin = setmetatable({
    library = Library.new(),
    qr_session = Session.new(),
    with_network = function(_, callback) callback() end,
    save_state = function() return true end,
    info = function(_, message) info_message = message end,
    show_home = function() home_calls = home_calls + 1 end,
}, { __index = FanqieLite })

local Cover = require("fanqielite.cover")
local downloads, writes, online, saved = 0, 0, true, false
local has_cover, cancel = false, false
stubs["ui/network/manager"].isConnected = function() return online end
stubs["ui/trapper"].wrap = function(_, fn) fn(); return true end
stubs["ui/trapper"].reset = function() end
plugin.save_state = function() saved=true; return true end
plugin.storage = {
    cover_missing = function() return not has_cover end,
    write_cover = function(_, id, data, only_missing)
        assert(only_missing and data=="thumbnail" and id=="7134567890123456789")
        writes, has_cover = writes+1, true
        return true
    end,
}
Cover.fetch = function(id, prompt)
    assert(plugin.qr_session:status().state=="done" and saved and plugin.network_busy)
    assert(id=="7134567890123456789" and prompt:find("1 / 1",1,true))
    downloads = downloads+1
    if cancel then return nil,"stop","cancelled" end
    return "thumbnail"
end
plugin:show_qr_import_status()
assert(shown.text:find("不写入设置、缓存或日志", 1, true))
assert(shown.ok_text == "显示二维码")
shown.ok_callback()
assert(not visible, "QR must close before the import confirmation")
assert(shown.text:find("新增 1 本，更新 0 本", 1, true))
assert(shown.text:find("官网返回 4 条，合并重复 1 条，跳过不支持类型 2 条", 1, true))
assert(shown.text:find("不会获得 App 内的章节阅读权限",1,true))
assert(shown.text:find("账号凭证已从插件内存中清除", 1, true))
assert(plugin.qr_session:status().state == "ready_to_confirm")
assert(downloads==0 and shown.text:find("自动从官网",1,true))
shown.ok_callback()
assert(downloads==1 and writes==1 and not plugin.network_busy)

assert(#plugin.library.books == 1 and plugin.library.books[1].title == "扫码导入测试书")
assert(plugin.library.books[1].imported_progress.chapter_id == "7134567890123456701")
assert(plugin.qr_session:status().state == "done")
assert(info_message:find("扫码导入完成", 1, true))
assert(info_message:find("联网获取目录并开始阅读", 1, true))
assert(home_calls == 1, "successful import did not return to the local bookshelf")

plugin:show_qr_import_status()
shown.ok_callback()
assert(shown.text:find("新增 0 本，更新 1 本", 1, true))
shown.cancel_callback()
assert(#plugin.library.books == 1 and home_calls == 1)
plugin:show_qr_import_status()
shown.ok_callback()
shown.ok_callback()
assert(#plugin.library.books == 1 and home_calls == 2)
assert(info_message:find("本机阅读进度已保留", 1, true))
assert(not info_message:find("联网获取目录", 1, true))

assert(downloads==1 and writes==1, "existing covers must not be downloaded twice")
local function scan()
    plugin:show_qr_import_status()
    shown.ok_callback()
    shown.ok_callback()
end
has_cover, online = false, false
scan()
assert(home_calls==3 and downloads==1 and info_message:find("跳过补图"))
online, cancel = true, true
scan()
assert(home_calls==4 and downloads==2 and writes==1 and info_message:find("停止补图"))
assert(not plugin.network_busy and plugin.qr_session:status().state=="done")
local single = QrTask.finish
QrTask.finish = function(ticket)
    local books, result = single(ticket)
    for i=2,10 do books[i]={id=tostring(10000000000+i),title="书"..i,author="作者"} end
    return books,result
end
local fetched = {}
Cover.fetch=function(id) fetched[#fetched+1]=id; return "thumbnail" end
local cache={}
plugin.storage.cover_missing=function(_,id) return not cache[id] end
plugin.storage.write_cover=function(_,id) cache[id]=true; return true end
scan()
assert(#fetched==8 and shown.ok_text=="继续补图" and not plugin.network_busy)
shown.cancel_callback()
assert(home_calls==5 and #fetched==8 and #plugin.library.books==10)
cache={}
scan()
assert(#fetched==16 and shown.ok_text=="继续补图")
shown.ok_callback()
assert(#fetched==18 and home_calls==6 and info_message:find("10 / 10",1,true))
QrTask.finish=single
plugin.save_state=function() return nil,"save error" end
scan()
assert(home_calls==6 and #fetched==18 and info_message=="save error")
print("QR flow tests passed")
