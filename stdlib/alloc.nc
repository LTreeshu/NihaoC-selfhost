// stdlib/alloc.nc —— selfhost 标准库：可重映射分配器（纯 NihaoC 层，#5-B）
//
// 底层机制（__nihao_sys_alloc / __nihao_set_allocator / __nihao_allocate / __nihao_release）
// 由 boot2 的 C preamble 提供，#5-A 已把 malloc/free 与自动释放全部接入。
// 本文件提供 NihaoC 类型化的门面：Allocator 记录 + set_allocator + allocate/release。
// 引入：源码顶部 `use std`（boot2 依次试 BOOT_INC 与 stdlib/ 目录）。

Allocator struct {
    name  string
    alloc void(i64) void       // (size)->ptr
    freef void(void)           // (ptr)->void
}

// 默认系统分配器（转调 C 运行时）
flow sys_alloc(size i64) void { return __nihao_sys_alloc(size) }
func sys_free(p void) { __nihao_sys_free(p) }

// 类型化重映射入口
func set_allocator(al Allocator) { __nihao_set_allocator(al.alloc, al.freef) }
func set_allocator_fn(a void(i64) void, f void(void)) { __nihao_set_allocator(a, f) }

// NihaoC 层分配/释放（走当前分配器；flow 返回，调用方拥有）
flow allocate(size i64) void { return __nihao_allocate(size) }
func release(p void) { __nihao_release(p) }

// 系统分配器快照（用于恢复默认）
func system_allocator() Allocator {
    d Allocator
    d.name = "system"
    d.alloc = sys_alloc
    d.freef = sys_free
    return d
}
