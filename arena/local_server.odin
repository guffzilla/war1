package main

import background "../shared/process"

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"

// An explicit service override keeps hosted and isolated fixture launches
// unchanged. Normal desktop launches start or reuse the local test service.
start_local_service :: proc() {
 configured,exists:=os.lookup_env("WRA_AUTH_URL",context.temp_allocator)
 if exists && configured!="" {return}
 _=os.set_env("WRA_LOCAL_TEST","1")
 pref:=sdl.GetPrefPath("wcarena","Warcraft Arena")
 if pref==nil {status="Could not locate local test data. Offline play remains available.";_=os.set_env("WRA_AUTH_URL","http://127.0.0.1:1");return}
 defer sdl.free(pref)
 helper:="war1-network.exe" when ODIN_OS==.Windows else "war1-network"
 executable:=resolve(helper)
 defer delete(executable)
 state,out,errout,err:=background.Exec(os.Process_Desc{command=[]string{executable,"local-server","-data-dir",string(cstring(pref))}},context.temp_allocator)
 result: struct {auth_url: string}
 if err!=nil || state.exit_code!=0 || json.unmarshal(out,&result,allocator=context.temp_allocator)!=nil || result.auth_url!="http://127.0.0.1:4289" {
  detail:=strings.trim_space(string(errout));if detail=="" {detail="service could not start"}
  status=fmt.aprintf("Local test server unavailable: %s",detail);_=os.set_env("WRA_AUTH_URL","http://127.0.0.1:1");return
 }
 _=os.set_env("WRA_AUTH_URL",result.auth_url)
 if os.get_env("WRA_SERVER_URL",context.temp_allocator)=="" {_=os.set_env("WRA_SERVER_URL","http://127.0.0.1:4290")}
}
