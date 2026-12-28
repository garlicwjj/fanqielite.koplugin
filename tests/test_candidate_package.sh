#!/bin/sh
set -eu

repo_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_root=$(mktemp -d "${TMPDIR:-/tmp}/fanqielite-package-test.XXXXXX")
trap 'rm -rf "$test_root"' EXIT HUP INT TERM

FANQIELITE_ALLOW_DIRTY=1 FANQIELITE_DIST_DIR="$test_root/dist" \
    "$repo_root/tools/build-candidate.sh" >/dev/null

archive=$(find "$test_root/dist" -type f -name 'fanqielite-koreader-candidate-*.zip')
checksum="$archive.sha256"
test -f "$archive"
test -f "$checksum"
archive_name=$(basename "$archive")
expected_archive_name="fanqielite-koreader-candidate-$(git -C "$repo_root" rev-parse --short=12 HEAD).zip"
test "$archive_name" = "$expected_archive_name"

archive_bytes=$(wc -c < "$archive" | tr -d ' ')
test "$archive_bytes" -gt 0
test "$archive_bytes" -le 1048576

if command -v shasum >/dev/null 2>&1; then
    actual_hash=$(shasum -a 256 "$archive" | awk '{print $1}')
else
    actual_hash=$(sha256sum "$archive" | awk '{print $1}')
fi
expected_hash=$(awk 'NR == 1 {print $1}' "$checksum")
test "$actual_hash" = "$expected_hash"
test "$(awk 'NR == 1 {print $2}' "$checksum")" = "$archive_name"

cat > "$test_root/expected.txt" <<'EOF'
fanqielite.koplugin/
fanqielite.koplugin/BUILD-INFO.txt
fanqielite.koplugin/CHANGELOG.md
fanqielite.koplugin/INSTALL.md
fanqielite.koplugin/LICENSE
fanqielite.koplugin/README.md
fanqielite.koplugin/_meta.lua
fanqielite.koplugin/docs/
fanqielite.koplugin/docs/BROWSER_EXPORT_PILOT_2026-09-08.md
fanqielite.koplugin/docs/COMPATIBILITY_PILOT_2026-09-03.md
fanqielite.koplugin/docs/EPHEMERAL_HTTP_AUDIT.md
fanqielite.koplugin/docs/EXPERIMENTAL_COMPLETION_AUDIT.md
fanqielite.koplugin/docs/QUALITY_PLAN.md
fanqielite.koplugin/docs/QR_THREAT_MODEL.md
fanqielite.koplugin/docs/SUBPROCESS_SECURITY_AUDIT.md
fanqielite.koplugin/docs/TLS_SECURITY_AUDIT.md
fanqielite.koplugin/docs/bookshelf-format.md
fanqielite.koplugin/docs/compatibility-matrix.md
fanqielite.koplugin/fanqielite/
fanqielite.koplugin/fanqielite/export.lua
fanqielite.koplugin/fanqielite/continuous.lua
fanqielite.koplugin/fanqielite/covergrid.lua
fanqielite.koplugin/fanqielite/cover.lua
fanqielite.koplugin/fanqielite/ephemeral_session.lua
fanqielite.koplugin/fanqielite/ephemeral_task.lua
fanqielite.koplugin/fanqielite/ephemeral_http.lua
fanqielite.koplugin/fanqielite/ephemeral_import_task.lua
fanqielite.koplugin/fanqielite/ephemeral_result.lua
fanqielite.koplugin/fanqielite/ephemeral_cookiejar.lua
fanqielite.koplugin/fanqielite/http.lua
fanqielite.koplugin/fanqielite/identifier.lua
fanqielite.koplugin/fanqielite/import.lua
fanqielite.koplugin/fanqielite/library.lua
fanqielite.koplugin/fanqielite/localbooks.lua
fanqielite.koplugin/fanqielite/networktask.lua
fanqielite.koplugin/fanqielite/parser.lua
fanqielite.koplugin/fanqielite/persistence.lua
fanqielite.koplugin/fanqielite/pua.lua
fanqielite.koplugin/fanqielite/qrdisplay.lua
fanqielite.koplugin/fanqielite/qr_import_task.lua
fanqielite.koplugin/fanqielite/qr_protocol.lua
fanqielite.koplugin/fanqielite/safeurl.lua
fanqielite.koplugin/fanqielite/safetemporary.lua
fanqielite.koplugin/fanqielite/search.lua
fanqielite.koplugin/fanqielite/storage.lua
fanqielite.koplugin/fanqielite/verified_tls.lua
fanqielite.koplugin/main.lua
EOF
unzip -Z1 "$archive" | LC_ALL=C sort > "$test_root/actual.txt"
LC_ALL=C sort "$test_root/expected.txt" -o "$test_root/expected.txt"
diff -u "$test_root/expected.txt" "$test_root/actual.txt"

