package main

import "core:fmt"
import "core:os"
import "core:strings"
import w "../../games/warcraft2"

main :: proc() {
 if len(os.args)<3 {fmt.eprintln("war2_end_check RUNTIME_DIR DATA_DIR");os.exit(2)}
 runtime,data:=os.args[1],os.args[2]
 if os.change_directory(runtime)!=nil {os.exit(1)}
 map_path:=strings.clone(fmt.tprintf("%s/Campaign/Human/HUMAN01.PUD",data));defer delete(map_path)
 original:=os.args;defer {os.args=original}
 for mode in ([2]string{"--surrender-check","--exit-program-check"}) {
  arguments:=[6]string{original[0],"--data-dir",data,"--map",map_path,mode};os.args=arguments[:]
  quit_program:=false
  if error:=w.Run(nil,&quit_program);error!="" {fmt.eprintln(error);os.exit(1)}
  if quit_program!=(mode=="--exit-program-check") {fmt.eprintln("Exit Program did not propagate to the host.");os.exit(1)}
 }
 fmt.println("PASS actual campaign SDL surrender/Defeat and confirmed Exit Program host propagation; both sessions shut down normally")
}
