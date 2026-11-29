#!/usr/bin/env bash
# all.sh —— NihaoC-selfhost 统一构建 + 门禁驱动（单一入口）
#
# 为什么用它而不是 xmake 编排：本机 xmake(v3.0.9+HEAD, mingw) 的 target on_build
# 沙箱不能执行外部命令（os.run/os.execv 为 no-op，os.getcwd/pcall 皆 nil），
# 无法可靠驱动 ncc/tcc/bash 脚本链。脚本本身是单一真源，本文件只做有序编排。
# （ncc 自身仍用 xmake 构建——那是原生 C 编译，走 xmake 工具链，不经 on_build。）
#
# 用法:
#   ./all.sh              构建 boot1/boot2 + 跑全部核心门禁（含自举 FIXPOINT）
#   ./all.sh --quick      跳过 selfhost.sh（最耗时的自举闭环），其余照跑
#   ./all.sh --asan       额外跑 ASan
#   ./all.sh --cross      额外跑交叉后端（需 zig + WSL qemu）
#   TCC=... NCC=... ./all.sh   覆盖工具链路径
set -u
cd "$(dirname "$0")"

export NCC="${NCC:-../NihaoC/ncc/build/ncc.exe}"
export TCC="${TCC:-D:/devtools/tcc/tcc}"
export NIHAO_TCC_DIR="${NIHAO_TCC_DIR:-D:/devtools/tcc}"

QUICK=0; ASAN=0; CROSS=0
for a in "$@"; do
    case "$a" in
        --quick) QUICK=1 ;;
        --asan)  ASAN=1 ;;
        --cross) CROSS=1 ;;
    esac
done

fail=0
stage() { printf '\n\033[1m── %s\033[0m\n' "$1"; }
step() {  # step <描述> <命令...>
    local desc="$1"; shift
    if "$@"; then
        printf '  \033[32m✓\033[0m %s\n' "$desc"
    else
        printf '  \033[31m✗\033[0m %s\n' "$desc"; fail=1
    fi
}

echo "工具链: NCC=$NCC  TCC=$TCC  NIHAO_TCC_DIR=$NIHAO_TCC_DIR"
[ -x "$NCC" ] || { echo "找不到 ncc：$NCC（先在 ../NihaoC/ncc 用 xmake 重建）"; exit 1; }

stage "构建（ncc → boot1 / boot2）"
step "boot1" "$NCC" build boot1/boot.nc -backend ir-c -o boot1.exe
step "boot2" "$NCC" build boot2/boot.nc -backend ir-c -o boot2.exe

stage "核心门禁"
step "S1 样例 (check.sh)"        bash check.sh
step "S2 pos 语料 (coverage.sh)" bash coverage.sh
step "诊断语料 (err.sh)"          bash err.sh
step "自举回归 (selftest.sh)"     bash selftest.sh
step "link 端到端 (linktest.sh)"  bash linktest.sh
if [ "$QUICK" = "0" ]; then
    step "S3 自举闭环 + FIXPOINT (selfhost.sh)" bash selfhost.sh
else
    echo "  (跳过 selfhost.sh：--quick)"
fi

[ "$ASAN" = "1" ]  && { stage "ASan";  step "asan.sh"  bash asan.sh;  }
[ "$CROSS" = "1" ] && { stage "交叉后端"; step "cross.sh" bash cross.sh; }

echo
if [ "$fail" = "0" ]; then
    printf '\033[32mALL OK\033[0m —— 构建与全部门禁通过\n'
else
    printf '\033[31mFAILED\033[0m —— 有阶段未通过（见上 ✗）\n'
fi
exit "$fail"
