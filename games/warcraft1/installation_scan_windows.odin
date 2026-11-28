#+build windows
package warcraft1

import "core:strings"
import windows "core:sys/windows"

foreign import installation_kernel32 "system:Kernel32.lib"
@(default_calling_convention="system")
foreign installation_kernel32 {
 @(link_name="GetLogicalDrives") installation_GetLogicalDrives :: proc "system"() -> u32 ---
 @(link_name="GetDriveTypeW") installation_GetDriveTypeW :: proc "system"(root: windows.wstring) -> u32 ---
}

installation_registry_string :: proc(key: windows.HKEY,name: string) -> string {
 value:=windows.utf8_to_wstring(name,context.temp_allocator)
 buffer: [32768]u16;bytes:=u32(size_of(buffer))
 if windows.RegGetValueW(key,nil,value,windows.RRF_RT_REG_SZ|windows.RRF_RT_REG_EXPAND_SZ,nil,&buffer[0],&bytes)!=0 {return ""}
 count:=0;for count<len(buffer) && buffer[count]!=0 {count+=1}
 text,_:=windows.utf16_to_utf8(buffer[:count],context.temp_allocator);return text
}
installation_platform_candidates :: proc(candidates: ^[dynamic]string) {
 subkey:=windows.utf8_to_wstring(`Software\Microsoft\Windows\CurrentVersion\Uninstall`,context.temp_allocator)
 for hive in ([2]windows.HKEY{windows.HKEY_LOCAL_MACHINE,windows.HKEY_CURRENT_USER}) {
  for view in ([2]u32{windows.KEY_WOW64_64KEY,windows.KEY_WOW64_32KEY}) {
   key: windows.HKEY
   if windows.RegOpenKeyExW(hive,subkey,0,windows.KEY_READ|view,&key)!=0 {continue}
   for index: u32=0;index<4096;index+=1 {
    name: [512]u16;length:=u32(len(name))
    result:=windows.RegEnumKeyExW(key,index,&name[0],&length,nil,nil,nil,nil)
    if result==259 {break};if result!=0 {continue}
    product: windows.HKEY
    if windows.RegOpenKeyExW(key,windows.wstring(&name[0]),0,windows.KEY_READ|view,&product)!=0 {continue}
    display:=strings.to_lower(installation_registry_string(product,"DisplayName"),context.temp_allocator)
    if display=="warcraft i remastered" || display=="warcraft i: remastered" {
     installation_add_candidate(candidates,installation_registry_string(product,"InstallLocation"))
    }
    windows.RegCloseKey(product)
   }
   windows.RegCloseKey(key)
  }
 }
 // Bounded common folders on local fixed drives, never a recursive disk scan.
 drives:=installation_GetLogicalDrives()
 for index: u32=0;index<26;index+=1 {
  if drives&(u32(1)<<index)==0 {continue}
  root:=string([]u8{u8('A')+u8(index),':','\\'})
  if installation_GetDriveTypeW(windows.utf8_to_wstring(root,context.temp_allocator))!=3 {continue}
  for suffix in ([8]string{"Warcraft I Remastered","Games/Warcraft I Remastered","Battle.net/Warcraft I Remastered","Battle.net/Games/Warcraft I Remastered","Blizzard/Warcraft I Remastered","Blizzard Games/Warcraft I Remastered","Program Files/Warcraft I Remastered","Program Files (x86)/Warcraft I Remastered"}) {
   installation_add_candidate(candidates,installation_join(root,suffix))
  }
 }
}
