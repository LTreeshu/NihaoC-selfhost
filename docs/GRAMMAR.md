# NihaoC-selfhost 语法设计说明

本文用散文 + 示例代码描述 **NihaoC-selfhost 自举编译器（boot2）方言** 的语法。
形式化产生式见同目录 `BNF.md`。演进路线与历史记录不在本文，分别见 `ROADMAP.md`、`JOURNAL.md`。

## 1. 设计取向

- **单趟直出**：token 化后直接产出 C（无 AST）。符号表仅记录「名字 / 类型码 / 维数 / 指向类型 / 可见性 / 状态」。
- **唯一后端 `ir-c`**：产物交宿主 tcc 链接 libc。
- **内存安全优先**：所有权模型宁可泄漏，绝不双释放 / 悬垂。

## 2. 词法

- **标识符**：`(字母|_)(字母|数字|_)*`。
- **字面量**：十进制、`0x` 十六进制、`0b` 二进制；浮点 `1.5`/`1e3`/`2.5E-2`；字符 `'a'`；字符串 `"..."`；布尔 `true`/`false`。整型字面量可带前缀 `+`/`-`。
- **转义**：`\n \t \r \0 \\ \' \"`。
- **语句终止**：换行、`;`、`#` 三者等价。
- **注释**：`//` 行注释、`/* */` 块注释。

```
flow n i32 = 0x1f        # 十六进制
flow m i32 = 0b1010      ; 二进制
flow f f64 = 2.5E-2      换行亦是终止符
flow s string = "hi\n"
```

## 3. 类型系统

### 3.1 基元类型

| 类型 | C 落位 | 说明 |
|---|---|---|
| `i8 i16 i32 i64` | int8_t…int64_t | 有符号整型 |
| `u8 u16 u32 u64` | uint8_t…/int64_t | `u64` 按 8 字节存为 int64_t |
| `f32 f64` | float / double | 浮点 |
| `fx32 fx64` | int32_t / int64_t | 定点小数点未定义，按同宽整型 |
| `char` | char | |
| `string` | char* | `char[]` 的关键字别名 |
| `bool` | int64_t | |
| `void` | void* | 通用指针；裸下标/切片为前端错误，须先 `.(T)` |

```
flow a i32 = 10
flow b u64 = 18446744073709551615
flow c bool = true
flow d string = "nihao"
flow p void = malloc(i8[64])     // 通用指针承载堆地址
```

### 3.2 聚合类型

`Name struct { 字段… }`、`Name union { 字段… }`、`Name enum { 变体… }`。

- **字段分隔**：struct/union 成员只用空白/换行分隔，**不写逗号**；enum 变体允许逗号。
- **位域**：`flag u8:1`（声明序位布局，`bitoffsetof` 取位偏移）。
- **成员默认值**：`port i32 = 80`，声明该类型且初值省略该成员时取默认。
- **枚举显式值**：`RED = 5`。

```
Point struct {
    x i32
    y i32
}

Flags struct {
    enabled u8:1
    mode    u8:3
}

Color enum {
    RED = 5, GREEN, BLUE
}

flow pt Point = { 3, 4 }
flow cf Color = GREEN
```

### 3.3 数组 / 指针 / 别名

- 数组 `T[N]`；维度规范化：`[]`→`[8]`、`[N..]`/`[..N]`/`[N...]`/`[...]`→按容量（默认 8）。
- 多维 `i32[2][3]`；指针数组 `void[n]`、多维 `void[n][m]`。
- 函数指针类型 `void(参数类型列表) [返回类型]`，可赋值、可调用、可作形参/返回值（见 §7）。
- **类型别名** `alias X = T`：X 可用于声明、形参、字段、`sizeof`、`.(X)`、数组元素；支持链式 `alias B = A`。

```
alias Word = u16
Alias struct { name string }
alias Named = Alias

flow arr i32[4] = { 1, 2, 3, 4 }
flow grid i32[2][3]
flow w Word = 65535
flow nm Named = { "x" }
```

## 4. 程序结构（顶层）

