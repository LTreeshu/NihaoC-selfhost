# NihaoC-selfhost 开发日志（记忆）

本文件是 NihaoC-selfhost 自举编译器的**开发记录**：基线快照、S4 各轮开发日志、与上游差异登记、变更记录。
前瞻的路线见 `ROADMAP.md`；纯语法定义见 `GRAMMAR.md` / `BNF.md`。

## 1. 当前基线快照

- 参照：ncc **v0.2.3**（`NihaoC/ncc` 经 xmake 构建）。
- 自举链：boot2 → boot3 → boot4 达 **byte-exact FIXPOINT**（b3.c ≡ b4.c）。
- 门禁：pos **73/73**、err **36/36**、selftest **21/21**、LINKTEST **OK**、ASan **0 内存错误**。
- 方言版本：selfhost-grammar **0.2**。

## 2. 与上游 BNF 的差异登记

selfhost 方言独立于上游 `NihaoC/docs/BNF.md`（v2.11）演进，已领先也已裁剪：

| 项 | 上游 BNF.md | selfhost 方言 |
|---|---|---|
| `linkas` | §2.1 顶层产生式（2.0 待落地） | **移除**：不再是语法的一部分；写下即诊断"已移除" |
| `link` | §2.1 | **已实现**：`link "NAME" [as] alias` → 产物出 `#pragma comment(lib,"NAME")`，tcc 据此链接（端到端验证） |
| 通用类型别名 | §2.2 | **已实现**（上游 ncc 反而拒绝） |
| flow 自动释放 | §11.1/§12.1（上游未落地） | **已实现** |
| `u64` | §3 | **已实现**（按 int64_t 存储） |
| 函数指针作形参/返回 | §3/§7（ncc 连链式调用都拒） | **已实现**（定义+原型两路，含链式调用、嵌套返回） |
| malloc 走可重映射分配器 | §11（上游 malloc 直连 libc） | **已实现（#5-A）**：malloc/free 全走 `__nihao_allocate/release`，可 `__nihao_set_allocator` 重映射 |
| 纯 NihaoC stdlib（use std） | §11（上游无 stdlib 实体） | **已实现（#5-B）**：令牌流拼接使模块类型/符号持久可见；`stdlib/alloc.nc` 提供 Allocator 类型化门面 |
| 类型名值位置诊断 | — | **已实现**（对齐 ncc，消除 `Type{...}` 静默错值） |

## 3. S4 开发日志

### 2026-11-28 · 类型名值位置诊断（与 ncc 对齐）

`boot.nc` 的 `primary` 值分支补一条 `code_of(gi) > 0 && sym_find(gi) < 0 → "type name used as value: X"`。此前 `p N = N{7}`（NihaoC 无 `Type{...}` 复合字面量）会被静默出成 `N p = N;{ 7;}`——错值且不报错，正是项目最忌的「编译器不报错却产出不可编译/错值 C」。修复后 rc!=0 且不产出，与 ncc 的 `undeclared variable` 判据等价。枚举成员（`GREEN`）、libc 外部符号（`fopen`/`getenv`）、`sizeof/malloc/.(T)` 的类型位置各走专门路径，不受影响。
验证：`boot2 → boot3 → boot4` **FIXPOINT OK**，boot3/boot4 跑 pos 73 / err 36 / selftest 6 全绿。见 `probes/probe_type_as_value.nc`。

### 2026-11-28 · 实现未支持语法 `u64` 类型

`code_of` 的标量映射缺 `u64`，导致 `x u64 = …`、`sizeof(u64)`、`u64` 数组在 boot2 下直接崩（ncc 侧正常，按 8 字节存为 `int64_t`）。补一行 `if txt_eq(i, "u64") == 1 { return 4 }`，复用 `i64` 的码 4（`ctype→int64_t`、`size_of_code→8`），与 ncc 逐字节等价（`sizeof(u64)=8`、`18446744073709551615` 打印 `-1`）。
验证：**FIXPOINT OK**，boot3/boot4 跑 pos 73 / err 36 / selftest 7 全绿。见 `tests/u64_type.nc`。

