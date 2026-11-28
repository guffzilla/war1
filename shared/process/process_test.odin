package background_process

import "core:testing"
import "core:os"
import "core:strings"

@(test)
hidden_console_and_redirected_pipes :: proc(t: ^testing.T) {
 when ODIN_OS==.Windows {
  script:="Add-Type -Name NativeConsole -Namespace Arena -MemberDefinition '[System.Runtime.InteropServices.DllImport(\"kernel32.dll\")] public static extern System.IntPtr GetConsoleWindow();'; Write-Output ('console=' + [Arena.NativeConsole]::GetConsoleWindow().ToInt64()); [Console]::Error.WriteLine('redirected-error'); exit 7"
  result,out,errout,err:=Exec(os.Process_Desc{command=[]string{"C:/Windows/System32/WindowsPowerShell/v1.0/powershell.exe","-NoProfile","-NonInteractive","-Command",script}},context.allocator)
  defer {delete(out);delete(errout)}
  testing.expect(t,err==nil && result.exit_code==7,"Hidden helpers must preserve their exit code")
  testing.expect(t,strings.contains(string(out),"console=0"),"CREATE_NO_WINDOW must prevent a console from being allocated")
  testing.expect(t,strings.contains(string(errout),"redirected-error"),"Stderr must stay readable")
 }
}
