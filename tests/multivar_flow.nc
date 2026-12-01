module main
use stdio
func mk() flow void { return malloc(i8[16]) }
func main() {
    var {a=malloc(i8[8]), b=malloc(i8[8]), c=mk()} void
    a.(i8[8])[0] = 1
    b.(i8[8])[0] = 2
    c.(i8[16])[0] = 3
    print("%d\n", a.(i8[8])[0] + b.(i8[8])[0] + c.(i8[16])[0])
}
