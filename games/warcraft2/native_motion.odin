package warcraft2

Native_Motion :: struct {
    x,y: i16,
    pc: u16,
    flags,wait,state,frame,direction,sound: u8,
    mine_entry_stage: u8,
    lumber_claim:u32,
    tanker_hold:u8,
    tanker_active,tanker_stop: bool,
    tanker_x,tanker_y:i16,
    tanker_order:u8,
    tanker_target:u32,
    tanker_goal_x,tanker_goal_y:i16,
    ground_step: bool,
    ground_x,ground_y: i16,
}
Motion_Result :: struct { checkpoint,valid: bool, events: u8, sound_id: u8 }
MOTION_EVENT_SOUND :: 0x01
MOTION_EVENT_ORDER_ACTION :: 0x02
MOTION_EVENT_NEUTRALIZE :: 0x04
MOTION_DX := [8]i16{0,1,1,1,0,-1,-1,-1}
MOTION_DY := [8]i16{-1,-1,0,1,1,1,0,-1}
DIRECTION_FRAME := [8]u8{0,1,2,3,4,3,2,1}

// 004dfee0: state selects a script pointer through the kind's script header.
native_motion_start :: proc(script: []u8,m: ^Native_Motion,kind,state: u8) -> bool {
    if state==1 {tanker_motion_clear(m)}
    if int(kind)*2+2>len(script) {return false}
    header:=int(u16le(script,int(kind)*2)>>1)
    index:=(header+int(state))*2
    if index+2>len(script) {return false}
    pc:=u16le(script,index)
    if int(pc)>=len(script) {return false}
    if m.ground_step && state!=3 {finish_ground_step(m)}
    m.state=state;m.pc=pc;m.wait=1
    return true
}
// 004dfea0 selects effect scripts from the table that starts at script.bin + 0xdc.
native_effect_motion_start :: proc(script: []u8,m: ^Native_Motion,kind,state: u8) -> bool {
    m.lumber_claim=0
    tanker_motion_clear(m)
    entry_index:=0xdc+int(kind)*2
    if entry_index+2>len(script) {return false}
    header:=int(u16le(script,entry_index)>>1)
    index:=(header+int(state))*2
    if index+2>len(script) {return false}
    pc:=u16le(script,index)
    if int(pc)>=len(script) {return false}
    m.state=state;m.pc=pc;m.wait=1
    return true
}
// 00484990. Events replace external sound/order callbacks; the caller handles them.
native_motion_tick :: proc(script: []u8,m: ^Native_Motion,modifier: i8,carrying: bool) -> Motion_Result {
    result:=Motion_Result{valid=true}
    m.wait-=1
    if m.wait!=0 {return result}
    pc:=int(m.pc)
    if m.direction>=8 {return {valid=false}}
    for _ in 0..<4096 {
        if pc>=len(script) {return {valid=false}}
        op:=script[pc];pc+=1
        switch op {
        case 0:m.wait+=1;m.pc=u16(pc);result.checkpoint=true;return result
        case 2:m.wait=0;m.pc=u16(pc);return result
        case 3:
            if pc+2>len(script) {return {valid=false}}
            pc=int(u16le(script,pc))
        case 1,7,8,9,12:
            if pc>=len(script) {return {valid=false}}
            wait:=script[pc];pc+=1
            if op==12 && carrying {wait+=1}
            if op==7 || op==12 {
                if modifier<0 {wait*=2} else if modifier>0 {wait=max(u8(1),wait>>1)}
            } else if op==8 && modifier!=0 {wait=max(u8(1),wait>>1)}
            else if op==9 && modifier<0 {wait*=2}
            m.wait=wait;m.pc=u16(pc);return result
        case 4,5,6,13,14:
            if pc>=len(script) {return {valid=false}}
            if op!=4 {
                distance:=i16(i8(script[pc]));pc+=1
                if op==13 || op==14 {distance*=2}
                m.x+=MOTION_DX[m.direction]*distance;m.y+=MOTION_DY[m.direction]*distance
                m.flags|=0x20
            }
            if op==4 || op==6 || op==14 {
                if pc>=len(script) {return {valid=false}}
                frame:=script[pc];pc+=1
                if frame!=m.frame {m.frame=frame;m.flags|=0x20}
            }
        case 10:result.sound_id=m.sound;m.sound=0;result.events|=MOTION_EVENT_SOUND
        case 11:result.events|=MOTION_EVENT_ORDER_ACTION
        case 15:result.events|=MOTION_EVENT_NEUTRALIZE
        case: // The original interpreter ignores unknown opcode bytes.
        }
    }
    // Guard corrupted scripts instead of looping without limit.
    return {valid=false}
}

// The native entity updater refreshes the unit's sound byte before running its
// motion script. Keep the raw interpreter fixture-friendly and apply that
// entity behavior only on the live game path.
native_unit_sound_id :: proc(kind: u8) -> u8 {
    if int(kind) >= len(NATIVE_UNIT_SOUND_IDS) { return 0 }
    return NATIVE_UNIT_SOUND_IDS[kind]
}

native_unit_motion_tick :: proc(script: []u8,m: ^Native_Motion,kind: u8,modifier: i8,carrying: bool) -> Motion_Result {
    m.sound = native_unit_sound_id(kind)
    return native_motion_tick(script,m,modifier,carrying)
}
