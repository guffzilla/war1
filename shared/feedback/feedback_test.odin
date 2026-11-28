package feedback

import "core:testing"

@(test)
mine_flash_pulses_and_expires :: proc(t: ^testing.T) {
 f: Target_Flash;Start(&f,42,1000)
 testing.expect(t,Active(f,42,1000) && !Active(f,42,1100) && Active(f,42,1200))
 testing.expect(t,!Active(f,43,1000) && !Active(f,42,1600) && !Active(f,42,999))
 Start(&f,43,1400)
 testing.expect(t,!Active(f,42,1400) && Active(f,43,1400),"A new click replaces the old flash")
}
