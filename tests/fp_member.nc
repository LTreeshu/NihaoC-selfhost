module main
use stdio
func twice(x i32) i32 { return x * 2 }
func plus5(x i32) i32 { return x + 5 }
Box struct {
    tag i32
    run void(i32) i32
    step void(i32) i32
}
func main() {
    b Box
    b.tag = 9
    b.run = twice
    b.step = plus5
    print("%d\n", b.tag)
    print("%d\n", b.run(20))
    print("%d\n", b.step(20))
}