### 2026-11-28 · 实现内存管理：flow 自动释放（§11.1/§12.1）

ncc 的 ir-c 也不生成 `free`，本轮按设计书落地。实现载体是 `gstate` 状态机扩展（0=净 1=冻结 2=失效 **3=拥有堆块 4=冻结且拥有**，零新增全局——ncc 对编译器源码全局数量有硬上限）：
- 声明/隐式指针右值以 `malloc(` 开头 → 状态 3，块/函数退出（`block()`/`block_main()` 收尾）对区间内状态 3 的 `void*` 生成 `free`；
- 字面量 / `&x` / 聚合初值不登记 → 永不 free（free 只读段/栈地址会崩）；
- `flow→flow` 转移：接收方接管（3），源失效（2）→ 单次释放；
- 借用冻结：源 3→4，块退出解冻恢复 3（冻结/失效诊断语义不变）；
- 整变量重绑定按新右值重判；显式 `free(x)` 注销所有权；裸标识符 `return p` 随返回移交。

实现中顺带踩实两条语言事实：**声明式读取构成借用**（`old9 i32 = p.(...)[i]` 冻结 p，条件式读取不算）、ncc 编译器源码**全局变量数量有硬上限**。
验证：pos 73 / err 36 / selftest 9 / **FIXPOINT OK** / boot3+boot4 selftest 9 / **ASan 0 内存错误**。回归：`tests/flow_transfer.nc`、`tests/flow_rebind.nc`。

### 2026-11-28 · 补齐内存管理边界：flow 返回接收登记 + 提前 return 退出释放

- **调用方接收 flow 返回值登记所有权**（§7.2）：显式 `r void = mk()` 走 emit_decl 的 malloc 判据扩展（右值 `name(` 且 `fn_ret_vis == 2` → 登记 3）；隐式 `r = mk()` 走隐式调用声明分支（`fn_ret_vis(nx) == 2` 或 `malloc` → 登记 3，载体可为 int64，free 带 `(void*)` 转换）。被调方 `return p` 的移交守卫保证不双释放。
- **提前 return 生成退出释放**：`emit_func` 为每个函数压入一个 **code 0 哨兵符号**（真实符号绝不占 code 0，随 `gn = sav_gn` 回收），`emit_return` 反向扫描定位本函数符号区间并统计状态 3；有则把 return 重构为 `{ T __nrv = (expr); free((void*)x); ...; return __nrv; }`——**先求值后释放**，杜绝 `return p.(T)` 形态的 UAF。哨兵方案绕开了 ncc「编译器源码全局变量数量硬上限」。
- **路径敏感性**：return 路径的释放**不清编译期状态**（`emit_scope_frees(gn0, keep=1)`，块退出 keep=0）——控制流不再前进故不会双执行，不走该 return 的路径由其自身出口恰释放一次。`sym_add` 统一清零 gstate，消除跨函数索引复用的陈旧状态。

验证：pos 73 / err 36 / selftest **11**（boot2/3/4 全 11/0）/ **FIXPOINT OK** / **ASan 0 内存错误**。回归：`tests/flow_return_recv.nc`、`tests/flow_early_return.nc`。

### 2026-11-29 · 实现通用类型别名（BNF §2.2/§3/§4）

此前 boot2 仅硬编码 `Byte→u8` 一个特例，`alias X = T` 只在 `emit_typedefs` 发一条 C `typedef`，**boot2 自身不认识 X 是类型** → `x X = 7`、`sizeof(X)`、`X` 形参/字段/数组一律崩（且 ncc 也拒绝这些写法，属 boot2 可领先的 BNF 项）。
实现：`code_of` 兜底前调用新增的 `alias_resolve(i)`——扫描令牌流找 `alias <i> = T`，返回 T 的类型码（目标可为基元/聚合/另一别名，与 `code_of` 互递归解析链式别名）。用令牌扫描而非新增全局表，规避 ncc 编译器源码全局数量硬上限，且对定义顺序鲁棒。
验证：pos 73 / err 36 / selftest **12**（boot2/3/4 全 12/0）/ **FIXPOINT OK** / **ASan 0**。回归：`tests/alias_type.nc`。boot2 在别名可用性上已超出 ncc。

