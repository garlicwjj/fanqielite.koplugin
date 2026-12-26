// Desktop only: fetch public, bounded thumbnails for explicitly selected book IDs.
const fs = require("node:fs");
const { initialStateJson } = require("./compatibility-page-candidate");

async function read(url, limit) {
    const res = await fetch(url, { redirect: "error", signal: AbortSignal.timeout(15000) });
    if (res.status !== 200 || res.headers.has("bdturing-verify")) throw Error();
    let bytes = 0;
    const parts = [];
    for await (const part of res.body) {
        if ((bytes += part.length) > limit) throw Error();
        parts.push(part);
    }
    return Buffer.concat(parts);
}

async function run() {
    const ids = process.argv.slice(2);
    if (!ids.length || ids.length > 10 || !ids.every(id => /^\d{10,64}$/.test(id))) throw Error();
    const folder = fs.mkdtempSync("dist/covers-");
    console.log(folder);
    for (const id of ids) {
        const page = await read("https://fanqienovel.com/page/" + id, 2097152);
        const book = JSON.parse(initialStateJson(page.toString("utf8"))).page;
        if (book.bookId !== id) throw Error();
        const url = new URL(book.thumbUrl);
        if (url.protocol !== "https:" || url.port || url.username || url.password
                || !/^p\d+-novel-sign\.byteimg\.com$/.test(url.hostname)
                || !url.pathname.startsWith("/novel-pic/")) throw Error();
        const data = await read(url, 524288);
        if (data.toString("hex", 0, 8) !== "89504e470d0a1a0a"
                || data.readUInt32BE(16) !== 225 || data.readUInt32BE(20) !== 300) throw Error();
        fs.writeFileSync(folder + "/" + id + ".png", data, { flag: "wx", mode: 0o600 });
        console.log("Thumbnail saved");
    }
}
run().catch(() => { console.error("Thumbnail unavailable or invalid"); process.exitCode = 1; });
