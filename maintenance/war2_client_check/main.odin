package main
import "core:os"
import "core:fmt"
import "core:mem"
import "core:strings"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)<4 {fmt.eprintln("runtime-dir data-dir map-path [stall|normal] [speed 1..7]");os.exit(2)}
 if os.change_directory(os.args[1])!=nil {os.exit(1)}
 args:=[dynamic]string{};defer delete(args)
 append(&args,os.args[0],"--performance-check","--data-dir",os.args[2],"--map",os.args[3])
 if len(os.args)>4 {
  if strings.contains(os.args[4],"stall") {append(&args,"--performance-stall")}
  if strings.contains(os.args[4],"move") {append(&args,"--performance-move")}
 }
 if len(os.args)>5 {append(&args,"--performance-speed",os.args[5])}
 original:=os.args;os.args=args[:];defer {os.args=original}
 backing:=context.allocator;tracker:mem.Tracking_Allocator;mem.tracking_allocator_init(&tracker,backing)
 context.allocator=mem.tracking_allocator(&tracker)
 defer {context.allocator=backing;for address,_ in tracker.allocation_map {_=mem.free(address,backing)};mem.tracking_allocator_destroy(&tracker)}
 error:=w.Run();if error!="" {fmt.eprintln(error);os.exit(1)}
}
