package main
import "core:os"
import w "../../games/warcraft2"
main :: proc() {
 if len(os.args)!=5 {os.exit(2)}
 if os.change_directory(os.args[2])!=nil {os.exit(2)}
 if !w.verify_native_dispatcher_cadence(os.args[1],os.args[3]) {os.exit(1)}
 if !w.verify_native_ranged_prerequisite(os.args[4]) {os.exit(1)}
}