unzip -q "$archive" -d "$test_root/unpacked"
plugin_root="$test_root/unpacked/fanqielite.koplugin"
test -s "$plugin_root/_meta.lua"
test -s "$plugin_root/main.lua"
test -s "$plugin_root/INSTALL.md"
test "$(sed -n 's/^commit=//p' "$plugin_root/BUILD-INFO.txt")" = "$(git -C "$repo_root" rev-parse HEAD)"
grep -Eq '^worktree=(clean|dirty)$' "$plugin_root/BUILD-INFO.txt"
grep -Fqx 'status=candidate-test-not-release' "$plugin_root/BUILD-INFO.txt"
grep -Fqx 'version=0.2.0-beta.2' "$plugin_root/BUILD-INFO.txt"
test -s "$plugin_root/docs/bookshelf-format.md"
test -s "$plugin_root/docs/BROWSER_EXPORT_PILOT_2026-09-08.md"
test -s "$plugin_root/docs/COMPATIBILITY_PILOT_2026-09-03.md"
test -s "$plugin_root/docs/EPHEMERAL_HTTP_AUDIT.md"
test -s "$plugin_root/docs/EXPERIMENTAL_COMPLETION_AUDIT.md"
test -s "$plugin_root/docs/compatibility-matrix.md"
test -s "$plugin_root/docs/QUALITY_PLAN.md"
test -s "$plugin_root/docs/QR_THREAT_MODEL.md"
test -s "$plugin_root/docs/SUBPROCESS_SECURITY_AUDIT.md"
test -s "$plugin_root/docs/TLS_SECURITY_AUDIT.md"

if command -v luac5.1 >/dev/null 2>&1; then
    find "$plugin_root" -type f -name '*.lua' -print0 | xargs -0 -n1 luac5.1 -p
elif command -v luajit >/dev/null 2>&1; then
    find "$plugin_root" -type f -name '*.lua' -exec luajit -b '{}' /dev/null \;
else
    echo "Lua 5.1 or LuaJIT is required to validate candidate package syntax" >&2
    exit 1
fi

