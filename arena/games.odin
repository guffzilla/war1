package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:encoding/json"
import network "../shared/network"
import sdl "vendor:sdl3"
import warcraft1 "../games/warcraft1"
import warcraft2 "../games/warcraft2"
import transition "../shared/transition"

arena_window: ^sdl.Window
arena_window_width: i32 = 1280
arena_window_height: i32 = 800
game_quit_requested:bool

// The application owns one native window. Renderers and game-specific assets
// are released between screens; no game client process or window is spawned.
run_game :: proc(index: int,editor: bool=false,map_path: string="") -> (play_path: string) {
 defer transition.Clear()
 if index==1 && !war2_installation_ensure() {return}
 game:=games[index]
 if err:=os.change_directory(game.working_directory);err!=nil {
  status=fmt.aprintf("Could not open the game's runtime folder: %s",game.working_directory);return
 }
 defer {_=os.change_directory(root)}
 log_path:=fmt.aprintf("%s/arena-startup.log",root)
 log,log_error:=os.open(log_path,{.Write,.Create,.Append})
 original_stdout,original_stderr:=os.stdout,os.stderr
 if log_error==nil {os.stdout=log;os.stderr=log;fmt.printf("Entering Warcraft %d\n",index+1)}
 defer {
  os.stdout=original_stdout;os.stderr=original_stderr
  if log_error==nil {_=os.close(log)}
  delete(log_path)
 }
 original_args:=os.args
 arguments:=make([dynamic]string);defer delete(arguments)
 append(&arguments,original_args[0]);append(&arguments,..game.arguments)
 if map_path!="" && !editor {
  if index==0 {append(&arguments,fmt.tprintf("--arena-map=%s",map_path))}
  else {append(&arguments,"--map",map_path)}
 }
 os.args=arguments[:];defer {os.args=original_args}

 // A game may retain allocations in its globals until process exit. Track
 // those allocations for this entry, then reclaim them after its ordinary
 // shutdown has stopped background threads and destroyed native resources.
 backing:=context.allocator
 tracker:mem.Tracking_Allocator
 mem.tracking_allocator_init(&tracker,backing)
 defer mem.tracking_allocator_destroy(&tracker)
 context.allocator=mem.tracking_allocator(&tracker)
 if editor {
  error: string
  if index==0 {play_path,error=warcraft1.Run_Editor(arena_window,map_path)} else {play_path,error=warcraft2.Run_Editor(arena_window,map_path)}
  if error!="" {status=error}
 } else if index==0 {
  warcraft1.Run(arena_window)
  if warcraft1.last_startup_error!="" {status=fmt.aprintf("%s",warcraft1.last_startup_error)}
 } else {
  error:=warcraft2.Run(arena_window,&game_quit_requested)
  if error!="" {status=fmt.aprintf("%s",error)}
 }
 // Clone any returned status before releasing game-owned storage.
 context.allocator=backing
 status=strings.clone(status)
 play_path=strings.clone(play_path)
 fmt.printf("Returned from Warcraft %d; %s\n",index+1,status)
 for address,_ in tracker.allocation_map {_=mem.free(address,backing)}
 return
}

main :: proc() {
 root=os.get_executable_directory(context.allocator) or_else "."
 _=os.change_directory(root)
 // The multiplayer helper starts either headless engine in this executable.
 for argument in os.args[1:] {if argument=="--server-worker" {
  worker_game:=network.WARCRAFT1
  for option in os.args[1:] {if strings.has_prefix(option,"--worker-game=") {worker_game=option[len("--worker-game="):]}}
  if worker_game==network.WARCRAFT2 {
   load_games()
   if os.change_directory(games[1].working_directory)!=nil {
    fmt.println("@arena {\"ok\":false,\"error\":\"Warcraft II runtime folder is missing.\"}");return
   }
   // Configured defaults precede gateway overrides, matching client data.
   worker_arguments:=make([dynamic]string)
   append(&worker_arguments,os.args[0]);append(&worker_arguments,..games[1].arguments)
   append(&worker_arguments,..os.args[1:]);os.args=worker_arguments[:]
   warcraft2.Run_Server_Worker();return
  }
  if worker_game!=network.WARCRAFT1 {
   data,_:=json.marshal(struct {ok: bool,error,game_id: string,protocol: int}{false,"Unknown worker game.",worker_game,network.PROTOCOL},allocator=context.temp_allocator)
   fmt.printf("@arena %s\n",string(data));return
  }
  warcraft1.Run();return
 }}
 if !sdl.Init(sdl.INIT_VIDEO) {return};defer sdl.Quit()
 defer {ladder_clear_maps();delete(ladder_maps);for &r in social_map_records {delete(r.game);delete(r.mode);delete(r.id);delete(r.name);delete(r.league)};delete(social_map_records)}
 if !local_client_setup() {return}
 start_local_service()
 arena_window=sdl.CreateWindow("Warcraft Arena",1280,800,{.RESIZABLE})
 if arena_window==nil {return};defer sdl.DestroyWindow(arena_window)
 local_client_position(arena_window)
 load_games()
 defer account_shutdown()
 for {
  choice:=select_game()
  if choice<0 {return}
  index:=choice%2
  if choice>=2 {
   resume_path: string
   for {
    play_path:=run_game(index,true,resume_path);delete(resume_path);resume_path=""
    if play_path=="" {break}
    _=run_game(index,false,play_path);resume_path=play_path
    if game_quit_requested {delete(resume_path);return}
   }
  } else {_=run_game(index)}
  if game_quit_requested {return}
 }
}