### 2026-11-29 · 移除 `linkas` + 建立独立语法文档目录

- 从 selfhost BNF 的关键字表与顶层产生式删除 `linkas`，归入"已移除记号"（与 `?=`/`?.`/`=>`/`T*` 同类）。boot2 诊断从 `linkas 尚未实现` 改为 `语法记号 'linkas' 已从本方言移除`——语义从"待办"变为"出局"，且消息仍含 `linkas` → 不破 err 门禁。
- 建立 `docs/` 独立语法目录（`BNF.md` / `GRAMMAR.md` / `README.md`），selfhost 方言自己拥有、独立演进。

### 2026-11-29 · 实现 `link` 完整语法

boot2 把 `link "NAME" [as] alias` 出成产物的 `#pragma comment(lib, "NAME")`。实测 tcc 0.9.27 会据此在链接期真正引入该库（file-scope pragma 在产物任意位置均生效），无需改工作流脚本、零新增全局。
验证：pos 73 / err 36 / selftest 12 / **FIXPOINT OK** / **ASan 0**；`linktest.sh` 端到端回归（含无 link 对照，证明 pragma 是必要条件）。

### 2026-11-29 · 语言原生构建/测试驱动 `nob.nc`

效仿 nob.c 的"把构建写成程序"思路，用 NihaoC 语言本身编写 `nob.nc`，经 `system()` 编排 ncc 与各 .sh 脚本（build/test/quick/all/fixpoint）。
自举 dogfooding：`nob.nc` 由 **boot2** 与 **自举产物 boot3** 分别编译，产出的 `nob.exe` 跑通全流水线（build + 全门禁 + FIXPOINT OK + SELFHOST OK，~2m）。
排错记录：cmd.exe 不认以 `../` 正斜杠开头的可执行路径 → 构建命令改走 `bash -c "…"`。

### 2026-11-29 · 构建/测试组织选型（xmake 结论）

本机 xmake(v3.0.9+HEAD, mingw) 的 target `on_build` 沙箱**不能执行外部命令**（实测 `os.run`/`os.execv`/`os.iorun` 为 no-op，`os.getcwd`/`pcall` 皆 nil），故不用 xmake 编排门禁。改用 `all.sh`（shell 统一入口）与 `nob.nc`（语言原生驱动）。ncc 自身仍用 xmake 构建（原生 C 编译，走 xmake 工具链，不经 `on_build`，不受此限）。

### 2026-11-29 · 实现函数指针作形参 / 返回值（BNF §3/§7）

此前 boot2 仅支持局部函数指针变量（`emit_fnptr_decl` 出 `R (*name)(args)`）；把 fp 类型用于**形参**或**返回类型**时，`skip_dims()` 只吃 `[`、遇 `(` 返回 0，导致 fp 的 `(...)ret` 内部 token 泄漏成多余形参——`func apply(fp void(i32) i32, v i32)` 被静默出成 `int32_t apply(void* fp, int64_t i32, int32_t v)`（ncc 则直接报错）。这是项目最忌的"静默错码"。

实现（复用 fp 内部表示：code 12 + ptr-to=返回码；零新增全局）：
- **形参**：参数循环里类型 token 后若紧跟 `(`，前瞻匹配括号求出 fp 返回码，主趟输出 `R (*name)(innerargs)` 并 `sym_add(name,12,0,retc,pv)`，再消费 fp 的返回类型 token；
- **返回**：返回类型段若 `void` 后紧跟 `(`，输出 `INNERRET (*name)(ownargs)(innerargs)` 的合法 C（ownargs 复用已收集的临时区，innerargs 从保存的 `(` 位置重走出码，无需额外缓冲）；`gret` 置为 innerret；
- **定义与原型两条路径**（`emit_func` + `emit_protos`）同步改造，否则 tcc 报 incompatible redefinition；
- 排错：原型分支 `ec(41)` 已闭合 innerargs，误用 `eo("); ")` 多出一个 `)` → 改 `eo("; ")`。

