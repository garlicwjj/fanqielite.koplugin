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
local Grid = Input:extend{ modal = true, covers_fullscreen = true, stop_events_propagation = true }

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
    self.capacity = #self.books <= 2 and 2 or 4
    self.pages = math.ceil(#self.books / self.capacity)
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
function Grid:onClose() UI:close(self); return true end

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
            self:onClose()
            if zone.action then zone.action() end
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
    label("我的书架",pad,h*.055,w*.40,25,true)
    label(#self.books .. " 本",w*.45,h*.055,w*.16,15,false,gray)
    label("列表",w*.63,h*.055,w*.16,17,false,black,"center")
    label("关闭",w*.80,h*.055,w*.16,17,false,black,"center")
    hit(w*.62,0,w*.18,h*.10,self.list)
    hit(w*.80,0,w*.20,h*.10)
    rect(pad,h*.10,w-2*pad,stroke,black)

    local rows = self.capacity / 2
    local cellH = h * (rows == 1 and .66 or .64) / rows
    local cellW = (w - pad) / 2
    local coverH = floor(math.min(cellH - h*.096, (cellW - pad)*4/3))
    local coverW = floor(coverH * .75)
    for slot = 1, self.capacity do
        local index = (self.page-1)*self.capacity + slot
        local book = self.books[index]
        if not book then break end
        local cx = (self.capacity == 2 and #self.books == 1) and w/2
            or pad/2 + ((slot-1)%2+.5)*cellW
        local top = h*.115 + floor((slot-1)/2)*cellH
        local y = floor(top+(cellH-coverH-h*.085)/2)
        local x = floor(cx-coverW/2)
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
            rect(x+coverW*.07,y,stroke,coverH,ink)
            label("FANQIE   /   "..string.format("%02d",index),x+coverW*.14,y+coverH*.13,coverW*.80,12,false,ink)
            rect(x+coverW*.14,y+coverH*.22,coverW*.22,stroke*2,ink)
            label(book.title,x+coverW*.14,y+coverH*.44,coverW*.8,19,true,ink)
            label(book.author or "",x+coverW*.14,y+coverH*.84,coverW*.8,13,false,ink)
        end
        local base = y+coverH
        label(book.title,cx-cellW*.46,base+h*.026,cellW*.92,17,true,black,"center")
        local n = #book.chapters
        local progress = n > 0 and ((book.last_opened_at or 0) > 0 or book.imported_progress ~= nil)
        local status = n == 0 and "待获取目录" or (progress and (book.current_index.." / "..n.." 章") or "未读")
        label(status,cx-cellW*.46,base+h*.054,cellW*.92,14,false,gray,"center")
        rect(x,base+h*.076,coverW,stroke*2,BB.COLOR_GRAY_D)
        if progress then rect(x,base+h*.076,math.max(stroke,coverW*book.current_index/n),stroke*2,black) end
        hit(cx-cellW/2,top,cellW,cellH,function() self.open(book.id) end)
    end
    if self.pages > 1 then
        label(self.page.."  /  "..self.pages,0,h*.781,w,14,false,gray,"center")
        if self.page > 1 then
            label("上一页",pad,h*.781,w*.3,15,false)
            hit(0,h*.755,w*.4,h*.052,nil,-1)
        end
        if self.page < self.pages then
            label("下一页",w*.7-pad,h*.781,w*.3,15,false,black,"right")
            hit(w*.6,h*.755,w*.4,h*.052,nil,1)
        end
    end
    local mid = self.pages > 1 and .843 or .826
    local edge = self.pages > 1 and .807 or .78
    label("添加书籍",pad,h*mid,w*.42,16,false,black,"center")
    label("查找与管理",w*.525,h*mid,w*.42,16,false,black,"center")
    rect(w/2,h*(mid-.016),stroke,h*.032,BB.COLOR_GRAY_B)
    hit(0,h*edge,w/2,h*(.88-edge),self.add)
    hit(w/2,h*edge,w/2,h*(.88-edge),self.manage)
    local recent = self.recent
    rect(pad,h*.887,w-2*pad,h*.078,black)
    label(recent.text,pad*1.4,h*.926,w*.60,17,true,white)
    label(recent.mandatory,w*.68,h*.926,w*.24,15,false,white,"right")
    hit(pad,h*.88,w-2*pad,h*.10,recent.callback)
end

function Grid:paintTo(bb)
    if not pcall(self.draw,self,bb) and not self.failed then
        self.failed = true
        UI:nextTick(function() self:onClose(); self.list() end)
    end
end

return Grid
