package warcraft2

import "core:testing"
import "core:os"
import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"

@(test)
named_saves_confirm_overwrite_and_delete_without_touching_other_files :: proc(t:^testing.T) {
 directory,err:=os.make_directory_temp("analysis","save-browser-*",context.allocator)
 testing.expect(t,err==nil);if err!=nil {return};defer {_=os.remove(directory);delete(directory)}
 path:=fmt.tprintf("%s/First.w2save",directory)
 testing.expect(t,os.write_entire_file(path,"existing")==nil)
 keep:=strings.clone(fmt.tprintf("%s/notes.txt",directory));defer {_=os.remove(keep);delete(keep)}
 testing.expect(t,os.write_entire_file(keep,"unrelated")==nil)
 menu:Game_Menu;menu.saves.directory=directory;defer save_browser_destroy(&menu.saves)
 game_menu_save_open(&menu,.SAVE)
 testing.expect(t,len(menu.saves.entries)==1)
 save_browser_select(&menu.saves,0)
 testing.expect(t,save_browser_request(&menu)==.NAVIGATE && menu.saves.confirm==.OVERWRITE)
 e:sdl.Event;e.key.type=.KEY_DOWN;e.key.scancode=.ESCAPE
 _,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.page==.SAVE && menu.saves.confirm==.NONE && os.exists(path))
 _=save_browser_request(&menu);e.key.scancode=.RETURN;action,_:=game_menu_event(&menu,e,0)
 testing.expect(t,action==.SAVE && menu.saves.target==path)
 // Overwrite requests do not alter the file until serialization succeeds.
 bytes,_:=os.read_entire_file(path,context.allocator);defer delete(bytes);testing.expect(t,string(bytes)=="existing")
 e.key.scancode=.DELETE;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.saves.confirm==.DELETE && os.exists(path))
 e.key.scancode=.ESCAPE;_,_=game_menu_event(&menu,e,0);testing.expect(t,os.exists(path))
 e.key.scancode=.DELETE;_,_=game_menu_event(&menu,e,0);e.key.scancode=.RETURN;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,!os.exists(path) && os.exists(keep) && len(menu.saves.entries)==0)
}

@(test)
named_save_catalog_scrolls_selects_and_loads_legacy_quicksave :: proc(t:^testing.T) {
 directory,err:=os.make_directory_temp("analysis","save-catalog-*",context.allocator)
 testing.expect(t,err==nil);if err!=nil {return};defer {_=os.remove(directory);delete(directory)}
 paths:[12]string
 for i in 0..<12 {paths[i]=strings.clone(fmt.tprintf("%s/Mission %02d.w2save",directory,i));testing.expect(t,os.write_entire_file(paths[i],nil)==nil)}
 defer {for path in paths {_=os.remove(path);delete(path)}}
 quick:=strings.clone(fmt.tprintf("%s/legacy-save.dat",directory));defer {_=os.remove(quick);delete(quick)}
 testing.expect(t,os.write_entire_file(quick,nil)==nil)
 menu:Game_Menu;menu.saves.directory=directory;menu.saves.legacy_path=quick;defer save_browser_destroy(&menu.saves)
 game_menu_save_open(&menu,.LOAD);testing.expect(t,len(menu.saves.entries)==13 && menu.saves.entries[0].name=="Mission 00")
 e:sdl.Event;e.key.type=.KEY_DOWN;e.key.scancode=.END;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.saves.selected==12 && menu.saves.first==6 && save_browser_name(&menu.saves)=="Quick Save")
 e.key.scancode=.RETURN;action,_:=game_menu_event(&menu,e,0);testing.expect(t,action==.LOAD && menu.saves.target==quick)
 // Row activation resolves the actual selected file, not the fixed quicksave.
 e={};e.button.type=.MOUSE_BUTTON_DOWN;e.button.button=sdl.BUTTON_LEFT;e.button.clicks=2
 r:=save_browser_list_rect(true);e.button.x,e.button.y=r.x+10,r.y+10
 action,_=game_menu_event(&menu,e,0);testing.expect(t,action==.LOAD && menu.saves.target==paths[6])
 e.button.clicks=1;r=save_browser_scroll_track(true);e.button.x,e.button.y=r.x+5,r.y+5
 _,_=game_menu_event(&menu,e,0);testing.expect(t,menu.saves.first==0 && menu.saves.scroll_drag)
 e={};e.motion.type=.MOUSE_MOTION;e.motion.y=r.y+r.h;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,menu.saves.first==6)
 e={};e.button.type=.MOUSE_BUTTON_UP;_,_=game_menu_event(&menu,e,0);testing.expect(t,!menu.saves.scroll_drag)
 menu.saves.scroll_drag=true;game_menu_save_open(&menu,.LOAD);testing.expect(t,!menu.saves.scroll_drag,"Reopening the browser must release a previous drag")
 menu.online=true;e={};e.key.type=.KEY_DOWN;e.key.scancode=.DELETE
 action,_=game_menu_event(&menu,e,0);testing.expect(t,action==.NONE && menu.saves.confirm==.NONE)
}

@(test)
named_save_labels_cannot_escape_folder_and_unicode_backspace_is_complete :: proc(t:^testing.T) {
 for name in ([14]string{"","..",".","../escape","C:save","a/b","a\\b","trailing."," leading","NUL","con.txt","LPT1","bad?name","a|b"}) {testing.expect(t,!save_browser_valid_name(name),name)}
 testing.expect(t,save_browser_valid_name("Tol Barad 2") && save_browser_valid_name("Bataille é"))
 menu:Game_Menu;menu.page=.SAVE;menu.saves.editing=true
 save_browser_set_name(&menu.saves,"Bataille é")
 e:sdl.Event;e.key.type=.KEY_DOWN;e.key.scancode=.BACKSPACE;_,_=game_menu_event(&menu,e,0)
 testing.expect(t,save_browser_name(&menu.saves)=="Bataille ")
 e.key.repeat=true;_,_=game_menu_event(&menu,e,0);testing.expect(t,save_browser_name(&menu.saves)=="Bataille")
 e.key.repeat=false;e.key.scancode=.A;e.key.mod=sdl.KMOD_CTRL;_,_=game_menu_event(&menu,e,0)
 e={};e.text.type=.TEXT_INPUT;e.text.text=cstring("Second Mission");_,_=game_menu_event(&menu,e,0)
 testing.expect(t,save_browser_name(&menu.saves)=="Second Mission" && !menu.saves.replace_name)
}

@(test)
save_file_replacement_preserves_previous_data_when_target_cannot_be_replaced :: proc(t:^testing.T) {
 directory,err:=os.make_directory_temp("analysis","atomic-save-*",context.allocator)
 testing.expect(t,err==nil);if err!=nil {return};defer {_=os.remove(directory);delete(directory)}
 path:=strings.clone(fmt.tprintf("%s/game.w2save",directory));defer {_=os.remove(path);delete(path)}
 testing.expect(t,game_save_atomic_write(path,transmute([]byte)string("first")))
 testing.expect(t,game_save_atomic_write(path,transmute([]byte)string("second")))
 bytes,_:=os.read_entire_file(path,context.allocator);defer delete(bytes);testing.expect(t,string(bytes)=="second")
 testing.expect(t,!game_save_atomic_write(directory,transmute([]byte)string("must fail")))
 bytes2,_:=os.read_entire_file(path,context.allocator);defer delete(bytes2);testing.expect(t,string(bytes2)=="second")
 files,_:=os.read_all_directory_by_path(directory,context.temp_allocator);testing.expect(t,len(files)==1,"Failed replacement must remove its temporary file")
}
