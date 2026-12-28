local width, height = 1072, 1448
local images, freed, taps = 0, 0, {}
local function stub(name, module) package.loaded[name] = module end
stub("ui/widget/container/inputcontainer", { extend = function(_, t) return t end })
stub("ui/gesturerange", { new = function(_, spec) return spec end })
stub("ui/font", { getFace = function(_, _, size) return size end })
stub("device", { hasKeys = function() return false end,
    screen = { getSize = function() return { w=width, h=height } end } })
stub("ffi/util", { realpath = function(path) return path end })
stub("libs/libkoreader-lfs", { attributes = function() return "file" end })
stub("ffi/blitbuffer", {COLOR_BLACK=0,COLOR_WHITE=255,COLOR_GRAY_4=68,
    COLOR_GRAY_B=187,COLOR_GRAY_D=221,COLOR_GRAY_E=238,COLOR_GRAY_2=34})
stub("ui/uimanager", { setDirty = function() end,
    close = function(_, widget) widget:onCloseWidget() end,
    nextTick = function() error("unexpected rendering failure") end })
local labels = {}
stub("ui/widget/textwidget", { new = function(_, t)
    return {
        getSize = function() return {w=t.max_width,h=t.face*2} end,
        paintTo = function(_, _, x,y)
            assert(x>=0 and x+t.max_width<=width and y>=0 and y+t.face*2<=height)
            labels[t.text] = true
        end,
        free = function() end,
    }
end })
stub("ui/renderimage", { renderImageDataWithMupdf = function(_, data, size, w, h)
    assert(size == #data and w>0 and h>0)
    images = images + 1
    return {free=function() freed=freed+1 end}
end })
local bb = {paintRect=function(_, x,y,w,h)
    assert(x>=0 and y>=0 and w>=0 and h>=0 and x+w<=width and y+h<=height)
end, blitFrom=function() end}
local Grid = require("fanqielite.covergrid")
local original_open = io.open
local png = string.char(137).."PNG\r\n\26\n"..string.char(0,0,0,13).."IHDR"..string.char(0,0,0,225,0,0,1,44)
    ..string.rep("x",30).."\0\0\0\0IEND\174\66\96\130"
io.open = function(path)
    assert(path:match("^/test/fanqielite/covers/%d+%.png$"))
    if path:find("2.png",1,true) then return nil end
    return { read=function() return png end,close=function() end }
end
local function make(count, page)
    local books = {}
    for i=1,count do
        books[i]={id=tostring(1000000000+i),title="书"..i,author="作者",
            chapters={{},{}},current_index=1,last_opened_at=1}
    end
    local g = setmetatable({books=books,storage={parent="/test"},key_events={},ges_events={},
        recent={text="继续阅读",mandatory="第 1 章",callback=function() taps.resume=true end},
        open=function(id) taps.book=id end,list=function() taps.list=true end,
        add=function() taps.add=true end, manage=function() taps.manage=true end}, {__index=Grid})
    g.start_page = page
    g.page_changed = function(p) taps.page=p end
    g:init()
    g:paintTo(bb)
    return g
end
local function tap(g,x,y) g:onShelfTap(nil,{pos={x=width*x,y=height*y}}) end
local grid=make(2)
assert(images==1 and labels["书2"] and labels["FANQIE   /   02"])
grid:paintTo(bb)
assert(images==1)
tap(grid,.75,.40)
assert(taps.book=="1000000002" and freed==1)
tap(make(1),.5,.92)
tap(make(2),.7,.05)
tap(make(2),.25,.82)
tap(make(2),.75,.82)
assert(taps.resume and taps.list and taps.add and taps.manage)
width,height=600,800
grid=make(5)
grid:onShelfSwipe(nil,{direction="west"})
grid:paintTo(bb)
assert(grid.page==2 and taps.page==2 and labels["书5"])
tap(grid,.25,.2)
assert(taps.book=="1000000005" and freed==images)
taps.add, taps.manage = false, false
tap(make(7,2),.27,.84)
tap(make(7,2),.73,.84)
assert(taps.add and taps.manage)
local smaller = make(3,2)
assert(smaller.page == 1)
smaller:onClose()
local function detail(pending)
    local g = make(1)
    g.detail, g.cached, g.has_progress = true, 2, true
    if pending then g.books[1].chapters = {} end
    for _, key in ipairs({"read","back","catalog","search","offline","prepare","cover","list"}) do
        g[key] = function() taps.detail = key end
    end
    g:paintTo(bb)
    return g
end
for _, test in ipairs({
    {.1,.05,"back"}, {.90,.05,"list"}, {.25,.71,"catalog"}, {.75,.71,"search"},
    {.25,.80,"offline"}, {.75,.80,"prepare"}, {.5,.92,"read"},
    {.25,.80,"cover",true}, {.5,.92,"read",true},
}) do
    taps.detail = nil
    tap(detail(test[4]),test[1],test[2])
    assert(taps.detail == test[3], "wrong detail action: "..test[3])
end
assert(labels["联网获取目录并开始阅读"] and labels["继续阅读"] and labels["已缓存 2 章"])
local fresh = detail(false)
fresh.cached = 0
fresh:paintTo(bb)
fresh.cached = nil
fresh:paintTo(bb)
assert(labels["尚未缓存"] and labels["缓存检查失败"])
local backed = false
fresh.shelf_back = function() backed=true;return true end
tap(fresh,.75,.80)
assert(not backed and taps.detail=="prepare" and freed<images)
tap(fresh,.1,.05)
assert(backed)
fresh.shelf_back=nil
tap(fresh,.1,.05)
assert(freed == images)
for _,size in ipairs({{600,800},{1072,1448}}) do
    width,height=size[1],size[2]
    local panel=make(5)
    panel.heading, panel.results="查找",{}
    for i=1,5 do
        panel.results[i]={caption="已在书架",callback=function() taps.result=i end}
    end
    panel:paintTo(bb)
    assert(labels["02"] and labels["已在书架"])
    tap(panel,.9,.94)
    panel:paintTo(bb)
    tap(panel,.4,.2)
    assert(taps.result==5)
    local settings=make(1)
    settings.heading,settings.settings="设置与数据",{}
    for i=1,8 do
        settings.settings[i]={text="设置"..i,confirm=i==4,callback=function() taps.setting=i end}
    end
    settings:paintTo(bb)
    assert(labels["需确认"] and labels["阅读与帮助"])
    tap(settings,.4,.525)
    assert(taps.setting==4 and freed==images)
end
local mixed=make(2)
local local_book={id="local:documents/example.epub",title="本机示例",local_path="documents/example.epub",
    format="EPUB",author="本机文件",chapters={},last_opened_at=1}
mixed.books[2]=local_book
mixed.featured=local_book
mixed:paintTo(bb)
assert(labels["EPUB   /   02"] and labels["EPUB · 已打开"] and labels["本机 · EPUB"])
tap(mixed,.75,.40)
assert(taps.book==local_book.id and freed==images)
io.open=original_open
print("cover grid tests passed")