| 构造 | 说明 |
|---|---|
| `module 名` | 记录/跳过 |
| `use 名{.名}` | 令牌流拼接内联（#5-B）：模块的类型/函数/符号与主源同批预扫、持久可见；找不到（如 stdio）当空导入。`use std` 引入 stdlib 分配器门面 |
| `func` 函数定义 | 见 §7 |
| `struct`/`union`/`enum` | 见 §3.2 |
| `alias` | 见 §3.3 |
| 全局 `var/const/static/flow` 标量 | 全局数组/聚合不支持（地址存 i64 取回） |
| `cooking { … }` | 编译期常量、宏式编译期函数、`static_assert` |
| `static_assert(expr,"msg")` | 编译期断言 |
| `[[attr]]` | `local/inline/weak/used/unused/export`，含 `[[export "名"]]` |
| `link "lib" [as] 名` | 出 `#pragma comment(lib,"lib")`，tcc 据此链接 |

```
module app
use stdio
link "user32"

cooking {
    const limit i32 = 100
    static_assert(limit > 0, "limit must be positive")
}

[[inline]] func helper() i32 { return 1 }
```

## 5. 表达式

**优先级（高→低）**：后缀 → 一元 → `* / %` → `+ -` → 移位 → 关系 → 相等 → `&` → `^` → `|` → `&&` → `||` → 三元 → 赋值。

- **一元**：`- ! ~ &`（取地址）、前缀 `++ --`。
- **后缀链**（可任意位置接续）：
  - 调用 `f(a, b)`；
  - 下标 `a[i]`、空下标 `p[]`（= 省略类型的 `p.()` 一层解引用）；
  - 切片 `a[lo..hi]`（读为元素指针；`T buf[N] = a[lo..hi]` memcpy；写 `a[lo..hi] = {…}` / `= "str"`；`len(slice)` 按 `hi-lo` 常量折叠）；
  - 成员 `.`、指针成员 `->`；
  - 解引用 `.()` / `.(T)` / `.(T[N])`（按符号表推断指向类型；带可见性检查，`.(T)` 另做编译期宽度越界检查）。
- **赋值/复合赋值**：`=` `+= -= *= /= %= &= |= ^= <<= >>=`。
- **三元**：`cond ? a : b`。
- **if 表达式**：`if cond { e1 } else { e2 }` 可作为值，出码 `(cond ? (e1) : (e2))`；支持 `else if` 链（嵌套三元）；**必须有 else**，分支须为单表达式，否则诊断。语句形态的 if 不受限（多语句块）。
- **聚合初值**：位置式 `{3, 4}`、指定式 `{ .port = 8080 }`、混写；数组/多维嵌套花括号。
- **隐式声明**（语句位置 `x = rhs`，同时完成声明）：字面量取字面量类型、`&x` 取指向 x 的指针、`a[lo..hi]` 取元素指针并记长度、`obj.member` 取成员类型、`f(...)` 取被调返回类型。

```
flow p Point = { 1, 2 }
flow q Point = p          // 结构体按值复制
flow v i32 = p.x + p.y
flow ref i32 = &v         // 取地址
flow d i32 = ref.()       // 解引用
flow sel i32 = v > 0 ? 1 : 0

flow buf i8[8] = malloc(i8[8])
buf[0] = 65
buf[1..3] = { 1, 2 }      // 切片写
flow sl void = buf[0..4]  // 切片读为元素指针
print("%d\n", len(sl))

flow pp void = malloc(Point)
pp.(Point).x = 9          // .(T) 解引用后取成员
```

### 内置名

不参与用户作用域遮蔽的内置名：`sizeof typeof alignof offsetof bitoffsetof holdof structof unionof visof len malloc print`，以及可见性枚举 `_const _flow _static _var _undef`。

- `print`：首实参为字符串字面量 → 格式化输出（不自动换行）；否则按整数打印并换行。
- `typeof(T)` 等价 `sizeof(T)`。

```
print("%d\n", sizeof(i32))
print("%d\n", offsetof(Point, y))
print("%d\n", visof(p))
```

## 6. 语句

