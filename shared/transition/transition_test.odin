package transition

import "core:testing"

@(test)
centered_across_viewport_sizes :: proc(t: ^testing.T) {
 sizes:=[4][2]f32{{1280,720},{640,360},{1920,1080},{1280,800}}
 for size in sizes {
  b:=Bounds(size[0],size[1],1280,800)
  testing.expect(t,b.x+b.w/2==size[0]/2 && b.y+b.h/2==size[1]/2)
  testing.expect(t,b.x>=0 && b.y>=0 && b.x+b.w<=size[0] && b.y+b.h<=size[1])
 }
}
