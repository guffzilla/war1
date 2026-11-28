package feedback

// Local visual feedback only: never changes selection or simulation state.
Target_Flash :: struct {entity: u32,started: u64}
Start :: proc(f: ^Target_Flash,entity: u32,now: u64) {f^={entity,now}}
Active :: proc(f: Target_Flash,entity: u32,now: u64) -> bool {
 if entity==0 || f.entity!=entity || now<f.started {return false}
 elapsed:=now-f.started
 return elapsed<600 && (elapsed/100)%2==0
}
