package main
import "core:testing"
import "core:encoding/json"
import "core:os"
import "core:fmt"
import "core:strings"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"
import img "vendor:sdl3/image"
@(test)
ladder_map_preview_render :: proc(t: ^testing.T) {
 if os.get_env("WCA_RENDER_MAPS",context.temp_allocator)!="1" {return}
 testing.expect(t,sdl.Init(sdl.INIT_VIDEO));defer sdl.Quit()
 testing.expect(t,ttf.Init());defer ttf.Quit()
 surface:=sdl.CreateSurface(1280,800,.RGBA32);defer sdl.DestroySurface(surface)
 renderer=sdl.CreateSoftwareRenderer(surface);defer sdl.DestroyRenderer(renderer)
 root=os.get_working_directory(context.temp_allocator) or_else "."
 for size,i in font_sizes {fonts[i]=ttf.OpenFont("C:/Windows/Fonts/segoeui.ttf",size)}
 defer {for font in fonts {ttf.CloseFont(font)}}
 engine=ttf.CreateRendererTextEngine(renderer);defer ttf.DestroyRendererTextEngine(engine)
 social_rank_assets_load();defer social_rank_assets_destroy();defer {ladder_clear_maps();delete(ladder_maps);ladder_maps=nil}
 for game in 0..<2 {
  id:="warcraft1" if game==0 else "warcraft2"
  bytes,err:=os.read_entire_file(fmt.tprintf("analysis/%s-ladder-preview.json",id),context.temp_allocator)
  testing.expect(t,err==nil)
  reply:Account_Reply;testing.expect(t,json.unmarshal(bytes,&reply,allocator=context.temp_allocator)==nil)
  ladder_game=game;ladder_accept_maps(reply)
  testing.expect(t,len(ladder_maps)>0 && ladder_map_selected>=0)
  ladder_count=min(10,len(reply.ladder.entries));ladder_entries={}
  for entry,i in reply.ladder.entries[:ladder_count] {ladder_entries[i].rank=entry.rank;ladder_entries[i].mmr=entry.mmr;ladder_entries[i].tier=entry.tier;ladder_copy(ladder_entries[i].username[:],entry.username);ladder_copy(ladder_entries[i].league[:],entry.league)}
  ladder_rating_available=true;ladder_mmr=1327;ladder_copy(ladder_league[:],"Gold II")
  draw_ladder()
  path,_:=strings.clone_to_cstring(fmt.tprintf("analysis/%s-ladder.png",id),context.temp_allocator)
  testing.expect(t,img.SavePNG(surface,path))
 }
 ladder_map_picker=true;draw_ladder();testing.expect(t,img.SavePNG(surface,"analysis/map-picker.png"));ladder_map_picker=false
 ladder_picker_text(ladder_maps[0].name);choices:=ladder_map_choices();testing.expect(t,len(choices)>0,"Map names must be searchable");ladder_map_search_len=0
 social_profile_maps=true;social_profile_history=false;social_profile_tournaments=false;social_map_page=0
 ladder_copy(social_profile_name[:],"PreviewPlayer")
 append(&social_map_records,Social_Map_Record{game="warcraft2",mode="3v3",id=strings.clone(ladder_maps[0].id),name=strings.clone(ladder_maps[0].name),league="Gold",mmr=1327,tier=2,wins=18,losses=9,games=27,rank=4})
 social_draw_profile();_=sdl.RenderPresent(renderer);testing.expect(t,img.SavePNG(surface,"analysis/map-profile.png"))
 for &r in social_map_records {delete(r.id);delete(r.name)};delete(social_map_records);social_map_records=nil

}

