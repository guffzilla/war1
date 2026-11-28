package main
import "core:os"
import w "../../games/warcraft2"
main :: proc() {if len(os.args)!=2 || !w.verify_native_construction_cancel(os.args[1]) {os.exit(1)}}
