---
name: claude-box-dotnet
description: .NET setup in the claude-box container (installed SDKs, choosing a target framework, global and local tools, dev certs). Use before creating, building, testing or formatting a .NET project.
---

# .NET in claude-box

- SDKs 8.0, 9.0, 10.0 and 11.0 are installed side by side in `/usr/share/dotnet`
  (`dotnet --list-sdks`). The newest SDK is the default. Projects pick the runtime through
  `<TargetFramework>`, and `global.json` pins the SDK.
- Match the repo's existing target framework. For a new project with no stated preference, use
  `net10.0` (current LTS). .NET 8 and 9 reached end of support on 2026-11-10; they're kept only
  for existing code.
- `dotnet-ef` is preinstalled as a global tool. For other tools, prefer a local manifest
  (`dotnet new tool-manifest && dotnet tool install <tool>`) so they're recorded in the repo.
  Global tools installed at runtime are lost on exit.
- Standard checks: `dotnet build`, `dotnet test`, `dotnet format --verify-no-changes`.
- The NuGet package cache (`~/.nuget/packages`) persists across runs.
- The HTTPS dev cert isn't trusted by default. Run `dotnet dev-certs https` if a project needs it.
- To reach a running web app from the host, the user must start claude-box with
  `--port <host>:<container>`, and the app must listen on `0.0.0.0`, not `localhost`.