grep -Fq 'koreader/plugins/fanqielite.koplugin' "$plugin_root/INSTALL.md"
grep -Fq 'koreader/settings/fanqielite.lua' "$plugin_root/INSTALL.md"
grep -Fq 'koreader/fanqielite' "$plugin_root/INSTALL.md"
grep -Fq '同一份升级前备份' "$plugin_root/INSTALL.md"
grep -Fq '候选测试包' "$plugin_root/INSTALL.md"
grep -Fq '添加本机 EPUB / TXT 无需联网' "$plugin_root/INSTALL.md"
grep -Fq '飞行模式已关闭且 Wi-Fi 已连接' "$plugin_root/INSTALL.md"
grep -Fq '开始阅读（第 1 章）' "$plugin_root/INSTALL.md"
grep -Fq '实际打开过后，该入口才会变为“继续阅读”' "$plugin_root/INSTALL.md"
grep -Fq '空书架提供搜索、JSON 文件导入、扫码导入和添加本机文件' "$plugin_root/INSTALL.md"
grep -Fq '添加书籍 → 扫码导入' "$plugin_root/INSTALL.md"
grep -Fq '查找本地书架（不联网）' "$plugin_root/INSTALL.md"
grep -Fq '不会访问网络' "$plugin_root/INSTALL.md"
grep -Fq '[未开始 · 共 N 章]' "$plugin_root/INSTALL.md"
grep -Fq '[可离线]' "$plugin_root/INSTALL.md"
grep -Fq '[缓存需修复]' "$plugin_root/INSTALL.md"
grep -Fq '只打开某本书的详情页' "$plugin_root/INSTALL.md"
grep -Fq '不会改写插件设置' "$plugin_root/INSTALL.md"
grep -Fq '但仍可浏览目录和选择章节' "$plugin_root/INSTALL.md"
grep -Fq '缓存可能已经部分改变' "$plugin_root/INSTALL.md"
grep -Fq '书架和阅读进度仍未改变' "$plugin_root/INSTALL.md"
grep -Fq '不会因缓存路径或安全范围异常而先下载正文' "$plugin_root/INSTALL.md"
grep -Fq '新章节缓存可以在问题排除后复用' "$plugin_root/INSTALL.md"
grep -Fq '选择即可切换，不需要设置手势' "$plugin_root/INSTALL.md"
grep -Fq '不可用方向不会显示' "$plugin_root/INSTALL.md"
grep -Fq '最近阅读 / 书名 / 最近添加' "$plugin_root/INSTALL.md"
grep -Fq '无需反复点按猜测下一种排序' "$plugin_root/INSTALL.md"
grep -Fq '都提供“返回我的本地书架”' "$plugin_root/INSTALL.md"
grep -Fq '查找章节（不联网）' "$plugin_root/INSTALL.md"
grep -Fq '最多列出前 100 项' "$plugin_root/INSTALL.md"
grep -Fq '按章节 ID 重新核对当前目录' "$plugin_root/INSTALL.md"
grep -Fq '新增 N 章”“暂无新增”' "$plugin_root/INSTALL.md"
grep -Fq '提示只在新目录安全保存后出现' "$plugin_root/INSTALL.md"
grep -Fq '手势完全可选' "$plugin_root/INSTALL.md"
grep -Fq '不会让普通 EPUB、PDF 或其他插件书籍跳转' "$plugin_root/INSTALL.md"
grep -Fq '再次点按刚才的联网入口会取消这次等待' "$plugin_root/INSTALL.md"
grep -Fq '随后连接成功也不会偷偷继续旧操作' "$plugin_root/INSTALL.md"
grep -Fq '插件会说明本地数据未改变，并提供“重试 / 返回”' "$plugin_root/INSTALL.md"
grep -Fq '不会显示一键重试' "$plugin_root/INSTALL.md"
grep -Fq '设置与数据 → 清理全部章节缓存' "$plugin_root/INSTALL.md"
grep -Fq '只删除数字 XHTML' "$plugin_root/README.md"
grep -Fq '可选一次性导入官方书架，不保存登录' "$plugin_root/_meta.lua"
grep -Fq '提示磁盘设置状态无法确认' "$plugin_root/INSTALL.md"
grep -Fq '不能把本次操作计为“5 分钟内开始阅读”通过' "$plugin_root/INSTALL.md"
grep -Fq '最多接受单书 10,000 章和 1,000 卷' "$plugin_root/README.md"
grep -Fq '插件最多接受单书 10,000 章和 1,000 卷' "$plugin_root/INSTALL.md"
grep -Fq '更长的书先按每 100 章分段' "$plugin_root/README.md"
grep -Fq '长书目录为什么先显示章段' "$plugin_root/INSTALL.md"
grep -Fq '跳到指定章节（共 N 章）' "$plugin_root/INSTALL.md"
grep -Fq '确认前不会修改阅读进度' "$plugin_root/INSTALL.md"
grep -Fq '专用测试账号的两本未读书' "$plugin_root/README.md"
grep -Fq '打开 Chrome 开发者工具' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '不要粘贴 Cookie、Token、手机号或请求头' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '不会用占位书名生成残缺备份' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '三个公开进度比例字段尚未证明章节内语义和量纲' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '公开前端复核与完整性收紧' "$plugin_root/docs/BROWSER_EXPORT_PILOT_2026-09-08.md"
grep -Fq '“设置与数据” → “从文件导入书架”' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '不会覆盖已有本地书架' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '只要出现，就必须同时提供合法 `current_chapter_id`' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '触发 `ReaderReady`' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '用户信息、URL 片段、空主机' "$plugin_root/docs/bookshelf-format.md"
grep -Fq '不会把原 URL 复制到备份' "$plugin_root/docs/bookshelf-format.md"
grep -Fq 'aid=2503' "$plugin_root/docs/QR_THREAT_MODEL.md"
grep -Fq 'appName=muye' "$plugin_root/docs/QR_THREAT_MODEL.md"
grep -Fq '/passport/web/get_qrcode/' "$plugin_root/docs/EPHEMERAL_HTTP_AUDIT.md"
grep -Fq '/passport/web/check_qrconnect/' "$plugin_root/docs/EPHEMERAL_HTTP_AUDIT.md"
grep -Fq '/passport/web/logout/' "$plugin_root/docs/EPHEMERAL_HTTP_AUDIT.md"
grep -Fq '只允许支撑明确标为“实验性”的入口' "$plugin_root/docs/EPHEMERAL_HTTP_AUDIT.md"
grep -Fq '扫码导入通过 `qr_import_task.lua`' "$plugin_root/docs/SUBPROCESS_SECURITY_AUDIT.md"
grep -Fq '复位函数自身异常时固定停止' "$plugin_root/docs/EPHEMERAL_HTTP_AUDIT.md"
grep -Fq '当前实验版的功能闭环已经完成' "$plugin_root/docs/EXPERIMENTAL_COMPLETION_AUDIT.md"
grep -Fq '不代表稳定版候选或正式 1.0' "$plugin_root/docs/EXPERIMENTAL_COMPLETION_AUDIT.md"