`if / else if / else`、`while`（if/while 条件为**普通表达式，解析到 `{` 为止**，无定界括号——源码中的 `( )` 按分组括号处理，`if (a + b) * 3 > 10 { }` 合法）、`do <expr> <block>`（条件在块**外先**求值，非 C 的 do-while，`do` 内不支持 `is`）、`for <init>; <cond>; <step> <block>`（init 可声明、step 任意表达式）、`switch/case/default`（各 case 不向下穿透，自动补 `break`）、`break`、`continue`、`goto 标签` / `标签:`（函数内唯一，前后定义均可）、`return [expr]`（含 `return {a,b}` 复合返回）、块语句、表达式语句、空语句。

```
if v > 0 { puts("pos") } else if v < 0 { puts("neg") } else { puts("zero") }

while i < 10 { i += 1 }

do i > 0 { print(i); i -= 1 }

for i = 0; i < 3; i += 1 { print(i) }

switch color {
    case RED:   puts("red")
    case GREEN: puts("green")
    default:    puts("other")
}

goto done
...
done:
```

### `is` 模式匹配

仅用于 `while` 循环体（块形式），多分支按源码序首匹配即止。匹配对象是 `while` 条件表达式的值。合法模式：`_` 通配、整数字面量（含正负）、闭区间 `lo..hi`、枚举变体、可见性枚举、`<标识符>`（按值比较，不引入新绑定）。循环体外写 `is`、`do` 体内写 `is` 均为编译期错误。

```
while code {
    is _ { puts("any") }
    is 0..9 { puts("digit") }
    is RED { puts("red") }
}
```

## 7. 函数

```
[[attr]] <返回属性> 名 ( [形参] ) [返回类型] { 体 }
返回属性 ::= func | flow | static | const
形参     ::= [形参属性] 名 类型 ; 形参属性 ::= func|flow|static|const|var
```

- 无返回值 / 返回非指针 → `func`；返回 `void` 指针按存储期选 `flow`（动态，调用方拥有）/`static`/`const`。
- 调用方接收规则由可见性矩阵（§8.2）判定。
- 互递归支持（原型预登记）。
- 函数体 `{` 与签名同行或换行均可。

```
func add(a i32, b i32) i32 { return a + b }

flow make() void {             // 返回属性 flow 取代 func（不写 "flow func"）
    flow p void = malloc(i8[16])
    return p                   // 裸标识符返回 → 所有权移交调用方
}

func apply(a i32[], n i32) i32 {   // 数组形参按指针衰减
    flow s i32 = 0
    for i = 0; i < n; i += 1 { s += a[i] }
    return s
}
```

### 函数指针作形参 / 返回值

函数指针类型 `void(参数类型列表) [返回类型]` 既可用于形参，也可用于返回值（返回属性 `flow` 的函数返回堆/动态指针）。

```
func twice(x i32) i32 { return x * 2 }
func thrice(x i32) i32 { return x * 3 }

// 形参是函数指针：C 出 int32_t (*fp)(int32_t)
func callit(fp void(i32) i32, v i32) i32 { return fp(v) }

// 返回值是函数指针：C 出 int32_t (*pick(int32_t))(int32_t)
flow pick(which i32) void(i32) i32 {
    if which == 0 { return twice }
    return thrice
}

func main() {
    print("%d\n", callit(twice, 50))      // 100
    f void(i32) i32 = pick(1)
    print("%d\n", f(10))                  // 30
    print("%d\n", pick(0)(10))            // 20（链式调用返回的函数指针）
}
```


## 8. 可见性系统与内存管理

### 8.1 每符号状态机（`gstate`）

| 状态 | 含义 |
|---|---|
| 0 | 干净 |
| 1 | 冻结（借用中，不可读写） |
| 2 | 失效（所有权已转移） |
| 3 | 拥有堆块（块/函数退出自动 `free`） |
| 4 | 冻结且拥有（借用冻结，解冻恢复 3） |

### 8.2 可见性/所有权传递矩阵（4×4）

