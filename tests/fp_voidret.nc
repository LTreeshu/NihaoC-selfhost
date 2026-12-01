module main
use stdio
flow buf(x i32) void { return malloc(i8[64]) }
func main() {
    f void(i32) void = buf
    p void = f(1)
    p.(i8[64])[0] = 99
    print("%d\n", p.(i8[64])[0])
}
