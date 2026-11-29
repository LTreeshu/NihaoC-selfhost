# NihaoC-selfhost 方言 BNF（独立演进）

> **本文件是 NihaoC-selfhost 自举编译器（boot2）自己的语法定义**，独立于参照语言仓库 `NihaoC/docs/BNF.md`（v2.11）演进。
> 参照 BNF 是"上游语言规范"；本 BNF 是"selfhost 方言实际接受/计划的语法"。两者可有差异：
> selfhost 已**领先**（通用类型别名、flow 自动释放、u64 等）也已**裁剪**（本方言移除 `linkas`，见下）。
> 基线：boot2 由 ncc v0.2.3 构建；boot2→boot3→boot4 达 byte-exact FIXPOINT；pos 73 / err 36 / selftest 12 / ASan 0。
> 版本：selfhost-grammar 0.1（2026-11-29）。

## 0. 与上游 BNF 的差异摘要

| 项 | 上游 BNF.md | selfhost 方言（本文件） |
|---|---|---|
| `linkas` | §2.1 顶层产生式（2.0 待落地） | **移除**：不再是语法的一部分；写下即诊断"已移除" |
| `link` | §2.1 | **已实现**：`link "NAME" [as] alias` → 产物出 `#pragma comment(lib,"NAME")`，tcc 据此链接（已端到端验证） |
| 通用类型别名 | §2.2 | **已实现**（上游 ncc 反而拒绝） |
| flow 自动释放 | §11.1/§12.1（上游未落地） | **已实现** |
| `u64` | §3 | **已实现**（按 int64_t 存储） |

## 1. 词法

```
<identifier>      ::= ( <letter> | "_" ) { <letter> | <digit> | "_" }
<keyword>         ::= <grammar-keyword> | <primitive-type> | <visibility-enum>
<grammar-keyword> ::= "module" | "use" | "link" | "func" | "struct" | "union" | "enum"
                    | "alias" | "if" | "else" | "switch" | "case" | "default"
                    | "for" | "do" | "while" | "is" | "break" | "continue"
                    | "goto" | "return" | "cooking" | "static_assert"
                    | "sizeof" | "typeof" | "alignof" | "offsetof" | "bitoffsetof"
                    | "holdof" | "structof" | "unionof" | "visof" | "true" | "false"
                    | "const" | "flow" | "static" | "var"
(* 注：本方言不含 "linkas" 与 "import" 关键字；"align" 暂不纳入 *)
<visibility-enum> ::= "_undef" | "_const" | "_flow" | "_static" | "_var"
<int-literal>     ::= [ "+"|"-" ] <digit>+ | [ "+"|"-" ] "0x" <hex>+ | [ "+"|"-" ] "0b" ( "0"|"1" )+
<float-literal>   ::= [ "+"|"-" ] <digit>+ "." <digit>*
                    | [ "+"|"-" ] <digit>+ [ "." <digit>* ] ( "e"|"E" ) [ "+"|"-" ] <digit>+
<char-literal>    ::= "'" ( <printable> | "\" ( "n"|"t"|"r"|"0"|"\"|"'"|"\"" ) ) "'"
<string-literal>  ::= "\"" { <printable> | <escape-seq> } "\""
<operator>        ::= "+" "-" "*" "/" "%" "++" "--" "==" "!=" "<" ">" "<=" ">="
                    | "&&" "||" "!" "&" "|" "^" "~" "<<" ">>"
                    | "=" "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>="
                    | "->" "." ".(" "?" ":" "," ".."
<delimiter>       ::= "(" ")" "[" "]" "{" "}" ";" "\n" "#"
```

> 已移除记号（写下即诊断"已移除"）：`?=`、`?.`、`?(`、`=>`、`T*`、一元 `*p`、`linkas`。
> `#` 与 `;` 与换行等价，均为语句终止符。

## 2. 程序结构

```
<program>    ::= { <top-level> }
<top-level>  ::= <module-decl> | <use-decl> | <link-decl> | <alias-decl>
               | <type-decl> | <var-decl> | <func-decl>
               | <cooking-block> | <static-assert> | <attr> | <empty-stmt>
<module-decl>::= "module" <identifier>
<use-decl>   ::= "use" <identifier> { "." <identifier> }
<link-decl>  ::= "link" <string-literal> [ "as" ] <identifier>   (* 出 #pragma comment(lib,"名")，tcc 链接 *)
<attr>       ::= "[[" <attr-name> { "," <attr-name> } "]]"
<attr-name>  ::= "local" | "inline" | "weak" | "used" | "unused" | "export" [ <string-literal> ]
```

