package warcraft2

// 004b4730 projects toward the native footprint center or far edge, then returns
// Chebyshev distance truncated to u16. This is deliberately not a generic AABB distance.
native_approach_distance :: proc(x,y,anchor_x,anchor_y: i16,width,height: i16,structure: bool) -> u16 {
    px:=i32(anchor_x);py:=i32(anchor_y)
    if structure {
        hx:=i32(width)>>1;hy:=i32(height)>>1
        cx:=px+hx;cy:=py+hy
        if px<i32(x) {px=cx;if hx+cx<=i32(x) {px=cx+hx-i32((~width)&1)}}
        if py<i32(y) {py=cy;if hy+cy<=i32(y) {py=cy+hy-i32((~height)&1)}}
    }
    dx:=px-i32(x);dy:=py-i32(y)
    if dx<0 {dx=-dx};if dy<0 {dy=-dy}
    return u16(max(dx,dy))
}
