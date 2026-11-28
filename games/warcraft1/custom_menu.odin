package warcraft1

import "core:fmt"
import "core:os"
import maps "../../shared/maps"
import "core:strings"
import sdl "vendor:sdl3"

// 004ca430 / 00517f30 / 00518400 use a 2160-high frontend canvas.
// Geometry and ratios below come from their instructions and float tables.
CUSTOM_MENU_SCALE :: f32(WINDOW_H)/2160
custom_map_scroll: f32
custom_slider_drag: int = -1
custom_scroll_drag: bool
custom_scroll_drag_offset: f32
custom_slider_anchor: f32
custom_scroll_arrow: int
custom_no_units_popup: bool

// The original maps are grouped by biome; user-authored maps live in a
// separate, writable library outside the installed game.
custom_map_category: int // 0 categories, 1 forest, 2 swamp, 3 dungeon, 4 user maps
custom_user_directory: string
custom_user_depth: int
custom_selected_user_map: string
Custom_Map_Row :: struct { label, path: string, choice: int, folder: bool }
custom_map_rows :: proc() -> []Custom_Map_Row {
 rows := make([dynamic]Custom_Map_Row,0,16,context.temp_allocator)
 if custom_map_category == 0 {
  append(&rows, Custom_Map_Row{label=custom_map_label(0),choice=0})
  append(&rows, Custom_Map_Row{label=custom_map_label(1),choice=1})
  append(&rows, Custom_Map_Row{label="Forest",choice=-1,folder=true})
  append(&rows, Custom_Map_Row{label="Swamp",choice=-2,folder=true})
  append(&rows, Custom_Map_Row{label="Dungeon",choice=-3,folder=true})
  append(&rows, Custom_Map_Row{label="My Maps",choice=-4,folder=true})
 } else if custom_map_category <= 3 {
  append(&rows, Custom_Map_Row{label="[..] Categories",choice=-10,folder=true})
  random_index := custom_map_category+1
  append(&rows, Custom_Map_Row{label=custom_map_label(random_index),choice=random_index})
  start := 5+(custom_map_category-1)*7
  for index in start..<start+7 {append(&rows,Custom_Map_Row{label=custom_map_label(index),choice=index})}
 } else {
  append(&rows, Custom_Map_Row{label="[..] Back",choice=-10,folder=true})
  entries, err := os.read_all_directory_by_path(custom_user_directory,context.temp_allocator)
  if err==nil {
   defer os.file_info_slice_delete(entries,context.temp_allocator)
   for entry in entries {
    folder:=entry.type==.Directory
    if !folder && (entry.type!=.Regular || !strings.equal_fold(os.ext(entry.name),".wcamap")) {continue}
    append(&rows,Custom_Map_Row{label=strings.clone(entry.name,context.temp_allocator),path=strings.clone(entry.fullpath,context.temp_allocator),choice=-20,folder=folder})
   }
  }
 }
 return rows[:]
}

Custom_Menu_Layout :: struct {
	left,right,map_list,army: sdl.FRect,
	back,start: sdl.FRect,
}

custom_menu_layout :: proc() -> Custom_Menu_Layout {
	w:=f32(WINDOW_W)/CUSTOM_MENU_SCALE
	panel_w:=w-600
	left_w:=panel_w*0.4
	right_w:=panel_w-left_w
	panel_h:=f32(WINDOW_H)/CUSTOM_MENU_SCALE-240-230-50
	nav_w:=(panel_w-48)/3
	return {
		left={300,350,left_w,panel_h},
		right={left_w+300,350,right_w,panel_h},
		map_list={375,545,left_w-150,panel_h-120-150+72},
		army={left_w+300,640,right_w,panel_h-240-100},
		back={324,1930,nav_w,120},
		start={324+2*nav_w,1930,nav_w,120},
	}
}

custom_menu_rect :: proc(rect: sdl.FRect) -> sdl.FRect {
	return {rect.x*CUSTOM_MENU_SCALE,rect.y*CUSTOM_MENU_SCALE,rect.w*CUSTOM_MENU_SCALE,rect.h*CUSTOM_MENU_SCALE}
}

