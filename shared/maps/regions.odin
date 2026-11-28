package maps

Region_Span :: struct {x,y,left,right,direction: int}

// Warcraft II Map Editor.exe, SHA-256
// 20f9de2bced7b020315be6b6c3a14c9083c296a2bec9a0facec8db0af1bb6e46.
// 00410380 builds REGM; 0040d700 copies CV4 metadata bytes 32..41.
// Preserve the original scanline stack and its inclusive boundary probes.
Warcraft2_Regions :: proc(d: ^Document,cv4: []u8) -> ([]u16,string) {
 if d.game_id!="warcraft2" || d.width<1 || d.height<1 || len(d.tiles)!=d.width*d.height || len(d.flags)!=len(d.tiles) || len(cv4)%42!=0 {return nil,"Incomplete terrain for region rebuilding."}
 classes:=make([]u8,len(d.tiles),context.temp_allocator)
 for tile,i in d.tiles {
  flags:=d.flags[i]
  if flags&0x40!=0 {classes[i]=0}
  else if flags&2!=0 {classes[i]=1}
  else if flags&0x80!=0 {
   offset:=int(tile>>4)*42
   if offset+42>len(cv4) {return nil,"Missing native tile metadata for region rebuilding."}
   rock,forest:=false,false
   for corner in ([]int{32,36,33,37}) {rock=rock || cv4[offset+corner]==8;forest=forest || cv4[offset+corner]==7}
   classes[i]=3 if rock else 4 if forest else 5
  } else if flags&1!=0 {classes[i]=2}
  else {return nil,"Terrain has no native region classification. Choose a valid Warcraft II terrain tile."}
 }
 regions:=make([]u16,len(d.tiles));for &r in regions {r=0xffff}
 success:=false;defer {if !success {delete(regions)}}
 stack:=make([dynamic]Region_Span,0,64,context.temp_allocator)
 water,land:=0,0x4000
 push_runs :: proc(stack: ^[dynamic]Region_Span,regions: []u16,classes: []u8,width,height,y,start,end,direction: int,kind: u8,left,right: int) {
  if y<0 || y>=height {return}
  x:=max(0,start)
  for x<=end && x<width {
   index:=y*width+x
   if regions[index]==0xffff && classes[index]==kind {
    append(stack,Region_Span{x,y,left,right,direction});x+=1
    for x<=end && x<width && regions[y*width+x]==0xffff && classes[y*width+x]==kind {x+=1}
   }
   x+=1
  }
 }
 for sy in 0..<d.height {for sx in 0..<d.width {
  start:=sy*d.width+sx;kind:=classes[start]
  if regions[start]!=0xffff || kind==1 {continue}
  label: u16
  switch kind {
  case 0:
   if water>=0x4000 {return nil,"Too many native water regions."};label=u16(water);water+=1
  case 2:
   if land>=0xfffa {return nil,"Too many native land regions."};label=u16(land);land+=1
  case 3: label=0xfffd
  case 4: label=0xfffe
  case 5: label=0xfffb
  }
  append(&stack,Region_Span{sx,sy,sx,sx,-1})
  for len(stack)>0 {
   span:=pop(&stack)
   regions[span.y*d.width+span.x]=label
   left:=span.x-1
   for left>=0 {
    i:=span.y*d.width+left
    if regions[i]!=0xffff || classes[i]!=kind {break}
    regions[i]=label;left-=1
   }
   if left==-1 {left=0}
   right:=span.x+1
   for right<d.width {
    i:=span.y*d.width+right
    if regions[i]!=0xffff || classes[i]!=kind {break}
    regions[i]=label;right+=1
   }
   if d.width<=right-2 {right-=1}
   push_runs(&stack,regions,classes,d.width,d.height,span.y+span.direction,left,right,span.direction,kind,left,right)
   push_runs(&stack,regions,classes,d.width,d.height,span.y-span.direction,left,span.left,-span.direction,kind,left,right)
   push_runs(&stack,regions,classes,d.width,d.height,span.y-span.direction,span.right,right,-span.direction,kind,left,right)
  }
 }}
 // Shore cells inherit the first neighboring land region in row-major 3x3
 // order; a cell without land neighbors receives the native -6 sentinel.
 for y in 0..<d.height {for x in 0..<d.width {
  index:=y*d.width+x;if regions[index]!=0xffff {continue}
  regions[index]=0xfffa;found:=false
  for dy in -1..=1 {for dx in -1..=1 {
   nx,ny:=x+dx,y+dy
   if nx>=0 && ny>=0 && nx<d.width && ny<d.height && classes[ny*d.width+nx]==2 {regions[index]=regions[ny*d.width+nx];found=true;break}
  };if found {break}}
 }}
 success=true;return regions,""
}
