package main
import "core:os"
import "core:fmt"
import "core:strings"
import "core:mem"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)!=3 {fmt.eprintln("runtime-dir data-dir");os.exit(2)}
 runtime,data:=os.args[1],os.args[2]
 if os.change_directory(runtime)!=nil {os.exit(1)}
 original:=os.args;defer {os.args=original}
 for race in 0..<2 {for classic in 0..<2 {
  campaign:= "Orc/ORC01" if race==1 else "Human/HUMAN01"
  map_path:=strings.clone(fmt.tprintf("%s/Campaign/%s.PUD",data,campaign));defer delete(map_path)
  screenshot:=strings.clone(fmt.tprintf("analysis/hud-resource-%s-%s.png","orc" if race==1 else "human","classic" if classic==1 else "hd"));defer delete(screenshot)
  args:=[dynamic]string{};defer delete(args)
  append(&args,original[0],"--data-dir",data,"--map",map_path,"--render-check","--screenshot",screenshot)
  if classic==1 {append(&args,"--classic")}
  os.args=args[:]
  backing:=context.allocator;tracker:mem.Tracking_Allocator;mem.tracking_allocator_init(&tracker,backing)
  context.allocator=mem.tracking_allocator(&tracker)
  error:=w.Run()
  context.allocator=backing;for address,_ in tracker.allocation_map {_=mem.free(address,backing)};mem.tracking_allocator_destroy(&tracker)
  if error!="" {fmt.eprintln(error);os.exit(1)}
 }}
 fmt.println("PASS four actual campaign HUD renders: Human/Orc, HD/Classic")
}