custom_menu_contains :: proc(rect: sdl.FRect,x,y: f32) -> bool {
	return x>=rect.x && y>=rect.y && x<rect.x+rect.w && y<rect.y+rect.h
}

custom_menu_label :: proc(r: ^sdl.Renderer,rect: sdl.FRect,label: string,alignment: int=0,highlight: bool=false,shade: u8=255) {
 frontend_label(r,custom_menu_rect(rect),label,alignment,highlight,shade)
}

custom_menu_button :: proc(r: ^sdl.Renderer,rect: sdl.FRect,label: string,selected: bool=false) {
	hover:=custom_menu_contains(rect,ui_mouse_x/CUSTOM_MENU_SCALE,ui_mouse_y/CUSTOM_MENU_SCALE)
	box:=custom_menu_rect(rect)
	// 004b8dc0 marks the current map disabled and multiplies its skin by 0.5.
	if selected {_=sdl.SetTextureColorMod(widget_sprites.texture,127,127,127)}
	draw_ui_frame(r,widget_sprites,"large_hovered" if hover && !selected else "large",box.x,box.y,box.w,box.h,15,CUSTOM_MENU_SCALE)
	if selected {_=sdl.SetTextureColorMod(widget_sprites.texture,255,255,255)}
	custom_menu_label(r,rect,label,1,hover && !selected,127 if selected else 255)
}

custom_race_rect :: proc(row,race: int) -> sdl.FRect {
	l:=custom_menu_layout()
	return {l.right.x+l.right.w*(0.5+f32(race)*0.25),l.right.y+f32(row)*120,l.right.w*0.25,120}
}

custom_army_slider_rect :: proc(row: int) -> sdl.FRect {
	l:=custom_menu_layout()
	w:=l.army.w-72
	return {l.army.x+w*0.5,l.army.y+150+f32(row)*170,w*0.5,120}
}

custom_menu_scroll_limit :: proc() -> f32 {
	return max(0,f32(len(custom_map_rows()))*120-(custom_menu_layout().map_list.h-144))
}

custom_menu_show_map :: proc() {
	l:=custom_menu_layout()
	rows:=custom_map_rows()
    selected_row:=0
    for row,i in rows {if row.choice==custom_map_index && custom_selected_user_map=="" {selected_row=i;break}}
    top:=f32(selected_row)*120
	if top<custom_map_scroll {custom_map_scroll=top}
	if top+120>custom_map_scroll+l.map_list.h {custom_map_scroll=top+120-l.map_list.h}
	custom_map_scroll=clamp(custom_map_scroll,0,custom_menu_scroll_limit())
}

custom_menu_scrollbar :: proc() -> (track,cursor: sdl.FRect) {
	l:=custom_menu_layout()
	track={l.map_list.x+l.map_list.w-72,l.map_list.y+72,72,l.map_list.h-144}
	height:=min(track.h,track.h*track.h/max(1,f32(len(custom_map_rows()))*120))
	travel:=track.h-height
	cursor={track.x,track.y+travel*custom_map_scroll/max(1,custom_menu_scroll_limit()),track.w,height}
	return
}