支持链式调用 `pick(0)(10)` 与嵌套 `flow pick(which i32) void(i32) i32`（fp 返回带自身形参）。boot2 在函数指针可用性上**已超出 ncc**——ncc 连 `pick(1)(10)` 都无法解析。
验证：pos 73 / err 36 / selftest **14**（boot2/3/4 全 14/0，新增 `tests/fp_param.nc`、`tests/fp_return.nc`）/ **FIXPOINT OK**（b3.c≡b4.c）/ **ASan 0**（fp 程序内存干净）。boot.nc 自身不使用 fp 形参/返回 → 自举产物不受影响、不动点天然保持。

### 2026-11-30 · 修复函数指针作结构体成员的静默错码（#4 排查所得）

`emit_type_def` 的字段解析与形参同源缺陷：字段 `run void(i32) i32` 只吃 `void`、遇 `(` 时 `skip_dims()` 返回 0，导致 fp 的 `(...)ret` 内部 token 泄漏成多余字段——`Box struct { run void(i32) i32 }` 被静默出成 `typedef struct {void* run; int64_t i32; int64_t i32; ...}`（且 tcc 直接报错）。这是"出码但不可编译"的静默 bug。
修复：字段类型 token 后紧跟 `(` → 前瞻求 fp 返回码，输出 `RET (*name)(args)`、`mem_add(...,fpr,1,...)` 登记为指针成员，并消费 fp 的返回类型 token。修复后 `b.run=twice; b.run(20)` 正确出 `typedef struct {int32_t (*run)(int32_t);}` 并运行得 40。这也是 #5（`Allocator struct { alloc fp; free fp }`）的前置能力。
验证：pos 73 / err 36 / selftest **15**（boot2/3/4 全 15/0，新增 `tests/fp_member.nc`）/ **FIXPOINT OK** / ASan 0。

### 2026-11-30 · 闭合内存管理边界：多变量声明初值登记所有权（#1）+ 修多变量 malloc 初始化出码

`emit_multi_decl` 两处缺陷：
1. **所有权不登记**：`var {a=malloc(i8[8]), b=malloc(i8[8]), c=mk()} void` 里 a/b/c 退出时不 `free`（此前只单变量登记）→ 泄漏。修复：每个 `void*` 项的初值以 `malloc(` 开头或为 flow 返回值调用 → 置 `gstate[si4]=3`，块/函数退出自动 free。
2. **malloc 初始化出无效 C**：多变量初值原本按 token 原样回放，`malloc(i8[8])` 出成 `malloc(i8[8])`（`i8` 未声明，tcc 报错）。修复：初值以 `malloc(` 开头时临时把 `gi` 指向该项初值、走 `emit_malloc()`（出 `malloc((8) * sizeof(int8_t))`），否则原样回放。
验证：pos 73 / err 36 / selftest **16**（boot2/3/4 全 16/0，新增 `tests/multivar_flow.nc`）/ **FIXPOINT OK** / ASan 0。

### 2026-11-30 · #5「malloc 全走 stdlib」评估：受阻于模块系统（暂缓，未提交半成品）

按方案先建 stdlib 地基（`stdlib/alloc.nc` + `use std` 内联 + `__nihao_sys_alloc/free` 运行时），实测暴露两个需先解决的架构问题，故**未把半成品提交**（boot.nc 已回退到验证态）：
1. **模块类型不持久**：`use_module` 内联模块后回滚 `gnt`/`gn` 符号表 → 模块里定义的 `Allocator` 类型/`allocate` 等对主源不可见，`a Allocator` 退化成 `a;Allocator;`。要真正做 NihaoC stdlib，需先让内联模块的类型/符号登记持久化（这本身是 FIXPOINT 敏感的模块系统改动）。
2. **fp 的 `void` 返回映射**：`void(i32) void`（指向返回指针的函数）在 `emit_fnptr_decl` 里出成裸 `void`，与 `flow`/形参路径的 `void*` 不一致，赋值/调用类型不匹配。
建议：#5 需独立一轮，先修模块系统持久化 + fp void 返回映射，再动 boot.nc 的 40 处 malloc（含启动大缓冲），全程验 FIXPOINT。

