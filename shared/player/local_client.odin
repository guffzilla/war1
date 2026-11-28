package player

import "core:fmt"
import "core:strings"

// Set only by the explicit local two-client launcher, before entering a game.
// Each process has its own profile and seat-resume directory; installed content
// and custom maps remain shared.
Local_Client: int
Local_Directory: string

Window_Title :: proc(base: string) -> cstring {
 title:=base
 if Local_Client>0 {title=fmt.tprintf("%s - Client %d",base,Local_Client)}
 value,_:=strings.clone_to_cstring(title,context.temp_allocator)
 return value
}
