module main
use stdio
func main() {
    a i32 = 2
    b i32 = 3
    if (a + b) * 3 + 2 > 10 { puts("paren-cond ok") } else { puts("bad") }
    n i32 = 0
    while (a + b) * 3 > n { n = n + 30 }
    print("%d\n", n)
    if (a > b) { puts("bad2") } else { puts("else ok") }
}
