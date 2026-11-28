package warcraft2
import "core:testing"
import "core:encoding/json"

@(test)
production_reaches_full_progress_before_completion :: proc(t:^testing.T) {
 progress,completed,display:=native_production_visit(1,2)
 testing.expect(t,progress==2 && !completed && display==255)
 progress,completed,display=native_production_visit(progress,2)
 testing.expect(t,progress==0 && completed && display==0)
 progress,completed,display=native_production_visit(3,12,true)
 testing.expect(t,progress==12 && !completed && display==255)
 progress,completed,display=native_production_visit(progress,12,true)
 testing.expect(t,progress==0 && completed && display==0)
}

@(test)
legacy_production_orders_keep_progress_and_requeue_animation :: proc(t:^testing.T) {
 old_training:Training_Order
 old_research:Research_Order
 training_json:=transmute([]u8)string(`{"item":2,"progress":37,"duration":90,"active":true}`)
 research_json:=transmute([]u8)string(`{"item":1,"progress":20,"duration":70,"active":true}`)
 testing.expect(t,json.unmarshal(training_json,&old_training)==nil && old_training.active && !old_training.scheduled && old_training.progress==37 && old_training.duration==90)
 testing.expect(t,json.unmarshal(research_json,&old_research)==nil && old_research.active && !old_research.scheduled && old_research.progress==20 && old_research.duration==70)
}
