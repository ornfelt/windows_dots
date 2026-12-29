# transparent_taskbar.ps1

Makes the Windows 11 taskbar transparent or gruvbox dark. The app icons, the tray and the clock stay as they are.

## Install

```powershell
.\transparent_taskbar.ps1 -Install
```

Applies the settings now and at every logon, through a shortcut in the Startup folder. Run it once per PC: the
shortcut is not in any repo. `-Remove` undoes it.

## Settings

Hard-coded at the top of the script. Run `.\transparent_taskbar.ps1` after changing one.

| Setting | `$true` | `$false` |
| --- | --- | --- |
| `$TaskbarStyleEnabled` | the taskbar gets the look below | the normal Windows taskbar, at logon too |
| `$TaskbarUseCustomDll` | my own DLL paints it | TranslucentTB paints it |
| `$TaskbarGruvbox` | solid, in the colour of `$GruvboxDark` | the colour of `$Transparent` |

`$GruvboxDark` and `$Transparent` are `#RRGGBBAA`: `AA` is `00` for fully transparent, `FF` for solid.

`-Engine custom|translucenttb`, `-Background transparent|gruvbox` and `-Color '#RRGGBBAA'` override them for one run.

## What each engine needs

| | My own DLL | TranslucentTB |
| --- | --- | --- |
| Needs building | yes | no |
| Needs winget | no | yes, to install it |
| Must be on the PC | CMake, Visual Studio 2022 or newer with the C++ workload and a Windows 11 SDK, and the `my_cplusplus` repo | winget, or TranslucentTB from the Microsoft Store |
| Done by the script | builds the DLL when there is none | installs it when it is missing |
| Keeps running | nothing, Explorer loads the DLL | a process with a tray icon |
| After an Explorer restart | run the script again | comes back by itself |

- The DLL's project is `{code_root_dir}/dev/cpp/my_cplusplus/taskbar_tap`. After changing or pulling it, build it again
  with `.\transparent_taskbar.ps1 -Build`.
- CMake is missing: `winget install Kitware.CMake`.
- A Windows update can break either one. For TranslucentTB: `winget upgrade CharlesMilette.TranslucentTB`.

## Other commands

| Command | Does |
| --- | --- |
| `-Status` | shows the settings, what is running and whether the taskbar has the look |
| `-Stop` | the normal taskbar until the next logon |
| `-ShowCmd` | prints the commands instead of running them |

What the last logon run did: `%LOCALAPPDATA%\transparent_taskbar.log`.
