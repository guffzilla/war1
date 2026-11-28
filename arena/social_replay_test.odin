package main

import "core:testing"
import "core:strings"

@(test)
history_replay_clicks_use_actual_row :: proc(t: ^testing.T) {
 old_matches,old_count,old_page:=social_matches,social_match_count,social_match_page
 old_replay_count:=social_replay_count
 defer {social_matches=old_matches;social_match_count=old_count;social_match_page=old_page;social_replay_count=old_replay_count}
 social_matches={};social_match_count=13;social_match_page=0;social_replay_count=0
 for &m in social_matches {m.replay_available=true}
 testing.expect(t,social_history_replay_index(1000,320)==0)
 testing.expect(t,social_history_replay_index(1000,374)==2,"Clicking row three must not open the first replay")
 testing.expect(t,social_history_replay_index(1000,345)==1)
 testing.expect(t,social_history_replay_index(1000,341)==-1,"The gap between buttons must not select a match")
 testing.expect(t,social_history_replay_index(900,320)==-1)
 testing.expect(t,social_history_replay_index(1000,620)==-1)
 social_match_page=1
 testing.expect(t,social_history_replay_index(1000,347)==11,"Pagination must retain the actual history match index")
 social_matches[11].replay_available=false
 testing.expect(t,social_history_replay_index(1000,347)==-1,"Unavailable replays cannot be clicked")
 testing.expect(t,social_history_replay_index(1000,400)==-1,"Rows beyond the final page must not select a match")
}

@(test)
history_preserves_full_server_match_ids :: proc(t: ^testing.T) {
 id:=strings.repeat("a",52,context.temp_allocator)
 match: Social_Match;replay: Social_Replay
 ladder_copy(match.id[:],id);ladder_copy(replay.match_id[:],id)
 testing.expect(t,ladder_text(match.id[:])==id,"Replay downloads require the full 52-character server match ID")
 testing.expect(t,ladder_text(replay.match_id[:])==id,"Downloaded replay matching must not truncate IDs")
}
