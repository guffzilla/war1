package warcraft2

import "core:testing"
import sdl "vendor:sdl3"

@(test)
charcoal_is_consistent_across_graphics_modes :: proc(t: ^testing.T) {
    color:=native_player_color(5)
    testing.expect(t,color==Player_Color{128,128,144})
    top:=classic_player_shade(5,0,{40,40,60,255})
    testing.expect(t,top==sdl.Color{color.r,color.g,color.b,255})
    previous:=256
    for shade in 0..<4 {
        c:=classic_player_shade(5,shade,{})
        testing.expect(t,int(c.r)<previous && c.a==255,"Classic shades must retain their shading and opacity")
        previous=int(c.r)
    }
    original:=sdl.Color{164,0,0,255}
    testing.expect(t,classic_player_shade(0,0,original)==original)
    testing.expect(t,native_player_color(6)==Player_Color{224,224,224},"White must stay distinct from charcoal")
}