## 3. 类型

```
<type-name>       ::= <primitive-type> | <named-type> | <array-type> | <pointer-type>
                    | <function-ptr-type> | "(" <type-name> ")"
<primitive-type>  ::= "void" | "char" | "string" | "bool"
                    | "i8" | "i16" | "i32" | "i64" | "u8" | "u16" | "u32" | "u64"
                    | "f32" | "f64" | "fx32" | "fx64"
<named-type>      ::= <identifier>          (* struct/union/enum/alias 名 *)
<array-type>      ::= <type-name> "[" [ <array-size> ] "]"
<array-size>      ::= <int-literal> | <int-literal> ( ".." | "..." ) | ( ".." | "..." )
<pointer-type>    ::= "void" { "[" [ <array-size> ] "]" }
<function-ptr-type> ::= "void" "(" [ <param-type-list> ] ")" [ <type-name> ]
<alias-decl>      ::= "alias" <identifier> "=" <type-name>     (* 已实现：可用于声明/形参/字段/sizeof/.(T)/数组 *)
<type-decl>       ::= <identifier> "struct" "{" { <field-decl> } "}"
                    | <identifier> "union"  "{" { <field-decl> } "}"
                    | <identifier> "enum"   "{" { <enum-variant> } "}"
<field-decl>      ::= [ <var-attr> ] <identifier> <type-name> [ ":" <int-literal> ] [ "=" <expr> ]
<enum-variant>    ::= <identifier> [ "=" <int-literal> ]
```

## 4. 声明

```
<var-decl>  ::= [ <var-attr> ] <identifier> [ <type-name> ] [ "=" <expr> ]   (* 规范风格 *)
              | [ <var-attr> ] "{" <multi-init> { "," <multi-init> } "}" <type-name>   (* 多变量 *)
<var-attr>  ::= "const" | "flow" | "static" | "var"
<multi-init>::= <identifier> "=" <expr>
```
- 指针声明必须初始化（语言层无空指针字面量）。
- 隐式声明（语句位置 `x = rhs`）：按右值形态推类型（字面量 / `&x` / 切片 / 成员 / 调用）。

## 5. 表达式

```
<expr>            ::= <assignment-expr>
<assignment-expr> ::= <conditional-expr> | <unary-expr> <assign-op> <assignment-expr>
<assign-op>       ::= "=" | "+=" | "-=" | "*=" | "/=" | "%=" | "&=" | "|=" | "^=" | "<<=" | ">>="
<conditional-expr>::= <logical-or-expr> [ "?" <expr> ":" <expr> ]
<logical-or-expr> ::= <logical-and-expr> { "||" <logical-and-expr> }
<logical-and-expr>::= <bitwise-or-expr> { "&&" <bitwise-or-expr> }
<bitwise-or-expr> ::= <bitwise-xor-expr> { "|" <bitwise-xor-expr> }
<bitwise-xor-expr>::= <bitwise-and-expr> { "^" <bitwise-and-expr> }
<bitwise-and-expr>::= <equality-expr> { "&" <equality-expr> }
<equality-expr>   ::= <relational-expr> { ( "==" | "!=" ) <relational-expr> }
<relational-expr> ::= <shift-expr> { ( "<" | ">" | "<=" | ">=" ) <shift-expr> }
<shift-expr>      ::= <additive-expr> { ( "<<" | ">>" ) <additive-expr> }
<additive-expr>   ::= <multiplicative-expr> { ( "+" | "-" ) <multiplicative-expr> }
<multiplicative-expr> ::= <unary-expr> { ( "*" | "/" | "%" ) <unary-expr> }
<unary-expr>      ::= <postfix-expr> | ( "-" | "!" | "~" | "&" ) <unary-expr> | ( "++" | "--" ) <unary-expr>
<postfix-expr>    ::= <primary-expr> { <postfix-op> }
<postfix-op>      ::= "(" [ <expr> { "," <expr> } ] ")"
                    | "[" [ <expr> [ ".." <expr> ] ] "]"
                    | "." <identifier>
                    | "->" <identifier>
                    | ".(" [ <type-name> ] ")"
                    | "++" | "--"
<primary-expr>    ::= <int-literal> | <float-literal> | <char-literal> | <string-literal>
                    | "true" | "false" | <identifier> | <visibility-enum>
                    | <builtin-call> | <malloc-expr> | "(" <expr> ")" | <aggregate-init>
<aggregate-init>  ::= "{" [ <expr> { "," <expr> } ] "}" | "{" <designator> { "," <designator> } "}"
<designator>      ::= "." <identifier> "=" <expr>
<builtin-call>    ::= "sizeof" "(" <type-name> ")" | "typeof" "(" <type-name> ")"
                    | "alignof" "(" <type-name> ")" | "offsetof" "(" <type-name> "," <identifier> ")"
                    | "bitoffsetof" "(" <type-name> "," <identifier> ")"
                    | "holdof"|"structof"|"unionof" "(" <type-name> "," <identifier> "," <expr> ")"
                    | "visof" "(" <expr> ")" | "len" "(" <identifier> ")"
<malloc-expr>     ::= "malloc" "(" <type-name> [ "[" <int-literal> "]" ] ")"
```
- 优先级：后缀 → 一元 → `* / %` → `+ -` → 移位 → 关系 → 相等 → `&` → `^` → `|` → `&&` → `||` → 三元 → 赋值。
- 通用 `void` 指针裸下标/切片为前端错误，须先 `.(T)`。