draw_custom_faction_menu :: proc(r: ^sdl.Renderer) {
	set_color(r,12,18,29);_=sdl.RenderClear(r)
	draw_frontend_background(r,frontend_background)
	l:=custom_menu_layout()
	if custom_scroll_arrow!=0 && !custom_no_units_popup {
		rect:=custom_menu_scroll_arrow_rect(custom_scroll_arrow)
		if custom_menu_contains(rect,ui_mouse_x/CUSTOM_MENU_SCALE,ui_mouse_y/CUSTOM_MENU_SCALE) {custom_map_scroll=f32(int(clamp(custom_map_scroll+f32(custom_scroll_arrow)*l.map_list.h*0.01,0,custom_menu_scroll_limit())))}
	}
	w:=f32(WINDOW_W)/CUSTOM_MENU_SCALE
	banner:=custom_menu_rect({w/2-1049.5,150,2099,149})
	draw_atlas_sprite(r,frontend_sprites,"title_banner",banner.x,banner.y,banner.w,banner.h)
	custom_menu_label(r,{0,150,w,120},custom_ui_label("custom_title","Customize Your Game"),1)
	custom_menu_label(r,{l.left.x,l.left.y,l.left.w*0.5,120},custom_ui_label("custom_map_current","Current Map"))
	current_label:=custom_map_label(custom_map_index) if custom_selected_user_map=="" else os.base(custom_selected_user_map)
    custom_menu_label(r,{l.left.x+l.left.w*0.42,l.left.y,l.left.w*0.5,120},current_label,2)
	frame:=custom_menu_rect({l.left.x,l.left.y+120,l.left.w,l.left.h-120})
	draw_ui_frame(r,frontend_sprites,"frame_small01",frame.x,frame.y,frame.w,frame.h,75,CUSTOM_MENU_SCALE)
	list:=custom_menu_rect(l.map_list)
	clip:=sdl.Rect{i32(list.x),i32(list.y),i32(list.w),i32(list.h)}
	_=sdl.SetRenderClipRect(r,&clip)
	for row,index in custom_map_rows() {
        top:=l.map_list.y+f32(index)*120-custom_map_scroll
        if top+120<l.map_list.y || top>l.map_list.y+l.map_list.h {continue}
        selected:=!row.folder && (row.choice==custom_map_index && custom_selected_user_map=="" || row.path!="" && row.path==custom_selected_user_map)
        label:=fmt.tprintf("[+] %s",row.label) if row.folder && row.choice != -10 else row.label
        custom_menu_button(r,{l.map_list.x,top,l.map_list.w-72,120},label,selected)
    }
	_=sdl.SetRenderClipRect(r,nil)
	for direction in ([2]int{-1,1}) {
		rect:=custom_menu_scroll_arrow_rect(direction)
		box:=custom_menu_rect(rect)
		hover:=custom_menu_contains(rect,ui_mouse_x/CUSTOM_MENU_SCALE,ui_mouse_y/CUSTOM_MENU_SCALE)
		key:="scroll_up" if direction<0 else "scroll_down"
		if custom_scroll_arrow==direction && hover {key="scroll_up_active" if direction<0 else "scroll_down_active"} else if hover {key="scroll_up_hovered" if direction<0 else "scroll_down_hovered"}
		draw_atlas_sprite(r,widget_sprites,key,box.x,box.y,box.w,box.h)
	}
	track,cursor:=custom_menu_scrollbar()
	custom_menu_nine_grid(r,"scroll_v",track,0,0,15,20)
	custom_menu_nine_grid(r,"scrollbar_cursor_active" if custom_scroll_drag else "scrollbar_cursor",cursor,0,0,45,45)
	for row in 0..<2 {
		key:="custom_race_you" if row==0 else "custom_race_enemy"
		custom_menu_label(r,{l.right.x+150,l.right.y+f32(row)*120,l.right.w*0.25,120},custom_ui_label(key,"Race"))
		for race in 0..<2 {
			rect:=custom_race_rect(row,race)
			selected:=(campaign_race if row==0 else custom_enemy_race)==race
			box:=custom_menu_rect({rect.x,rect.y+20,80,80})
			hover:=custom_menu_contains(rect,ui_mouse_x/CUSTOM_MENU_SCALE,ui_mouse_y/CUSTOM_MENU_SCALE)
			draw_atlas_sprite(r,widget_sprites,"radio_enabled_hovered" if selected && hover else "radio_enabled" if selected else "radio_hovered" if hover else "radio",box.x,box.y,box.w,box.h)
			custom_menu_label(r,{rect.x+84,rect.y,rect.w-84,rect.h},custom_ui_label("custom_race_human" if race==0 else "custom_race_orc","Human" if race==0 else "Orc"),0,false,220)
		}
	}
	frame=custom_menu_rect({l.right.x,l.right.y+240,l.right.w,l.right.h-240})
	draw_ui_frame(r,frontend_sprites,"frame_small01",frame.x,frame.y,frame.w,frame.h,75,CUSTOM_MENU_SCALE)
	custom_menu_label(r,{l.army.x,l.army.y,l.army.w,120},custom_ui_label("custom_army","Set Army"),1)
	keys:=[2][7]string{
		{"custom_army_human_peasants","custom_army_human_footmen","custom_army_human_archers","custom_army_human_knights","custom_army_human_catapults","custom_army_human_clerics","custom_army_human_conjurers"},
		{"custom_army_orc_peons","custom_army_orc_grunts","custom_army_orc_spearmen","custom_army_orc_raiders","custom_army_orc_catapults","custom_army_orc_necrolytes","custom_army_orc_warlocks"},
	}
	for row in 0..<7 {
		rect:=custom_army_slider_rect(row)
		width:=l.army.w-72
		custom_menu_label(r,{l.army.x+150,rect.y,width*0.4,120},custom_ui_label(keys[campaign_race][row],""))
		value:=fmt.tprintf("%d",custom_army_counts[row]-1)
		if custom_army_counts[row]==0 {value=custom_ui_label("custom_army_off","Off")}
		custom_menu_label(r,{l.army.x+width*0.4,rect.y,width*0.1,120},value,1)
		bar:=custom_menu_rect({rect.x+45,rect.y+50,rect.w-90,20})
		set_color(r,182,199,225);fill(r,bar.x,bar.y,bar.w,bar.h)
		set_color(r,59,61,72);fill(r,bar.x,bar.y,bar.w*f32(custom_army_counts[row])/7,bar.h)
		x:=rect.x+f32(custom_army_counts[row])*(rect.w-90)/7
		box:=custom_menu_rect({x,rect.y+15,90,90})
		draw_atlas_sprite(r,widget_sprites,"scroll_slider_active" if custom_slider_drag==row else "scroll_slider_hovered" if custom_menu_contains(rect,ui_mouse_x/CUSTOM_MENU_SCALE,ui_mouse_y/CUSTOM_MENU_SCALE) else "scroll_slider",box.x,box.y,box.w,box.h)
	}
	custom_menu_button(r,l.back,custom_ui_label("global_back","Back"))
	custom_menu_button(r,l.start,custom_ui_label("oneplay_startgame","Start Game"))
	if campaign_error!="" && !custom_no_units_popup {custom_menu_label(r,{l.back.x+l.back.w,l.back.y,l.back.w,l.back.h},campaign_error,1)}
	if custom_no_units_popup {draw_custom_no_units_popup(r)}
}

