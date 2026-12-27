-- Synthetic fixtures only: no account, network, downloaded text or Kindle.
local Parser = require("fanqielite.parser")
local id = "7134567890123456789"
local entries = {{itemId=id,title="序章"},{item_id="7134567890123456790",title="番外"}}
local directories = {
    {chapterList=entries},
    {chapterListWithVolume={entries}},
    {chapterListWithVolume={{chapterList={entries[1]}},{chapterList={entries[2]}}}},
}
local formats = {
    {"<p>甲</p><p>乙</p>"}, {"甲<BR />乙"}, {"甲\r乙"}, {"甲\r\n乙"},
    {"甲\226\128\168乙"}, {"甲\226\128\169乙"},
    {"<section>甲</section><section>乙</section>"},
    {"<ol><li>甲</li><li>乙</li></ol>"},
    {"<h2>甲</h2><blockquote>乙</blockquote>"},
    {"<div><span>甲</span></div><div>乙</div>"},
}
for _, data in ipairs(directories) do
    local list = assert(Parser.directory_from_payload({code=0,data=data}))
    assert(#list==2 and list[1].id==id and list[2].id==entries[2].item_id)
    for _, sample in ipairs(formats) do
        local chapter = {itemId=list[1].id,title="序章",chapterWordNumber="602",
            content=sample[1].."\n"..string.rep("正文",300)}
        local state = {reader={chapterData=chapter}}
        local parsed = assert(Parser.chapter_from_state(state,id))
        assert(#parsed.paragraphs==3 and parsed.paragraphs[1]=="甲" and parsed.paragraphs[2]=="乙")
        assert(Parser.to_xhtml({title="示例"},parsed):find("<p>甲</p>"))
        assert(not Parser.chapter_from_state(state,list[2].id))
        chapter.isChapterLock="1"
        assert(not Parser.chapter_from_state(state,id))
        chapter.isChapterLock=false
        chapter.content=sample[1]
        assert(not Parser.chapter_from_state(state,id))
    end
end
print("30 synthetic directory and chapter layout combinations passed")
