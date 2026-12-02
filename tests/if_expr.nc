module main
use stdio
func min2(a i32, b i32) i32 {
    m i32 = if a < b { a } else { b }
    return m
}
func main() {
    x i32 = 7
    y i32 = 3
    print("%d\n", min2(x, y))
    z i32 = if x > y { x * 10 } else if x == y { 0 } else { y - 1 }
    print("%d\n", z)
    print("%d\n", if 1 < 2 { 111 } else { 222 })
}