### 2026-11-30 · 修复 fp 的 void 返回映射（#5 前置 / 真实 bug）

`emit_fnptr_decl` 里 fp 的返回类型处理有缺陷：`void(i32) void`（指向"返回指针的函数"）被出成裸 `void (*f)(int32_t)`，而 NihaoC 的 `void` 是通用指针类型，应为 `void* (*f)(int32_t)`。结果 `f void(i32) void = buf`（buf 返回 void*）报 incompatible + `void* p = f(1)` 报 "cannot cast from/to void"。
修复：区分"显式 void 返回"（→ `void*`）与"无返回类型 token"（→ C `void`）——用 `hasret = code_of(gi) > 0` 判定，仅在有返回类型 token 时才 adv，避免误吞后续 `,`/`)`。修复后 `void* (*f)(int32_t)` 正确，运行得 99 无警告。
验证：pos 73 / err 36 / selftest **17**（boot2/3/4 全 17/0，新增 `tests/fp_voidret.nc`）/ **FIXPOINT OK** / ASan 0。boot.nc 不用 fp-void-返回 → 不动点保持。

### 2026-11-30 · #5-A：malloc 全走可重映射的 stdlib 分配器（C-preamble 形式）

按用户选定的 #5-A 路线，把内存分配统一收口到一个**可重映射的分配器层**，以 C 运行时 preamble 形式始终随产物发出（避开"独立 NihaoC 模块"所需的模块系统重构，后者仍待 #5-B）。
- **分配器层**（preamble）：`__nihao_sys_alloc/sys_free`（包 C malloc/free，非 static，用户可调用以委托默认）、`__nihao_cur_alloc/cur_free`（当前分配器函数指针，默认 = sys）、`__nihao_allocate/release`（分配/释放入口）、`__nihao_set_allocator(alloc_fn, free_fn)`（重映射）。尺寸参数用 `long long`，使 NihaoC `i64` 签名精确匹配（避免 clang 的 size_t 有符号性报错）。
- **接入**：`emit_malloc` 的 `malloc(` → `__nihao_allocate(`；`emit_scope_frees` 的 `free((void*)` → `__nihao_release((void*)`；新增 `free` 内建派发 → `emit_free` 出 `__nihao_release(`（仅当 `free` 后跟 `(` 时，变量名 `free` 仍走外部符号）。于是**编译器生成的每次分配/释放都走当前分配器**，`set_allocator` 后自定义分配器与自定义 free 同时生效。
- **验证重映射生效**：`tests/alloc_remap.nc` 装一个计数分配器，两次 malloc → count=2，两次 free → count=0，证明自定义 alloc/free 均被调用；boot3/boot4 编译同程序结果一致。
- **FIXPOINT 安全**：boot.nc 自身 40 处 malloc 现出 `__nihao_allocate`，但 boot2/boot3 编译同一份 boot.nc → b3.c ≡ b4.c（确定性）。boot.nc 不自行调用 `free`（仅作为输出字符串），无额外影响。
验证：pos 73 / err 36 / selftest **18**（boot2/3/4 全 18/0，新增 `tests/alloc_remap.nc`）/ **FIXPOINT OK** / ASan 0（remap 程序 clang ASan 无内存错误）。
遗留：纯 NihaoC 形式的 `Allocator` 类型 + `use std` 仍待模块系统持久化重构（#5-B）。

### 2026-11-30 · #2 stderr 通道（引导安全实现）+ #3 alias 性能（实测 47×）

**#2 stderr**：ncc（自举参照编译器）没有 stderr 通道，boot.nc 不能直接调用（`stderr` 是数据符号，ncc 只对外部**函数**自动外链；新增 `eprint` 内建则需改 ncc——不动用户脏树，放弃）。引导安全落法：boot.nc 源码保持 `print("错误…")` 不变，**boot2 的 `emit_print` 在出码时分流**——格式串以「错误」开头（UTF-8 E9 94 99，`byte_eq` 判定，字面量 token 含引号故偏移 +1..+3）→ 产物出 `fprintf(stderr, …)`。效果：自举产物（boot3/boot4，即发布物）诊断走 stderr，与 ncc 对齐；boot2 本体（ncc 编的引导代）仍 stdout——自举一代滞后，属结构性。err.sh 合并 `2>&1` 判据不变，pos 语料无以「错误」开头的期望输出（已核），不抢用户 stdout。

