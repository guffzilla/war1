package main

import "core:os"
import "core:fmt"
import "core:strings"
import "core:path/filepath"
import arena_player "../shared/player"
import sdl "vendor:sdl3"

// Explicitly opt into loopback testing. Never restore the user's registered
// account into both clients or replace their ordinary demo profile.
local_client_setup :: proc() -> bool {
 for argument in os.args[1:] {
  if !strings.has_prefix(argument,"--local-client=") {continue}
  if argument!="--local-client=1" && argument!="--local-client=2" {
   _=sdl.ShowSimpleMessageBox({.ERROR},"Warcraft Arena","Local client must be 1 or 2.",nil);return false
  }
  arena_player.Local_Client=1 if argument=="--local-client=1" else 2
 }
 if arena_player.Local_Client==0 {return true}
 pref:=sdl.GetPrefPath("wcarena","Warcraft Arena")
 if pref==nil {return false};defer sdl.free(pref)
 dir:=filepath.join([]string{string(cstring(pref)),"Clients",fmt.tprintf("%d",arena_player.Local_Client)}) or_else ""
 if dir=="" || os.make_directory_all(dir)!=nil {delete(dir);return false}
 arena_player.Local_Directory=dir
 resume:=filepath.join([]string{dir,"Rejoin"},context.temp_allocator) or_else ""
 // Empty the inherited hosted overrides only in this process. The ordinary
 // startup path will start/reuse and verify the same persistent local service.
 _=os.set_env("WRA_AUTH_URL","");_=os.set_env("WRA_SERVER_URL","")
 _=os.set_env("WCA_REJOIN_DIR",resume)
 return true
}

local_client_position :: proc(window: ^sdl.Window) {
 client:=arena_player.Local_Client;if client==0 {return}
 bounds:sdl.Rect
 if !sdl.GetDisplayUsableBounds(sdl.GetPrimaryDisplay(),&bounds) {return}
 // Leave room for the native title bar and a gap between the two windows.
 width:=max(i32(320),bounds.w/2-20)
 height:=min(width*800/1280,max(i32(240),bounds.h-80))
 arena_window_width=width;arena_window_height=height
 _=sdl.SetWindowSize(window,width,height)
 _=sdl.SetWindowPosition(window,bounds.x+10+i32(client-1)*(bounds.w/2),bounds.y+40)
}

account_local_started: bool
account_local_start :: proc(window: ^sdl.Window) -> bool {
 if arena_player.Local_Client==0 || account_auth!="http://127.0.0.1:4289" {return false}
 if !account_local_started {
  account_local_started=true
  name:="Player One" if arena_player.Local_Client==1 else "Player Two"
  account_name_input={};account_name_length=copy(account_name_input[:],transmute([]u8)name)
  demo_load()
  demo_save(window)
 }
 return true
}
