module main
use stdio

/* 自举回归：通用类型别名（BNF §2.2/§3/§4）。此前 boot2 仅硬编码 Byte 一个特例，
 * 现 code_of 兜底走 alias_resolve 令牌扫描，支持标量/结构体/链式/sizeof/结构体数组。
 * ncc 侧这些写法全部报错——boot2 在别名可用性上已超出参照编译器。 */
P struct {
    a i32
    b i32
}
alias MyInt = i32
alias PP = P
alias Chain = MyInt

func main() {
    x MyInt = 7
    y Chain = 9
    p PP = {3, 4}
    arr PP[2]
    arr[0].a = 5
    arr[1].a = 6
    print("x=%d y=%d\n", x, y)
    print("p=%d sz=%d\n", p.a + p.b, sizeof(MyInt))
    print("arr=%d\n", arr[0].a + arr[1].a)
}
