module main
use stdio
use std
flow cnt i32 = 0
flow my_a(size i64) void { cnt = cnt + 1; return sys_alloc(size) }
func my_f(p void) { cnt = cnt - 1; sys_free(p) }
func main() {
    a Allocator
    a.name = "counting"
    a.alloc = my_a
    a.freef = my_f
    set_allocator(a)
    p void = allocate(24)
    q void = malloc(i8[8])
    print("cnt=%d\n", cnt)
    free(p)
    release(q)
    print("cnt=%d\n", cnt)
    puts("nihao stdlib ok")
}
