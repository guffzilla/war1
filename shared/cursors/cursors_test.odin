package cursors
import "core:testing"
import sdl "vendor:sdl3"
@(test)
indexed_cursor_bounds_and_transparency :: proc(t:^testing.T) {
 palette:[1024]u8;palette[4]=10;palette[5]=20;palette[6]=30;palette[7]=255
 valid:=[]u8{1,0,0,0,2,0,1,0,0,1}
 surface,point:=Indexed_Surface(valid,palette[:])
 testing.expect(t,surface!=nil && point==Point{1,0})
 if surface==nil {return};defer sdl.DestroySurface(surface)
 pixels:=cast([^]u8)surface.pixels
 testing.expect(t,pixels[3]==0 && pixels[4]==10 && pixels[5]==20 && pixels[6]==30 && pixels[7]==255)
 for length in 0..<len(valid) {s,_:=Indexed_Surface(valid[:length],palette[:]);testing.expect(t,s==nil)}
 invalid:=valid;invalid[0]=2;s,_:=Indexed_Surface(invalid,palette[:]);testing.expect(t,s==nil,"Hotspot must be inside bitmap")
}
@(test)
edge_directions_exclude_hud_and_outside_window :: proc(t:^testing.T) {
 testing.expect(t,Edge(330,0,330,0,1280,800)==7)
 testing.expect(t,Edge(1279,0,330,0,1280,800)==1)
 testing.expect(t,Edge(1279,799,330,0,1280,800)==3)
 testing.expect(t,Edge(330,799,330,0,1280,800)==5)
 testing.expect(t,Edge(500,1,330,0,1280,800)==0)
 testing.expect(t,Edge(500,799,330,0,1280,800)==4)
 testing.expect(t,Edge(330,400,330,0,1280,800)==6)
 testing.expect(t,Edge(1279,400,330,0,1280,800)==2)
 testing.expect(t,Edge(100,400,330,0,1280,800)==-1)
 testing.expect(t,Edge(-1,400,330,0,1280,800)==-1)
 testing.expect(t,Edge(1280,400,330,0,1280,800)==-1)
}
