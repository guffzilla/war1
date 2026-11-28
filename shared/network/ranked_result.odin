package network

// Only the authoritative service supplies these values. An empty status
// means the current state is not a finished ranked match.
Ranked_Result :: struct {status,mode,map_id,map_name: string,before,after,delta: int}
Ranked_Animation :: struct {map_scoped: bool,status: u8,before,after,delta: int,started: u64}

ranked_animation_update :: proc(a: ^Ranked_Animation,result: Ranked_Result,now: u64) {
 status: u8
 switch result.status {case "pending":status=1;case "ready":status=2;case "void":status=3;case "unavailable":status=4}
 if status==2 && (a.status!=2 || a.before!=result.before || a.after!=result.after) {a.started=now}
 a.map_scoped=result.map_id!="";a.status=status;a.before=result.before;a.after=result.after;a.delta=result.delta
}

ranked_animation_sample :: proc(a: ^Ranked_Animation,now: u64) -> (rating: int,progress: f32) {
 elapsed:=u64(0);if now>=a.started {elapsed=now-a.started}
 progress=clamp(f32(elapsed)/2200,0,1)
 remaining:=1-progress
 eased:=1-remaining*remaining*remaining
 difference:=a.after-a.before
 rating=a.before+int(f32(difference)*eased)
 if progress>=1 {rating=a.after}
 return
}
