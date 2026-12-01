module main
use stdio
flow alloc_count i32 = 0
flow my_alloc(size i64) void {
    alloc_count = alloc_count + 1
    return __nihao_sys_alloc(size)
}
func my_free(p void) { alloc_count = alloc_count - 1; __nihao_sys_free(p) }
func main() {
    __nihao_set_allocator(my_alloc, my_free)
    p void = malloc(i8[32])
    q void = malloc(i8[16])
    print("count=%d\n", alloc_count)
    free(p)
    free(q)
    print("count=%d\n", alloc_count)
    puts("remap ok")
}