## 6. 语句

```
<statement>   ::= <var-decl> | <assign-stmt> | <if-stmt> | <switch-stmt> | <loop-stmt>
                | <return-stmt> | <break-stmt> | <continue-stmt> | <goto-stmt>
                | <label-def> | <block-stmt> | <expr-stmt> | <empty-stmt>
<if-stmt>     ::= "if" <expr> <block-stmt> [ "else" ( <if-stmt> | <block-stmt> ) ]
<switch-stmt> ::= "switch" "(" <expr> ")" "{" { "case" <expr> ":" { <statement> } }
                                  [ "default" ":" { <statement> } ] "}"   (* 不向下穿透 *)
<loop-stmt>   ::= <for-stmt> | <while-stmt> | <do-stmt>
<for-stmt>    ::= "for" <for-init> ";" <expr> ";" <expr> <block-stmt>
<for-init>    ::= <identifier> "=" <expr> | <var-decl>
<while-stmt>  ::= "while" <expr> "{" { <statement> | <is-clause> } "}"
<do-stmt>     ::= "do" <expr> <block-stmt>          (* 条件先于块；do 内不支持 is *)
<is-clause>   ::= "is" <pattern> <block-stmt>       (* 仅 while 体；首匹配即止 *)
<pattern>     ::= "_" | <int-literal> | "-" <int-literal> | <int-literal> ".." <int-literal>
                | <enum-variant> | <visibility-enum> | <identifier>
<return-stmt> ::= "return" [ <expr> ]
<goto-stmt>   ::= "goto" <identifier>
<label-def>   ::= <identifier> ":"
<empty-stmt>  ::= ";" | "#"
```

## 7. 函数

```
<func-decl>    ::= [ <attr> ] <return-attr> <identifier> "(" [ <param-list> ] ")" [ <type-name> ] <func-body>
<return-attr>  ::= "func" | "flow" | "static" | "const"
<param-list>   ::= <param> { "," <param> }
<param>        ::= [ <var-attr> ] <identifier> <type-name>
<func-body>    ::= "{" { <statement> } "}"
```

## 8. 编译期

```
<cooking-block>::= "cooking" "{" { <cooking-item> } "}"
<cooking-item> ::= <var-decl> | <ct-func-def> | <ct-func-call> | <static-assert>
<ct-func-def>  ::= "const" <identifier> "(" <identifier> { "," <identifier> } ")" "=" <expr>
<static-assert>::= "static_assert" "(" <expr> "," <string-literal> ")"
```

## 9. 可见性与内存管理（本方言已实现，语义约束）

- 每符号状态机：`0 干净 / 1 冻结 / 2 失效 / 3 拥有堆块 / 4 冻结且拥有`。
- 传递矩阵（`const/static/flow/var` 4×4）：见 `GRAMMAR.md §8.2`。
- 自动释放：`malloc` 绑定 / flow 返回接收 → 块/函数退出 `free`；字面量/`&x`/聚合初值/已转移源 → 不释放；
  提前 return 先求值后释放；显式 `free` 注销；重绑定按新右值重判。

## 10. 已知未落地（相对本 BNF）

| 项 | 说明 |
|---|---|
| 函数指针作形参/返回 | `<function-ptr-type>` 仅支持局部变量，形参/返回未落地 |
| 运行时 `(ptr,len)` 切片 | `len(a[lo..hi])` 非字面量边界按规范为前端错误；运行时长度留后续 |
| struct/ADT 解构模式 | `<pattern>` 未含解构（上游亦留 2.0） |
| `align` 块 | 本方言暂不纳入 |
