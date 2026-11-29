module main
use stdio
func inc(x i32) i32 { return x + 1 }
func dbl(x i32) i32 { return x * 2 }
func thrice(x i32) i32 { return x * 3 }
flow pick(which i32) void(i32) i32 {
    if which == 0 { return inc }
    if which == 1 { return dbl }
    return thrice
}
func main() {
    f void(i32) i32 = pick(2)
    print("%d\n", f(10))
    print("%d\n", pick(1)(10))
    print("%d\n", pick(0)(41))
}