**#3 alias 性能**：此前判断"过早优化"是**错的**——实测 `alias_resolve` 每次 code_of 兜底全令牌流扫描，boot.nc（几千个 fallback）编译 **19.2s**，绕过扫描仅 **0.44s**（占 97%）。修复（零新增全局）：`alias_precache()` 一次性预登记源内全部别名到 `gtn/gtk2`（gtk2≥100 为别名条目，值−100=目标码；`agg_find` 跳过 ≥100），`alias_resolve` 先 O(gnt) 查表；末尾登记**哨兵**（名字 token=gntk−1，真实别名名必 ≤gntk−3，gtk2=100 与真实条目 ≥101 双重不撞）——预扫后未命中即确定不存在，跳过扫描。踩坑两次：① 预扫曾放在 `pre_aggs` 之前，聚合表未登记导致 alias→struct 解析为 0 被哨兵锁死（selftest alias_type FAIL）→ 移到其后；② 测量期一次 `git checkout` 把未提交的 #2 一并回退，靠 b3.c 计数 grep 才逮住——已重补并全量复验。
结果：boot.nc 编译 **19.2s → 0.41s（47×）**；selfhost 全程同步大幅提速。
验证：pos 73 / err 36 / selftest **18**（boot2/3/4 全 18/0）/ LINKTEST OK / **FIXPOINT OK** / 产物 b3.c 含 11 处 `fprintf(stderr, "错误…`、boot3 诊断实测走 stderr。

### 2026-12-02 · #5-B：模块系统重构（令牌流拼接）+ 纯 NihaoC stdlib

**设计**：`use_module` 从"换缓冲+回滚符号表"改为**令牌流拼接**——模块源码追加到主源缓冲尾部、模块令牌（剔除 EOF）插入主令牌流当前位置、`st` 平移；新增 `expand_uses()` 预扫（在 `pre_aggs`/`emit_typedefs` 之前展开全部 `use`，嵌套 use 自然递归；已展开的 use 行标记为换行防二次拼接）。模块的类型定义/原型/符号与主源**同批预扫、同一缓冲**，`Allocator` 等类型对主源直接可见——修掉"内联模块符号不持久"的结构缺陷。另加 `stdlib/` 兜底搜索路径（BOOT_INC 找不到时试 `stdlib/<name>.nc`）。

**交付**：`stdlib/alloc.nc`（`Allocator` 记录类型 + `set_allocator`/`set_allocator_fn` + `allocate/release` + `system_allocator`）与 `stdlib/std.nc`（`use std` 入口）。demo 主源声明 `a Allocator`、装自定义计数分配器，`malloc/allocate/free/release` 全链路走自定义 → `cnt=2/cnt=0` ✓；boot3 编译同程序一致。

**排查揪出两个潜伏缺陷**：
1. **`emit_if` 条件解析**：条件以括号开头再接运算符（`if (a+b)*3+2 > 10`）提前停在 `)`，产出坏 C 且解析级联错位（自编译报"i32 当值用"即此连锁）。本次在拼接守卫里规避（先算入临时变量）；**emit_if 本体缺陷留作后续修复**。
2. **块内声明跨块使用**：`irhr/prhr` 声明在 `if` 块内、用在块外，boot2 生成的 C 按块作用域报 undeclared。提升到函数顶部。
另修：`release(x)` 与 `free(x)` 同等注销所有权（防双释放崩溃）；fp"无返回类型"（`void(void)`）在形参/返回/字段五站点统一按 hasret 出 `void`/`void*`。

验证：pos 73 / err 36 / selftest **19**（boot2/3/4 全 19/0，新增 `tests/nihao_stdlib.nc`）/ LINKTEST OK / **FIXPOINT OK** / boot.nc 编译保持 375ms / stderr 路由不受影响。

### 2026-12-02 · if/while 无定界括号方案 + if 表达式（用户指定语法方向）

