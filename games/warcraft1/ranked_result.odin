package warcraft1

import "core:fmt"
import network "../../shared/network"
import sdl "vendor:sdl3"

// The original scoreboard stays visible; ranked feedback sits in its unused
// upper-left area so the familiar victory and statistics remain readable.
draw_ranked_result :: proc(r: ^sdl.Renderer) {
 a:=&online_rating_animation
 if !online_enabled || online_observer || a.status==0 {return}
 online_panel(r,48,34,412,218)
 set_color(r,185,150,82);fill(r,64,53,380,2)
 set_color(r,225,205,158)
 _=draw_font_object(r,body_text,76,69,"MAP RATING" if a.map_scoped else "RANKED RATING")
 if a.status==1 {_=draw_font_object(r,body_text,76,132,"Finalizing match result...");return}
 if a.status!=2 {_=draw_font_object(r,body_text,76,132,"Match void - rating unchanged" if a.status==3 else "Rating unavailable");return}
 value,progress:=network.ranked_animation_sample(a,sdl.GetTicks())
 set_color(r,249,231,186)
 _=draw_font_object(r,menu_text,76,103,fmt.tprintf("%d",value))
 if a.delta>0 {set_color(r,112,220,150)} else if a.delta<0 {set_color(r,235,122,103)} else {set_color(r,210,202,181)}
 sign:="+" if a.delta>0 else ""
 if progress>0.25 {_=draw_font_object(r,menu_text,265,103,fmt.tprintf("%s%d",sign,a.delta))}
 set_color(r,173,166,147);_=draw_font_object(r,body_text,76,163,fmt.tprintf("%d  ->  %d",a.before,a.after))
 set_color(r,45,50,55);fill(r,76,205,350,7)
 if a.delta>0 {set_color(r,110,193,132)} else if a.delta<0 {set_color(r,199,100,86)} else {set_color(r,180,168,134)}
 fill(r,76,205,350*progress,7)
 if progress>0 && progress<1 {set_color(r,245,225,173);fill(r,76+350*progress-2,199,4,19)}
}
