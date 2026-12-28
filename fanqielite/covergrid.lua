local Input = require("ui/widget/container/inputcontainer")
local Gesture = require("ui/gesturerange")
local Text = require("ui/widget/textwidget")
local Font = require("ui/font")
local BB = require("ffi/blitbuffer")
local ffiUtil = require("ffi/util")
local Render = require("ui/renderimage")
local UI = require("ui/uimanager")
local Device = require("device")
local Identifier = require("fanqielite.identifier")
local lfs = require("libs/libkoreader-lfs")
local floor = math.floor
-- Regular pages must not float above KOReader menus, file pickers or keyboards.
local Grid = Input:extend{ modal = false, covers_fullscreen = true, stop_events_propagation = true }

local function thumbnail(storage, id, w, h)
    if not Identifier.valid(id) or not storage.parent then return end
    local root = ffiUtil.realpath(storage.parent)
    if not root then return end
    local path = root .. "/fanqielite/covers/" .. id .. ".png"
    if ffiUtil.realpath(path) ~= path or lfs.attributes(path, "mode") ~= "file" then return end
    local f = io.open(path, "rb")
    if not f then return end
    local data = f:read(524289)
    f:close()
    if not require("fanqielite.cover").valid(data) then return end
    return Render:renderImageDataWithMupdf(data, #data, w, h)
end

function Grid:init()
    self.dimen = Device.screen:getSize()
    self.capacity = not self.results and #self.books <= 2 and 2 or 4
    self.pages = math.max(1, math.ceil(#self.books / self.capacity))
    self.page = math.min(self.pages, math.max(1, self.start_page or 1))
    self.images, self.targets = {}, {}
    self.ges_events.ShelfTap = { Gesture:new{ ges = "tap", range = self.dimen } }
    self.ges_events.ShelfSwipe = { Gesture:new{ ges = "swipe", range = self.dimen } }
    if Device:hasKeys() then self.key_events.Close = { { Device.input.group.Back } } end
end

function Grid:releaseImages()
    for _, image in pairs(self.images) do
        if image then image:free() end
    end
    self.images = {}
end

function Grid:onCloseWidget()
    self:releaseImages()
    UI:setDirty(nil, "ui")
end

function Grid:onShow() UI:setDirty(self, "ui") end
function Grid:onClose()
    if self.shelf_back then return self.shelf_back() end
    UI:close(self)
    return true
end

function Grid:turn(delta)
    if self.page + delta >= 1 and self.page + delta <= self.pages then
        self:releaseImages()
        self.page = self.page + delta
        if self.page_changed then self.page_changed(self.page) end
        self.targets = {}
        UI:setDirty(self, "ui")
    end
    return true
end

function Grid:onShelfSwipe(_, ges)
    if ges.direction == "west" then return self:turn(1) end
    if ges.direction == "east" then return self:turn(-1) end
    return true
end

function Grid:onShelfTap(_, ges)
    for _, zone in ipairs(self.targets) do
        local p = ges.pos
        if p.x >= zone.x and p.x < zone.x + zone.w and p.y >= zone.y and p.y < zone.y + zone.h then
            if zone.delta then return self:turn(zone.delta) end
            if self.shelf_back then
                if not zone.action or zone.action == self.back then self:onClose()
                else zone.action() end
            else
                self:onClose()
                if zone.action then zone.action() end
            end
            break
        end
    end
    return true
end

function Grid:draw(bb)
    local w, h = self.dimen.w, self.dimen.h
    local pad, stroke = floor(w * .055), math.max(1, floor(w / 480))
    local black, white, gray = BB.COLOR_BLACK, BB.COLOR_WHITE, BB.COLOR_GRAY_4
    local function rect(x,y,a,b,color)
        bb:paintRect(floor(x),floor(y),floor(a),floor(b),color)
    end
    local function label(str,x,y,width,size,bold,color,align)
        local t = Text:new{ text = str, face = Font:getFace("cfont", size), bold = bold,
            fgcolor = color or black, max_width = floor(width) }
        local dim = t:getSize()
        if align == "center" then x = x + (width - dim.w)/2
        elseif align == "right" then x = x + width - dim.w end
        t:paintTo(bb, floor(x), floor(y - dim.h/2))
        t:free()
    end
    self.targets = {}
    local function hit(x,y,a,b,action,delta)
        self.targets[#self.targets+1] = { x=x,y=y,w=a,h=b,action=action,delta=delta }
    end
    rect(0,0,w,h,white)
    local function jacket(book,index,x,y,coverW,coverH)
        rect(x+stroke*3,y+stroke*3,coverW,coverH,BB.COLOR_GRAY_D)
        rect(x-stroke,y-stroke,coverW+stroke*2,coverH+stroke*2,black)
        if self.images[index] == nil then
            local ok, image = pcall(thumbnail,self.storage,book.id,coverW,coverH)
            self.images[index] = ok and image or false
        end
        local image = self.images[index]
        if image then
            bb:blitFrom(image,x,y,0,0,coverW,coverH)
        else
            local dark = index%2 == 0
            local ink = dark and white or black
            rect(x,y,coverW,coverH,dark and BB.COLOR_GRAY_2 or BB.COLOR_GRAY_E)
            if self.results then
                label(string.format("%02d",index),x,y+coverH*.48,coverW,19,true,ink,"center")
                rect(x+coverW*.36,y+coverH*.69,coverW*.28,stroke,ink)
                return
            end
            label((book.format or "FANQIE").."   /   "..string.format("%02d",index),x+coverW*.14,y+coverH*.13,coverW*.80,12,false,ink)
            rect(x+coverW*.14,y+coverH*.22,coverW*.22,stroke*2,ink)
            label(book.title,x+coverW*.14,y+coverH*.44,coverW*.8,19,true,ink)
            label(book.author or "",x+coverW*.14,y+coverH*.84,coverW*.8,13,false,ink)
        end
    end
    local function bar(book,x,y,width)
        if book.local_path then return book.format .. " · " .. (book.last_opened_at>0 and "已打开" or "未读") end
        local n = #book.chapters
        local started = n > 0 and ((book.last_opened_at or 0) > 0 or book.imported_progress ~= nil)
        rect(x,y,width,stroke*3,BB.COLOR_GRAY_B)
        if started then
            rect(x,y,math.max(stroke*2,width*book.current_index/n),stroke*3,black)
        end
        return n == 0 and "待获取目录" or (started and (book.current_index.." / "..n.." 章") or "未读")
    end
    local function chapter(book)
        if book.local_path then return "本机 · " .. book.format end
        local entry = book.chapters[book.current_index]
        if not entry then return "待获取目录" end
        local title = entry.title or ""
        if title:find("^第%s*%d+%s*章") then return title end
        return "第 "..book.current_index.." 章  "..title
    end
    local function icon(kind,cx,cy,ink)
        local u = math.max(1,floor(w/330))
        local function line(x,y,a,b) rect(cx+x*u,cy+y*u,a*u,b*u,ink) end
        if kind == "manage" then
            for i=-1,1 do
                line(-7,5*i,14,1)
                line(i==0 and 2 or -4,5*i-1,2,3)
            end
        elseif kind == "list" then
            for i=-1,1 do
                line(-6,5*i-1,2,2)
                line(-2,5*i,9,1)
            end
        elseif kind == "plus" then
            line(-7,0,15,1); line(0,-7,1,15)
        else
            for i=-5,5 do
                if kind == "close" then
                    line(i-1,i-1,2,2); line(-i-1,i-1,2,2)
                else
                    local dx = kind == "back" and -1 or 1
                    line(dx*(3-math.abs(i))-1,i-1,2,2)
                end
            end
        end
    end
    local function pair(y,left,right,first,second,icons)
        local offset = icons and .035 or 0
        if icons then
            icon("plus",w*.156,h*y,black)
            icon("manage",w*.605,h*y,black)
        end
        label(left,w*(.055+offset),h*y,w*.42,16,false,black,"center")
        label(right,w*(.525+offset),h*y,w*.42,16,false,black,"center")
        rect(w/2,h*(y-.016),stroke,h*.032,BB.COLOR_GRAY_B)
        hit(0,h*(y-.034),w/2,h*.068,first)
        hit(w/2,h*(y-.034),w/2,h*.068,second)
    end
    local wide = w-2*pad
    if self.settings or self.results then
        icon("back",pad+w*.01,h*.052,black)
        label("书架",pad+w*.045,h*.052,w*.20,17,true)
        hit(0,0,w*.30,h*.10,self.back)
        label(self.heading,w*.30,h*.052,w*.645,17,true,black,"right")
        rect(pad,h*.096,wide,stroke,black)
        if self.settings then
            local groups = { [1]="书架与备份", [3]="离线缓存", [5]="阅读与帮助" }
            local top = .11
            for i,item in ipairs(self.settings) do
                if groups[i] then
                    label(groups[i],pad,h*(top+.035),wide,14,false,gray)
                    top = top+.068
                end
                local cy = h*(top+.04)
                label(item.text,pad,cy,w*.64,17,false)
                if item.confirm then label("需确认",w*.68,cy,w*.18,14,false,gray,"right") end
                icon("next",w*.92,cy,gray)
                hit(0,h*top,w,h*.08,item.callback)
                top = top+.08
                if not groups[i+1] and i<#self.settings then
                    rect(pad,h*top,wide,stroke,BB.COLOR_GRAY_D)
                end
            end
            return
        end
        local ch = floor(math.min(h*.148,w*.21))
        local cw = floor(ch*.75)
        for slot=1,self.capacity do
            local index = (self.page-1)*self.capacity+slot
            local book, item = self.books[index], self.results[index]
            if not book then break end
            local top = h*(.105+(slot-1)*.19)
            jacket(book,index,pad,floor(top+(.19*h-ch)/2),cw,ch)
            local x = pad+cw+w*.045
            local tw = w*.86-x
            label(book.title,x,top+h*.052,tw,18,true)
            label(book.author or "",x,top+h*.097,tw,15,false,gray)
            label(item.caption,x,top+h*.14,tw,14,false,gray)
            icon("next",w*.92,top+h*.095,gray)
            hit(0,top,w,h*.19,item.callback)
        end
        rect(pad,h*.88,wide,stroke,black)
        label("重新查找",pad,h*.94,w*.35,16,true)
        hit(0,h*.88,w*.40,h*.12,self.retry)
        label(self.page.." / "..self.pages,w*.61,h*.94,w*.22,15,false,gray,"center")
        for _,delta in ipairs({-1,1}) do
            if self.page+delta>=1 and self.page+delta<=self.pages then
                local cx = w*(.72+delta*.18)
                icon(delta<0 and "back" or "next",cx,h*.94,black)
                hit(cx-w*.09,h*.88,w*.18,h*.12,nil,delta)
            end
        end
        return
    end
    if self.detail then
        local book = self.books[1]
        local n = #book.chapters
        icon("back",pad+w*.01,h*.052,black)
        label("书架",pad+w*.045,h*.052,w*.24,17,true)
        label("更多",w*.70,h*.052,w*.245,17,false,black,"right")
        hit(0,0,w*.35,h*.10,self.back)
        hit(w*.68,0,w*.32,h*.10,self.list)
        local ch = floor(math.min(h*.34,w*.55))
        local cw = floor(ch*.75)
        jacket(book,1,floor((w-cw)/2),floor(h*.11),cw,ch)
        label(book.title,pad,h*.494,wide,23,true,black,"center")
        label(book.author ~= "" and book.author or "作者未标注",pad,h*.536,wide,15,false,gray,"center")
        local status = bar(book,pad,h*.652,wide)
        local cache = self.cached == 0 and "尚未缓存"
            or self.cached and ("已缓存 "..self.cached.." 章") or "缓存检查失败"
        label(status,pad,h*.613,wide*.5,15,true)
        label(cache,w/2,h*.613,wide*.5,15,false,gray,"right")
        if n > 0 then
            pair(.713,"章节目录","查找章节",self.catalog,self.search)
            rect(pad,h*.757,wide,stroke,BB.COLOR_GRAY_D)
            pair(.802,"离线章节","准备离线阅读",self.offline,self.prepare)
        else
            label("首次阅读需联网获取目录",pad,h*.708,wide,16,false,gray,"center")
            pair(.802,"联网更新封面","返回书架",self.cover,self.back)
        end
        rect(pad,h*.865,wide,h*.108,black)
        local action = n == 0 and "联网获取目录并开始阅读" or (self.has_progress and "继续阅读" or "开始阅读")
        label(action,pad*1.5,h*(n==0 and .919 or .899),wide*.84,18,true,white)
        if n>0 then label(chapter(book),pad*1.5,h*.941,wide*.84,15,false,white) end
        icon("next",w*.89,h*.919,white)
        hit(pad,h*.855,wide,h*.13,self.read)
        return
    end
    label("书架",pad,h*.054,w*.20,25,true)
    label(#self.books .. " 本",w*.205,h*.056,w*.25,15,false,gray)
    icon("list",w*.73,h*.054,black)
    icon("close",w*.91,h*.054,black)
    hit(w*.62,0,w*.20,h*.10,self.list)
    hit(w*.82,0,w*.18,h*.10)
    rect(pad,h*.096,wide,stroke,black)

    local rows = self.capacity / 2
    local cellH = h * (rows == 1 and .65 or .62) / rows
    local cellW = (w - pad) / 2
    local coverH = floor(math.min(cellH - h*.116, (cellW - pad)*4/3))
    local coverW = floor(coverH * .75)
    for slot = 1, self.capacity do
        local index = (self.page-1)*self.capacity + slot
        local book = self.books[index]
        if not book then break end
        local cx = #self.books == 1 and w/2 or pad/2 + ((slot-1)%2+.5)*cellW
        local top = h*.115 + floor((slot-1)/2)*cellH
        local y = floor(top+(cellH-coverH-h*.105)*(rows == 1 and .30 or .50))
        local x = floor(cx-coverW/2)
        jacket(book,index,x,y,coverW,coverH)
        local base = y+coverH
        local tw = cellW*.90
        label(book.title,cx-tw/2,base+h*.026,tw,17,true,black,"center")
        local status = bar(book,cx-tw/2,base+h*.094,tw)
        if book.author and book.author ~= "" then
            label(book.author,cx-tw/2,base+h*.052,tw,13,false,gray,"center")
        end
        label(status,cx-tw/2,base+h*.077,tw,13,false,gray,"center")
        hit(cx-cellW/2,top,cellW,cellH,function() self.open(book.id) end)
    end
    if self.pages > 1 then
        label(self.page.."  /  "..self.pages,0,h*.761,w,14,false,gray,"center")
        if self.page > 1 then
            label("上一页",pad,h*.761,w*.3,15,false)
            hit(0,h*.735,w*.4,h*.05,nil,-1)
        end
        if self.page < self.pages then
            label("下一页",w*.7-pad,h*.761,w*.3,15,false,black,"right")
            hit(w*.6,h*.735,w*.4,h*.05,nil,1)
        end
    end
    pair(rows == 1 and .796 or .821,"添加书籍","查找与管理",self.add,self.manage,true)
    local recent = self.recent
    rect(pad,h*.865,wide,h*.108,black)
    label(recent.text,pad*1.5,h*.9,wide*.84,18,true,white)
    label(self.featured and chapter(self.featured) or recent.mandatory,
        pad*1.5,h*.942,wide*.84,14,false,white)
    icon("next",w*.89,h*.919,white)
    hit(pad,h*.855,wide,h*.13,recent.callback)
end

function Grid:paintTo(bb)
    if not pcall(self.draw,self,bb) and not self.failed then
        self.failed = true
        UI:nextTick(function()
            if not self.shelf_back then self:onClose() end
            self.list()
        end)
    end
end

return Grid