for doc in README.md INSTALL.md CHANGELOG.md; do
    grep -Fq '0.2.0-beta.2' "$plugin_root/$doc"
done

# Exercise the documented copy/replace/restore procedure only in the test root.
device="$test_root/device/koreader"
installed="$device/plugins/fanqielite.koplugin"
mkdir -p "$installed" "$device/settings" "$device/fanqielite/1234567890/1234567891.sdr"
printf '%s\n' 'return {}' > "$installed/main.lua"
printf '%s\n' 'return {version=1}' > "$device/settings/fanqielite.lua"
printf '%s\n' 'offline' > "$device/fanqielite/1234567890/1234567891.xhtml"
printf '%s\n' 'position' > "$device/fanqielite/1234567890/1234567891.sdr/metadata.lua"
books="$test_root/device/documents"
mkdir -p "$device/fanqielite/covers" "$books/test.sdr"
printf '%s\n' 'backup' > "$device/settings/fanqielite.lua.old"
printf '%s\n' 'cover' > "$device/fanqielite/covers/test.jpg"
printf '%s\n' 'epub' > "$books/test.epub"
printf '%s\n' 'text' > "$books/other.txt"
printf '%s\n' 'position' > "$books/test.sdr/metadata.lua"
cp -R "$books" "$test_root/original-documents"
cp -R "$device" "$test_root/original"
mv "$installed" "$test_root/previous"
cp -R "$plugin_root" "$installed"
diff -r "$plugin_root" "$installed"
mv "$installed" "$test_root/disabled"
test ! -e "$installed"
diff -r "$test_root/original/settings" "$device/settings"
diff -r "$test_root/original/fanqielite" "$device/fanqielite"
mv "$test_root/previous" "$installed"
diff -r "$test_root/original" "$device"
diff -r "$test_root/original-documents" "$books"
printf '%s\n' "candidate package and desktop rollback tests passed"