| 源 \ 目标 | const | static | flow | var |
|---|---|---|---|---|
| const | 允许 | 禁止 | 禁止 | 禁止 |
| static | 允许 | 允许 | 禁止 | 禁止 |
| flow | 允许(冻结→4) | 禁止 | 允许(失效→2, 接管 3) | 允许(冻结→4) |
| var | 允许(冻结) | 禁止 | 禁止 | 允许(冻结) |

- 冻结的源不可转交所有权（`flow→flow` 时报错）。
- 转移语句内源仍可作右值；失效自**下一条语句**起生效。

### 8.3 自动释放（flow）

| 右值形态 | 退出是否 free |
|---|---|
| `malloc(T)` 等堆分配 | free |
| `flow` 返回值的接收方（显式/隐式） | free（被调方 `return p` 移交，不 free） |
| 字符串字面量 / `&x` / 聚合初值 | 不 free |
| 已把所有权转移出去的源 | 不 free（接收方 free，防双释放） |

- **块/函数退出**：对区间内状态 3 的符号生成 `__nihao_release((void*)x)`（块退出清状态；`return` 路径不清，保证每条运行路径恰释放一次）。
- **提前 return**：把 return 重构为 `{ T __nrv = (expr); __nihao_release(...); return __nrv; }`——先求值后释放，杜绝 `return p.(T)` 的 UAF。
- **整变量重绑定** `p = rhs`：按新右值重判来源；非 malloc → 不再 release。
- **显式 `free(x)`**：注销所有权，防退出双释放；出码走 `__nihao_release(x)`。

### 8.4 stdlib 分配器层（可重映射）

所有堆分配/释放统一走一个分配器层（运行时 preamble 提供），默认为 C `malloc/free`，可整体重映射为自定义分配器：

| 入口 | 作用 |
|---|---|
| `__nihao_allocate(long long n)` | 分配 n 字节，走当前分配器；`malloc(T[size])` 编译为它 |
| `__nihao_release(void* p)` | 释放，走当前分配器的 free；自动释放与显式 `free(x)` 都走它 |
| `__nihao_set_allocator(alloc_fn, free_fn)` | 重映射：装入自定义 `(long long)->void*` 与 `(void*)->void` |
| `__nihao_sys_alloc / __nihao_sys_free` | 默认（C malloc/free），自定义分配器可委托它 |

```
flow alloc_count i32 = 0
flow my_alloc(size i64) void { alloc_count = alloc_count + 1; return __nihao_sys_alloc(size) }
func my_free(p void) { alloc_count = alloc_count - 1; __nihao_sys_free(p) }
func main() {
    __nihao_set_allocator(my_alloc, my_free)   // 之后 malloc/free 都走计数分配器
    flow p void = malloc(i8[32])               // → __nihao_allocate(32) → my_alloc
    free(p)                                    // → __nihao_release(p) → my_free
}
```

> 尺寸参数用 `long long`，与 NihaoC `i64` 精确匹配。**#5-B** 起另有纯 NihaoC 门面：`use std` 引入 `stdlib/alloc.nc` 的 `Allocator` 记录类型与 `set_allocator(al)` / `allocate` / `release`：

```
use std
func main() {
    a Allocator
    a.name = "arena"
    a.alloc = my_a
    a.freef = my_f
    set_allocator(a)   // 之后 malloc/free 均走 my_a/my_f
    flow p void = allocate(64)
    release(p)
}
```


```
func demo() {
    flow p void = malloc(i8[32])   // 状态 3
    p[0] = 1
    // 块退出自动 free((void*)p)
}

func explicit() {
    flow q void = malloc(i8[8])
    free(q)                        // 显式释放 → 注销所有权，退出不重复 free
}
```

## 9. 与 C 的互操作 / 平台约束

- 未知标识符 → 外部符号（`fopen/fread/fwrite/fclose/getenv` 等直连 libc）。
- 全局只能放标量；大缓冲走 `malloc`（栈帧上限约 6000 字节）。
- 数组形参一维可用（原型按指针衰减）。

```
flow f void = fopen("in.txt", "rb")   // fopen 作为外部 libc 符号
```
