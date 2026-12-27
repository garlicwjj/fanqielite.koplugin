local Local = require("fanqielite.localbooks")
local Library = require("fanqielite.library")
local root="/mnt/us"
local files={["documents/春天.EPUB"]=true,["books/笔记.txt"]=true,["books/春天.epub"]=true}
local opened,shown,notice
local function widget(_,options) return options end
local stubs={
    device={home_dir=root},
    ["ffi/util"]={realpath=function(p)
        if p==root.."/link.txt" then return "/outside/private.txt" end
        return p
    end},
    ["libs/libkoreader-lfs"]={
        symlinkattributes=function(p) if files[p:sub(#root+2)] then return "file" end end,
        attributes=function() return 100 end,
    },
    ["ui/uimanager"]={show=function(_,w) shown=w end,tickAfterNext=function(_,cb) cb() end},
    ["ui/widget/confirmbox"]={new=widget},["ui/widget/menu"]={new=widget},
    ["ui/widget/pathchooser"]={new=widget},["ui/widget/container/widgetcontainer"]={extend=widget},
    ["apps/filemanager/filemanager"]={openFile=function(_,path) opened=path end},
    ["fanqielite.persistence"]={copy=function(v) return v end},
    gettext=function(t) return t end,
}
for name,stub in pairs(stubs) do package.loaded[name]=stub end
for _,name in ipairs({"datastorage","dispatcher","docsettings","ui/event","ui/widget/infomessage",
        "ui/widget/inputdialog","logger","luasettings","ui/network/manager","ui/trapper",
        "fanqielite.export","fanqielite.import","fanqielite.networktask","fanqielite.search",
        "fanqielite.storage"}) do package.loaded[name]={} end
local Plugin=assert(loadfile("main.lua"))()
local saved
local plugin=setmetatable({
    library=Library.new(),settings={readSetting=function() end},ui={},
    info=function(_,msg) notice=msg end,
    with_network=function() error("unexpected network") end,
    save_state=function(self) saved=self:state_table(); return true end,
},{__index=Plugin})
for _,bad in ipairs({"../secret.txt","a/../b.epub",".hidden/book.txt","system/data.txt",
        "koreader/log.txt","a//b.txt","a\0b.txt","/tmp/test.epub","foo.txt.lua"}) do
    assert(#Local.load({{path=bad}})==0)
end
assert(not Local.relative(root,"/mnt/user/documents/x.txt"))
assert(not Local.resolve(root,"link.txt"))
plugin:show_home()
shown.item_table[4].callback()
assert(shown.file_filter("春天.EPUB") and not shown.file_filter("a.pdf"))
local choose=shown.onConfirm
choose(root.."/documents/春天.EPUB")
assert(#saved.local_files==1 and #saved.library.books==0)
choose(root.."/documents/春天.EPUB")
assert(#plugin.local_files==1)
shown.item_table[1].callback()
assert(opened==root.."/documents/春天.EPUB")
plugin.ui.document={file=opened}
plugin:onReaderReady()
assert(saved.local_files[1].last_opened_at>0)
plugin.local_files=Local.load(saved.local_files)
plugin.ui.document=nil
plugin:show_home()
assert(shown.item_table[1].text=="继续阅读  春天")
shown.item_table[3].callback()
assert(shown.item_table[3].text=="设置与数据")
plugin:prepare_local_export()
assert(notice:find("只导出番茄书目"))
choose(root.."/books/笔记.txt")
assert(#plugin.local_files==2)
local remote={id="7134567890123456789",title="公开作品",author="",chapters={},
    current_index=1,updated_at=1,added_at=1,last_opened_at=0}
plugin.library.books[1]=remote
local mixed=Local.view(plugin.library,plugin.local_files)
assert(#mixed.books==3 and #plugin.library.books==1)
local hits=Library.search(mixed,"春天")
assert(#hits==1 and hits[1].format=="EPUB")
plugin:show_local_search_results("春天",hits)
shown.item_table[1].callback()
assert(shown.title=="春天.EPUB")
files["documents/春天.EPUB"]=nil
opened=nil
shown.item_table[1].callback()
assert(not opened and shown.item_table[1].text:find("文件不可用"))
shown.item_table[1].callback()
shown.onConfirm(root.."/books/春天.epub")
assert(#plugin.local_files==2 and plugin.local_files[1].path=="books/春天.epub")
shown.item_table[2].callback()
shown.ok_callback()
assert(#saved.local_files==1 and files["books/春天.epub"] and #saved.library.books==1)
plugin:show_local_file("books/笔记.txt")
shown.item_table[1].callback()
assert(opened==root.."/books/笔记.txt")
print("local file shelf tests passed")
