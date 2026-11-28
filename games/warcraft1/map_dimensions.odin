package warcraft1

// Native campaign records omit dimensions and retain their original 64x64 layout.
scenario_dimensions :: proc(s: ^Scenario) -> (int,int) {
 if s.width==0 && s.height==0 {return 64,64}
 return s.width,s.height
}
valid_map_dimensions :: proc(width,height: int) -> bool {
 return width==height && (width==32 || width==64 || width==96 || width==128)
}
