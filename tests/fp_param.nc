module main
use stdio
func twice(x i32) i32 { return x * 2 }
func plus3(x i32) i32 { return x + 3 }
func callit(fp void(i32) i32, v i32) i32 { return fp(v) }
func main() {
    print("%d\n", callit(twice, 50))
    print("%d\n", callit(plus3, 7))
}