custom_menu_drag :: proc(x,y: f32) {
	if custom_no_units_popup {return}
	px,py:=x/CUSTOM_MENU_SCALE,y/CUSTOM_MENU_SCALE
	if custom_slider_drag>=0 {
		rect:=custom_army_slider_rect(custom_slider_drag)
		// 0049e9f0: only dragging the cursor changes the value, in whole steps.
		step:=(rect.w-90)/7
		delta:=int((px-custom_slider_anchor)/step)
		if delta!=0 {
			custom_army_counts[custom_slider_drag]=clamp(custom_army_counts[custom_slider_drag]+delta,0,7)
			custom_slider_anchor=rect.x+45+f32(custom_army_counts[custom_slider_drag])*step
		}
		campaign_error=""
	}
	if custom_scroll_drag {
		track,cursor:=custom_menu_scrollbar()
		custom_map_scroll=f32(int(clamp((py-track.y-custom_scroll_drag_offset)/max(1,track.h-cursor.h)*custom_menu_scroll_limit(),0,custom_menu_scroll_limit())))
	}
}

custom_menu_click :: proc(x,y: f32) {
	px,py:=x/CUSTOM_MENU_SCALE,y/CUSTOM_MENU_SCALE
	l:=custom_menu_layout()
	if custom_no_units_popup {
		if custom_menu_contains(custom_no_units_button(),px,py) {custom_no_units_popup=false;campaign_error=""}
		return
	}
	if custom_menu_contains(l.back,px,py) {custom_slider_drag=-1;custom_scroll_drag=false;custom_scroll_arrow=0;menu_page=0;campaign_error="";return}
	if custom_menu_contains(l.start,px,py) {_=begin_custom_game();return}
	for direction in ([2]int{-1,1}) {
		if custom_menu_contains(custom_menu_scroll_arrow_rect(direction),px,py) {custom_scroll_arrow=direction;return}
	}
	track,cursor:=custom_menu_scrollbar()
	if custom_menu_contains(track,px,py) {
		if custom_menu_contains(cursor,px,py) {
			custom_scroll_drag=true;custom_scroll_drag_offset=py-cursor.y
		} else {
			custom_map_scroll=clamp(custom_map_scroll+(-track.h if py<cursor.y else track.h),0,custom_menu_scroll_limit())
		}
		return
	}
	if custom_menu_contains(l.map_list,px,py) {
		rows:=custom_map_rows()
        row_index:=int((py-l.map_list.y+custom_map_scroll)/120)
        if row_index>=0 && row_index<len(rows) {
            row:=rows[row_index]
            if row.choice == -10 {
                if custom_map_category==4 && custom_user_depth>0 {
                    parent:=strings.clone(os.dir(custom_user_directory));delete(custom_user_directory);custom_user_directory=parent;custom_user_depth-=1
                } else {custom_map_category=0}
                custom_map_scroll=0
            } else if row.choice<=-1 && row.choice>=-4 {
                custom_map_category=-row.choice;custom_map_scroll=0
                if custom_map_category==4 {delete(custom_user_directory);custom_user_directory=maps.Custom_Directory("warcraft1");custom_user_depth=0}
            } else if row.folder {
                path:=strings.clone(row.path);delete(custom_user_directory);custom_user_directory=path;custom_user_depth+=1;custom_map_scroll=0
            } else if row.choice==-20 {
                doc,err:=maps.Load(row.path,"warcraft1")
                if err!="" {campaign_error=err;return}
                maps.Destroy(&doc)
                delete(custom_selected_user_map);custom_selected_user_map=strings.clone(row.path)
            } else {custom_map_index=row.choice;delete(custom_selected_user_map);custom_selected_user_map=""}
        }
        campaign_error="";return
	}
	for row in 0..<2 {for race in 0..<2 {
		if custom_menu_contains(custom_race_rect(row,race),px,py) {
			// 004ab8d0 / 004970c0 toggle the option bit, even for the active race.
			if row==0 {campaign_race=1-campaign_race} else {custom_enemy_race=1-custom_enemy_race}
			campaign_error="";return
		}
	}}
	for row in 0..<7 {
		if custom_menu_contains(custom_army_slider_rect(row),px,py) {
			custom_army_row=row
			rect:=custom_army_slider_rect(row)
			center:=rect.x+45+f32(custom_army_counts[row])*(rect.w-90)/7
			if custom_menu_contains({center-45,rect.y,90,rect.h},px,py) {custom_slider_drag=row;custom_slider_anchor=center}
			return
		}
	}
}

