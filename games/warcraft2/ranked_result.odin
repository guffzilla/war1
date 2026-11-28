package warcraft2

import "core:fmt"
import network "../../shared/network"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

ranked_text :: proc(renderer: ^sdl.Renderer,font: ^ttf.Font,text: string,cx,y,scale: f32,color: sdl.Color) {
 label:=frontend_label_create(renderer,font,text,color);defer frontend_label_destroy(&label)
 if label.texture!=nil {rect:=sdl.FRect{cx-label.w*scale/2,y,label.w*scale,label.h*scale};_=sdl.RenderTexture(renderer,label.texture,nil,&rect)}
}

draw_ranked_result :: proc(renderer: ^sdl.Renderer,hud: ^Game_Hud) {
 a:=&online_rating_animation
 if !online_active || online_seat>=8 || a.status==0 || !online_state.lobby.finished {return}
 font:=hud.font;title_font:=hud.ranked_title_font;value_font:=hud.ranked_value_font
 if title_font==nil {title_font=font};if value_font==nil {value_font=font}
 _=sdl.SetRenderDrawBlendMode(renderer,sdl.BLENDMODE_BLEND)
 _=sdl.SetRenderDrawColor(renderer,4,8,14,190);_=sdl.RenderFillRect(renderer,&sdl.FRect{0,0,1280,800})
 _=sdl.SetRenderDrawColor(renderer,13,20,28,245);_=sdl.RenderFillRect(renderer,&sdl.FRect{365,160,550,440})
 _=sdl.SetRenderDrawColor(renderer,143,117,66,255);_=sdl.RenderRect(renderer,&sdl.FRect{365,160,550,440})
 _=sdl.SetRenderDrawColor(renderer,68,61,43,255);_=sdl.RenderRect(renderer,&sdl.FRect{372,167,536,426})
 // A restrained gold crest and rails keep the presentation in the game's
 // palette while the animated rating remains the focal point.
 _=sdl.SetRenderDrawColor(renderer,99,80,47,255)
 _=sdl.RenderFillRect(renderer,&sdl.FRect{400,252,160,2});_=sdl.RenderFillRect(renderer,&sdl.FRect{720,252,160,2})
 _=sdl.RenderFillRect(renderer,&sdl.FRect{638,174,4,12});_=sdl.RenderFillRect(renderer,&sdl.FRect{634,178,12,4})
 title:="DRAW"
 if online_state.winner_team>=0 {title="VICTORY" if online_state.winner_team==int(online_state.lobby.players[online_seat].team) else "DEFEAT"}
 ranked_text(renderer,title_font,title,640,194,1,{242,220,170,255})
 ranked_text(renderer,font,"MAP RATING" if a.map_scoped else "RANKED RATING",640,278,1.4,{185,173,139,255})
 if a.status==1 {ranked_text(renderer,font,"Finalizing match result...",640,352,1.7,{226,214,185,255})
 } else if a.status!=2 {ranked_text(renderer,font,"Match void - rating unchanged" if a.status==3 else "Rating unavailable",640,352,1.6,{226,214,185,255})
 } else {
  value,progress:=network.ranked_animation_sample(a,sdl.GetTicks())
  ranked_text(renderer,value_font,fmt.tprintf("%d",value),590,322,1,{248,232,190,255})
  color:=sdl.Color{210,202,181,255};if a.delta>0 {color={110,221,152,255}} else if a.delta<0 {color={235,126,106,255}}
  sign:="+" if a.delta>0 else ""
  if progress>0.25 {ranked_text(renderer,font,fmt.tprintf("%s%d",sign,a.delta),750,350,2.2,color)}
  ranked_text(renderer,font,fmt.tprintf("%d  ->  %d",a.before,a.after),640,423,1.4,{177,171,155,255})
  _=sdl.SetRenderDrawColor(renderer,45,50,54,255);_=sdl.RenderFillRect(renderer,&sdl.FRect{450,478,380,8})
  _=sdl.SetRenderDrawColor(renderer,color.r,color.g,color.b,255);_=sdl.RenderFillRect(renderer,&sdl.FRect{450,478,380*progress,8})
  if progress>0 && progress<1 {
   _=sdl.SetRenderDrawColor(renderer,245,227,173,220)
   _=sdl.RenderFillRect(renderer,&sdl.FRect{450+380*progress-3,472,6,20})
   elapsed:=sdl.GetTicks()-a.started
   for spark in 0..<8 {
    phase:=f32((elapsed+u64(spark*179))%850)/850
    sx:=450+380*progress-f32((spark*23)%75)
    sy:=476-phase*f32(18+(spark%3)*9)
    if sx>=450 {alpha:=u8(180*(1-phase));_=sdl.SetRenderDrawColor(renderer,245,209,120,alpha);_=sdl.RenderFillRect(renderer,&sdl.FRect{sx,sy,3,3})}
   }
  }
 }
 ranked_text(renderer,font,"Press Esc to return",640,545,1.2,{165,164,157,255})
 _=sdl.SetRenderDrawBlendMode(renderer,sdl.BLENDMODE_NONE)
}
