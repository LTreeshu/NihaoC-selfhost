# NihaoC-selfhost 语法设计文档（独立演进）

本目录是 **NihaoC-selfhost 自举编译器（boot2）自己的语法规范**，独立于参照语言仓库
`NihaoC/docs/`（那是上游 ncc 的 `BNF.md` / `Chinese.md` 规范）演进。

## 为什么独立

- 上游 `NihaoC/docs/BNF.md` 描述"语言应当是什么"，由 ncc 团队维护；
- selfhost 方言在演进中已经**领先上游**（通用类型别名、flow 自动释放、u64 等 ncc 未实现），
  也会**主动裁剪**上游特性（本方言移除 `linkas`）；
- 因此 selfhost 需要一份**自己拥有、自己演进**的语法基线，而非每次跟随上游文档。

本目录的语法文档以 boot2 源码 `boot2/boot.nc` 的**实际行为**为准。

## 文档分工

每份文件职责单一，互不夹杂：

| 文件 | 内容 | 不含 |
|---|---|---|
| `BNF.md` | selfhost 方言 BNF 产生式（词法/类型/声明/表达式/语句/函数/编译期/可见性内存管理） | 状态、日期、路线 |
| `GRAMMAR.md` | 语法设计说明（散文式）+ 示例代码：每类构造的说明与可运行片段 | 待补齐、改进建议、历史 |
| `ROADMAP.md` | **路线**：阶段规划（S1–S4）、待补齐语法能力、改进建议、下一轮 | 语法定义、历史 |
| `JOURNAL.md` | **记忆**：基线快照、S4 各轮开发日志、与上游差异登记、变更记录、发布标签 | 语法定义、路线 |

## 差异登记约定

- 任何"领先上游"或"裁剪上游"的语法决定，先更新 `BNF.md` / `GRAMMAR.md`，并把这次变更追加到
  `JOURNAL.md`（差异登记表 + 变更记录），再改 boot2；
- boot2 改动必须同时过：pos 73 / err 36 / selftest / 自举 FIXPOINT / ASan，再刷新
  `prebuilt/nihao-selfhost.exe` 并打 `vX.Y.Z-selfhost` tag。

## 构建与测试的组织

- **`nob.nc`（语言原生驱动）**：效仿 nob.c 的"把构建写成程序"思路，用 **NihaoC 语言本身**编写构建/测试驱动，
  经 `system()` 调用 ncc 与各 .sh 脚本，编排 build/test/quick/all/fixpoint。自举意义：`nob.nc` 可由 boot2 编译，
  **也可由自举产物 boot3 编译**（已验证）——即"编译器编出的程序反过来构建测试编译器自身"。
- **单一入口：`./all.sh`**（仓库根，shell 版等价驱动）——有序跑：ncc 构建 boot1/boot2 → check/coverage/err/selftest/linktest →（默认含）selfhost 自举闭环；`--quick` 跳过自举、`--asan`/`--cross` 追加。脚本本身是单一真源。
- **为什么不用 xmake 编排**：本机 xmake(v3.0.9+HEAD, mingw) 的 target `on_build` 沙箱**不能执行外部命令**（实测 `os.run`/`os.execv`/`os.iorun` 为 no-op，`os.getcwd`/`pcall` 皆 nil）。故用 shell（all.sh）或 NihaoC 程序（nob.nc）驱动。结论与排错细节见 `JOURNAL.md`。
- **ncc 自身仍用 xmake** 构建（原生 C 编译，走 xmake 工具链，不经 `on_build`，不受此限）。
