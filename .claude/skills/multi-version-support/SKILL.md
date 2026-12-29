---
name: multi-version-support
description: "Use when code, a script or a build fails or has to change because of the installed .NET, Java, PowerShell, Python, C# / C++ language, Android SDK or similar version, when picking the version a project targets, when creating or fixing Android build scripts, and when a project needs a build / run script (run-<name>.ps1 + .sh). Support both versions instead of porting to the installed one, use a modern (LTS) version and its features, keep version checks fast, and don't break other PCs or OSes."
---

# Support several versions, not just the installed one

The user has several PCs, on Windows and Linux, with different versions installed. What gets fixed on one of
them should keep working on the others.

These are guidelines, not strict rules: follow them to a reasonable degree, and don't add support for versions
that nobody uses.

Do not apply this skill when translating a project from one language to another, unless the user asks for it -
the port's own rules pick the version there.

## When a version is in the way

When some code or script needs to change because of the .NET, Java, PowerShell, Python, ... version, or the
C# / C++ / ... language version:

1. Try to adjust it so that both versions work. Don't just port it to the installed version.
2. If both can't be supported in a reasonable way (it would need two architectures, or most of the code twice),
   check with the user before changing it.
3. Say which versions and OSes it was tested with, and which not.

## Which version a project targets

- Use a modern version unless explicitly told otherwise: the newest LTS where there is one (.NET, Java, Node),
  otherwise a current stable one. Look up what is LTS now instead of trusting memory.
- Use the new features of that version where they are appropriate: dependency injection, pattern matching,
  records, central package versions in `Directory.Packages.props`, and the like in other languages. Where an
  older version is supported too, only what both have, or behind a version check.

What to do when the project and the PC don't match (.NET as the example, the same approach for other languages):

| Project supports | PC has | Do |
| --- | --- | --- |
| .NET 8 | .NET 9 | Go ahead: add .NET 9 to the csproj, so that both are supported. |
| .NET 10 only | .NET 9 only | Ask the user: upgrade .NET on the PC, or alter the csproj to support both? |

Ask before installing or upgrading an SDK, JDK or runtime on the PC.

## .NET

- Several targets: `<TargetFrameworks>net8.0;net9.0</TargetFrameworks>`. An SDK can't build a newer target than
  itself, so when another PC only has the older SDK, add the newer target by condition (works in a csproj and in
  `Directory.Build.props`):

  ```xml
  <TargetFrameworks>net8.0</TargetFrameworks>
  <TargetFrameworks Condition="$([MSBuild]::VersionGreaterThanOrEquals('$(NETCoreSdkVersion)', '9.0'))">$(TargetFrameworks);net9.0</TargetFrameworks>
  ```

- With several targets, `dotnet run` and `dotnet publish` need `-f <framework>`, so update the scripts, aliases
  and completions that start the project.
- If only the runtime is missing (a .NET 8 exe on a PC with just the .NET 9 runtime),
  `<RollForward>Major</RollForward>` can be enough.

## Version checks

A check should be fast: decided at compile time when possible, otherwise a constant or a value that is read only
once. Never look the version up in a loop or on every call.

```csharp
#if NET10_0_OR_GREATER
...
#else
...
#endif
```

Use the `_OR_GREATER` symbols: `#if NET10_0` is true for .NET 10 only, so .NET 11 would get the `#else` branch.

| Language | Check |
| --- | --- |
| C# | `#if NET10_0_OR_GREATER`; `<LangVersion>` for the language version |
| C / C++ | `__cplusplus` / `_MSVC_LANG`, or better the feature macros (`#ifdef __cpp_lib_format`) |
| Rust | `rust-version` in `Cargo.toml`; a `cfg` set by `build.rs` |
| Go | build tags (`//go:build go1.27`) |
| Java | a `static final` from `Runtime.version().feature()`; `--release <n>` builds for an older version with a newer JDK |
| Android | `Build.VERSION.SDK_INT >= Build.VERSION_CODES.<X>` |
| Python | a module constant: `HAS_X = sys.version_info >= (3, 12)` |
| PowerShell | once at the top: `$IsPS7 = $PSVersionTable.PSVersion.Major -ge 7` |

Newer syntax can't be guarded by a check in the same file, since an older version already fails to parse it
(`? :` and `&&` in Windows PowerShell 5.1, `match` in Python before 3.10). Use syntax that both know there, or a
separate file.

## Android apps

The user has different versions of Android Studio (and of the SDK) on different PCs, and upgrades to another
phone every now and then. The goal: every app works on as many Android versions as possible, and its build
scripts work on both Windows and Linux with as many Android Studio / SDK versions as possible. Tweak settings
and build scripts as needed to get there.

- The existing build scripts might only have been tested on other PCs. When one fails on the current PC, fix it
  in a way that doesn't break it on other PCs or the other OS: keep the lookups that are there and add to them.
- Look paths and versions up instead of hard-coding one PC's: an argument first, then the env vars
  (`ANDROID_HOME`, `ANDROID_SDK_ROOT`, `JAVA_HOME`), the usual dirs of both OSes and `PATH`. What isn't found is
  named, together with how to install it.
- Take the Gradle version from the app's `gradle-wrapper.properties` and the phone's version from
  `adb shell getprop ro.build.version.sdk`. The newest JDK isn't always right: each Gradle / Android Gradle
  Plugin version has a highest JDK it runs on.
- Keep `minSdk` as low as the app reasonably allows, and guard newer APIs with `SDK_INT`.
- A fix in a `.ps1` goes into its `.sh` twin too, and the other way round.

## Build / run scripts

Some projects have a pair of build / run scripts: where the build needs some configuration or dependencies, or
where a script is useful for an alias (`.zshrc` / PowerShell profile) that makes sure the latest version is run.
Follow these when a project needs one:

- `{code_root_dir}/dev/c/WecTerm/run-custom-wecterm.ps1` / `.sh`
- `{code_root_dir}/dev/rs/rim/run-rim.ps1` / `.sh`

What they have in common:

- A `.ps1` and a `.sh` with the same options: build and run (`-Build` / `--build`), only rebuild
  (`-Build -NoRun` / `--build --no-run`), another checkout (`-Path` / `--path`), print the commands instead of
  running them (`-ShowCmd` / `--show-cmd`), and help.
- The default checkout is the script's own dir. The tools and the build dir are looked up, and a missing one gives
  a message with how to install it.
- What a certain PC or OS needs (an env var, another cmake) is handled in the script, only where it applies.
- On Windows a running exe can't be overwritten: it is renamed aside before the build, and put back if that fails.

`script-cli-conventions`, `script-colored-prints` and `shell-completions` apply to them too.

## Examples how to apply

User prompt examples that should use this skill:

```text
This doesn't build here, I only have .NET 9 on this PC.
```

```text
The script fails in Windows PowerShell but works in pwsh.
```

```text
Build the Android apps to my new phone from this PC.
```

Expected application:

- Make it work on this PC without breaking the versions, PCs and OSes it already worked on.
- Ask when supporting both isn't reasonable, or when something would have to be installed or upgraded.
- Keep the version check at compile time, or read once.
