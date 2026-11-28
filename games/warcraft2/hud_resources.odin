package warcraft2

import "core:fmt"
import sdl "vendor:sdl3"

Hud_Food_Count :: Native_Food_Count

// 004b52d0 counts every non-building in FoodA. Ready kinds 55/56/57
// contribute to FoodB instead (008c0b80), so the HUD subtracts them.
// 004b50e0 adds four capacity per completed Farm; 004b5160 adds one
// for Town Hall/Keep/Castle. 0052f5f0 caps the displayed capacity at 200.
hud_food_contribution :: native_food_contribution

hud_food_for_match :: proc(m:^Match_State,owner:int) -> Hud_Food_Count {
 result:=native_food_for_match(m,owner)
 result.capacity=min(result.capacity,200)
 return result
}

hud_resource_rect :: proc(alignment,slot:int) -> sdl.FRect {
 // Native cells have width 300/4 and a fourteen-pixel icon. The existing
 // 1280-wide game canvas uses a 4/3 presentation scale for this strip.
 width:f32=400
 x:=f32(HUD_WIDTH)+(f32(1280-HUD_WIDTH)-width)/2
 if alignment==0 {x=HUD_WIDTH} else if alignment==2 {x=1280-width}
 return {x+f32(slot)*100,0,100,24}
}

hud_resource_amount :: proc(value:int,locale:map[string]string) -> string {
 // 0052ce20 uses the installed hud_resource_tons string at one million.
 if value>=1_000_000 {return frontend_locale_text(locale,"hud_resource_tons","*TONS*")}
 return fmt.tprintf("%d",value)
}

hud_resource_strip_draw :: proc(renderer:^sdl.Renderer,hud:^Game_Hud,world:^Pud,owner:int,hd:bool,food:Hud_Food_Count) {
 if owner<0 || owner>=len(world.player_resources) {return}
 resources:=world.player_resources[owner]
 values:=[3]int{resources.gold,resources.lumber,resources.oil}
 preferred:=1 if hd else 0
 atlas:=hud.widgets[preferred]
 if atlas.texture==nil {atlas=hud.widgets[0]}
 white:=sdl.Color{242,242,242,255}
 for slot in 0..<4 {
  rect:=hud_resource_rect(hud.preferences.resource_alignment,slot)
  hud_fill(renderer,rect.x,rect.y,rect.w,rect.h,0,0,0,255)
  icon:=slot if slot<3 else 4
  frontend_draw_sprite(renderer,atlas,fmt.tprintf("icons_%d",icon),rect.x,rect.y,18.667,18.667)
  x:=rect.x+21.333
  if slot<3 {hud_text_draw(renderer,hud.resource_font,&hud.text[slot],hud_resource_amount(values[slot],hud.locale),x,0,white)}
  else {
   // 0052d220 colors only the used count when it exceeds capacity.
   color:=sdl.Color{252,0,0,255} if food.used>food.capacity else white
   hud_text_draw(renderer,hud.resource_font,&hud.text[3],fmt.tprintf("%d",food.used),x,0,color)
   hud_text_draw(renderer,hud.resource_font,&hud.text[35],fmt.tprintf("/%d",food.capacity),x+hud.text[3].w,0,white)
  }
 }
}
