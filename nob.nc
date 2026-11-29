module main
use stdio

/* nob.nc —— 用 NihaoC 语言本身编写的「构建 + 测试」驱动（效仿 nob.c 的
 * "把构建写成程序，而不是 Makefile" 思路）。
 *
 * 自举意义：本文件由 boot2 编译成 nob.exe；也可由自举产物 boot3 编译——
 * 即「用 NihaoC 编译器编出来的程序，去构建并测试这个编译器本身」。
 *
 * 构建链：ncc → boot2 → boot3 → boot4（FIXPOINT）。本驱动通过 system() 调用
 * ncc.exe 与仓库既有 .sh 脚本（脚本是单一真源，nob.nc 负责编排与结果汇总）。
 *
 * 用法：  nob [build | test | quick | all | fixpoint]
 *   build     ncc 构建 boot1 / boot2
 *   test      核心门禁（samples / pos / err / selftest / link）
 *   quick     build + test
 *   fixpoint  仅自举闭环（selfhost.sh，含 FIXPOINT b3.c≡b4.c）
 *   all       build + test + fixpoint（默认）
 *
 * 注：ncc 路径用仓库默认 ../NihaoC/ncc/build/ncc.exe（与脚本默认一致）；
 *     各 .sh 门禁仍各自读取 NCC/TCC/NIHAO_TCC_DIR 环境变量。 */

/* 运行一条命令并回显 */
func run(cmd string) i32 {
    print("$ %s\n", cmd)
    return system(cmd)
}

/* 执行一步并累计失败标志（0=通过，1=失败）。用 | 而非 || 保证各步都执行。 */
func step(desc string, cmd string) i32 {
    print("\n== %s ==\n", desc)
    r i32 = run(cmd)
    if r != 0 {
        print("  [FAIL] %s (rc=%d)\n", desc, r)
        return 1
    }
    print("  [ok] %s\n", desc)
    return 0
}

func build() i32 {
    f i32 = 0
    f = f | step("boot1", "bash -c \"../NihaoC/ncc/build/ncc.exe build boot1/boot.nc -backend ir-c -o boot1.exe >/dev/null 2>&1\"")
    f = f | step("boot2", "bash -c \"../NihaoC/ncc/build/ncc.exe build boot2/boot.nc -backend ir-c -o boot2.exe >/dev/null 2>&1\"")
    return f
}

func test_core() i32 {
    f i32 = 0
    f = f | step("S1 samples", "bash check.sh")
    f = f | step("S2 pos", "bash coverage.sh")
    f = f | step("err diag", "bash err.sh")
    f = f | step("selftest", "bash selftest.sh")
    f = f | step("link", "bash linktest.sh")
    return f
}

func test_fixpoint() i32 {
    return step("selfhost FIXPOINT", "bash selfhost.sh")
}

func usage() {
    puts("用法: nob <mode>")
    puts("  build      ncc 构建 boot1/boot2")
    puts("  test       核心门禁 (samples/pos/err/selftest/link)")
    puts("  quick      build + test")
    puts("  fixpoint   仅自举闭环 (FIXPOINT)")
    puts("  all        build + test + fixpoint (默认)")
}

func main(argc i32, argv void) i32 {
    mode void = "all"
    if argc > 1 {
        mode = argv.(void[8])[1]
    }
    puts("NihaoC-selfhost 构建/测试驱动 (nob.nc)")
    f i32 = 0
    if strcmp(mode, "build") == 0 {
        f = build()
    } else if strcmp(mode, "test") == 0 {
        f = test_core()
    } else if strcmp(mode, "quick") == 0 {
        f = build()
        f = f | test_core()
    } else if strcmp(mode, "fixpoint") == 0 {
        f = test_fixpoint()
    } else if strcmp(mode, "all") == 0 {
        f = build()
        f = f | test_core()
        f = f | test_fixpoint()
    } else {
        usage()
        return 2
    }
    if f == 0 {
        puts("\nALL OK")
    } else {
        puts("\nFAILED")
    }
    return f
}