custom_menu_nine_grid :: proc(r: ^sdl.Renderer,key: string,rect: sdl.FRect,left,right,top,bottom: f32) {
	if src,ok:=widget_sprites.frames[key];ok && widget_sprites.texture!=nil {
		dst:=custom_menu_rect(rect)
		_=sdl.RenderTexture9Grid(r,widget_sprites.texture,&src,left,right,top,bottom,CUSTOM_MENU_SCALE,&dst)
	}
}

custom_no_units_button :: proc() -> sdl.FRect {
	w:=f32(WINDOW_W)/CUSTOM_MENU_SCALE
	return {(w-1650)/2+200,(f32(2160)-665)/2+665-115-120,1250,120}
}

draw_custom_no_units_popup :: proc(r: ^sdl.Renderer) {
	// 004ca0b0 -> 005184a0 and 0047e0b0: centered 1650 x 665 popup,
	// 200 side padding, 115 top/bottom padding, 120-high text/button rows.
	w:=f32(WINDOW_W)/CUSTOM_MENU_SCALE
	x,y:=(w-1650)/2,(f32(2160)-665)/2
	box:=custom_menu_rect({x,y,1650,665})
	draw_atlas_sprite(r,frontend_sprites,"popup_message_human" if campaign_race==0 else "popup_message_orc",box.x,box.y,box.w,box.h)
	custom_menu_label(r,{x+200,y+235,1250,120},custom_ui_label("custom_no_units_error","You must have at least 1 unit"))
	custom_menu_button(r,custom_no_units_button(),custom_ui_label("global_acknowledge","OK"))
}

custom_menu_scroll_arrow_rect :: proc(direction: int) -> sdl.FRect {
	l:=custom_menu_layout()
	return {l.map_list.x+l.map_list.w-72,l.map_list.y if direction<0 else l.map_list.y+l.map_list.h-72,72,72}
}