按用户决策：if/while 条件**不再消费定界括号**——`emit_if`/`emit_while` 去掉 `need_p("(")`/`eat_rparen()`，条件即普通表达式，由表达式层自然解析到 `{` 为止（源码 `( )` 一律按分组括号）。根治 #5-B 记录的 emit_if 括号条件缺陷：`if (a + b) * 3 + 2 > 10 { }` 此前被截断成 `if (a + b) { *3 + 2 > 10;...`。

新增 **if 表达式**：`a = if cond { e1 } else { e2 }` → 出码 `(cond ? (e1) : (e2))`（三元式，可移植；曾实测 `({...})` 语句表达式可行，但三元更简）；支持 `else if` 链（嵌套三元）；要求 else 与单表达式分支，否则诊断。`expr_primary` 派发 `if` → `emit_ifexpr`。

排查记录：① `emit_while` 首轮只删 `eat_rparen` 漏删 `need_p("(")` → 条件仍截断（`while (a+b)*3 > n` 生成 `__is1 = (a + b); { 0 * 3 > n;...`），补删后修复；② 两个测试程序自身死循环（条件恒真）导致工具超时与巨量输出——循环用例必须先写收敛条件。

验证：pos 73 / err 36 / selftest **21**（boot2/3/4 全 21/0，新增 `tests/paren_cond.nc`、`tests/if_expr.nc`）/ LINKTEST OK / **FIXPOINT OK**（b3.c≡b4.c）。

## 4. 变更记录

- **selfhost-grammar 0.6（2026-12-02）**：if/while 无定界括号（根治 emit_if 括号条件缺陷）+ if 表达式（三元出码，支持 else if 链）。
- **selfhost-grammar 0.5（2026-12-02）**：#5-B 模块系统令牌流拼接 + `use std` 纯 NihaoC stdlib（alloc.nc）；修 release 注销、fp hasret 五站点；记录 emit_if 括号条件潜伏缺陷。

- **selfhost-grammar 0.4（2026-11-30）**：#2 产物诊断流改走 stderr（boot.nc 保持 print，boot2 出码按「错误」前缀分流）；#3 别名解析惰性缓存+预扫+哨兵（boot.nc 编译 47×）。

- **selfhost-grammar 0.3（2026-11-29）**：实现函数指针作形参/返回值（定义+原型两路，含链式调用与嵌套返回），消除静默错码；boot2 在函数指针可用性上超出 ncc。
- **selfhost-grammar 0.2（2026-11-29）**：实现 `link` 完整语法（出 `#pragma comment(lib,…)`，tcc 链接，`linktest.sh` 端到端回归）；从"待补齐"移出。
- **selfhost-grammar 0.1（2026-11-29）**：建立独立语法目录；移除 `linkas`（boot2 改为"已移除"诊断，仍命中 err 语料）；登记已领先项（通用别名、flow 自动释放、u64、类型名值位置诊断）。

## 5. 发布标签

| 标签 | 内容 |
|---|---|
| `v0.2.3-selfhost` | 首个预编译自举产物（boot4） |
| `v0.2.4-selfhost` | + `u64` 类型 |
| `v0.2.5-selfhost` | + flow 自动释放 |
| `v0.2.6-selfhost` | + flow 返回接收登记、提前 return 退出释放 |
| `v0.2.7-selfhost` | + 通用类型别名 |
| `v0.2.8-selfhost` | 移除 `linkas`、建立独立文档目录 |
| `v0.2.9-selfhost` | 实现 `link` 完整语法 |
| `v0.3.0-selfhost` | 函数指针作形参/返回值（含链式调用、嵌套返回），超出 ncc |
| `v0.3.1-selfhost` | #5-A：malloc/free 全走可重映射 stdlib 分配器（C-preamble） |
| `v0.3.2-selfhost` | #2 产物诊断走 stderr + #3 别名预扫缓存（编译 47×） |
| `v0.3.3-selfhost` | #5-B 模块令牌流拼接 + 纯 NihaoC stdlib（use std / Allocator / set_allocator） |
| `v0.3.4-selfhost` | if/while 无定界括号 + if 表达式（`a = if c {e1} else {e2}`） |
