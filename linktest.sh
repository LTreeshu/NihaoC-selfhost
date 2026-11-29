#!/usr/bin/env bash
# link 回归：验证 boot2 把 `link "NAME"` 出成 `#pragma comment(lib,"NAME")`，
# 且 tcc 据此在链接期真正引入该库（含无 link 的对照，证明 pragma 是必要条件）。
# 用法: ./linktest.sh [编译器]   缺省 ./boot2.exe
set -u
cd "$(dirname "$0")"

CC_BIN="${1:-./boot2.exe}"
TCC="${TCC:-tcc}"
[ -x "$CC_BIN" ] || { echo "缺少编译器：$CC_BIN"; exit 1; }

# 独立工作目录（避免残留干扰；tcc -ar 覆盖同名库）
D="linktest_out"
mkdir -p "$D"

# 1) 造一个静态库 libfoo.a，含 int bar(void){return 123;}
cat > "$D/foo.c" <<'EOF'
int bar(void){ return 123; }
EOF
"$TCC" -c "$D/foo.c" -o "$D/foo.o" 2>/dev/null || { echo "FAIL: 编译 foo.o 失败"; exit 1; }
"$TCC" -ar "$D/libfoo.a" "$D/foo.o" 2>/dev/null || { echo "FAIL: 建库 libfoo.a 失败"; exit 1; }

# 2) 被测程序：link "foo" 后调用外部 bar()
cat > "$D/prog.nc" <<'EOF'
module main
use stdio
link "foo"
func main() {
    print("bar=%d\n", bar())
}
EOF
# 3) 对照程序：无 link
cat > "$D/nolink.nc" <<'EOF'
module main
use stdio
func main() {
    print("bar=%d\n", bar())
}
EOF

fail=0

# 4) 出码 + 断言产物含 pragma
BOOT_IN="$D/prog.nc" BOOT_OUT="$D/prog.c" "$CC_BIN" >/dev/null 2>&1 || { echo "FAIL: boot 出码失败"; exit 1; }
if grep -q '#pragma comment(lib, "foo")' "$D/prog.c"; then
    echo "PASS: 产物含 #pragma comment(lib, \"foo\")"
else
    echo "FAIL: 产物缺 pragma"; fail=1
fi

# 5) tcc 链接（-L 指向库目录，不给 -l）→ 应成功且 bar 解析
if "$TCC" "$D/prog.c" -o "$D/prog.exe" -L"$D" 2>"$D/prog.tcc"; then
    out=$("$D/prog.exe" 2>&1 | head -1)
    if [ "$out" = "bar=123" ]; then
        echo "PASS: link 生效，bar 解析为 123"
    else
        echo "FAIL: 运行输出异常: $out"; fail=1
    fi
else
    echo "FAIL: 带 link 仍链接失败"; head -2 "$D/prog.tcc"; fail=1
fi

# 6) 对照：无 link 应链接失败（证明 pragma 是必要条件）
if "$TCC" "$D/nolink.c" -o "$D/nolink.exe" -L"$D" 2>/dev/null; then
    # 先生成 nolink 产物
    :
fi
BOOT_IN="$D/nolink.nc" BOOT_OUT="$D/nolink.c" "$CC_BIN" >/dev/null 2>&1
if "$TCC" "$D/nolink.c" -o "$D/nolink.exe" -L"$D" 2>/dev/null; then
    echo "FAIL: 无 link 竟链接成功（对照失效）"; fail=1
else
    echo "PASS: 无 link 链接失败（对照成立）"
fi

[ "$fail" -eq 0 ] && echo "LINKTEST OK" || echo "LINKTEST 有失败"
exit "$fail"
