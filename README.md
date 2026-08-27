# FreeBASIC VNC Screen Server Library

`FB-VNC-SRV-LIB` is a pure FreeBASIC 1.20.3 library that presents the current gfxlib `SCREEN` framebuffer to one VNC viewer. It uses standard `OPEN TCP SERVER`, `TCP ACCEPT`, `ScreenPtr`, `ScreenLock`, `ImageCreate`, and `ImageInfo` operations. It contains no operating-system APIs and links no third-party libraries.

The static library serves RFB 3.3, 3.7, and 3.8 with Raw framebuffer rectangles and classic VNC authentication. It accepts the viewer's 8-bit, 16-bit, or 32-bit true-colour pixel format, reports resizable screens through the standard DesktopSize pseudo-encoding, and exposes keyboard, pointer, and clipboard messages through an application-owned event queue.

## Documentation

The [complete documentation set](doc/README.md) covers first use, the full public API, lifecycle and ownership, public binding and security, framebuffer memory and performance, RFB compatibility, microcontroller integration, testing, and portability.

## Build

```text
make
make test
make profile
make profile-compare
```

This creates:

- `libfbvncsrv.a`, the static library
- `fbvnc-server-demo`, a resizable SCREEN example using the default gfxlib2 backend

The default library uses gfxlib2 because paired capture profiling made it 2.3 to 2.5 times faster than gfxlib3 on the development system. All transport and protocol code remains standard FreeBASIC. Applications that need gfxlib3 can run `make gfx3`, which creates `libfbvncsrv-gfx3.a` and `fbvnc-server-demo-gfx3` without replacing the default artifacts.

Run the demo on an alternate port with:

```text
./fbvnc-server-demo 5999
```

Then connect a viewer to `127.0.0.1::5999`. An optional second argument replaces the default loopback bind host.

## Basic use

```freebasic
#include once "fbvnc_server.bi"

using fb

dim as FbVncServer server
dim as FbVncServerOptions options
dim as FbVncServerEvent eventData
dim as string errorText

screenres 800, 600, 32, 1, GFX_RESIZABLE

FbVncServerInitialise server
FbVncServerOptionsInitialise options

if( FbVncServerListen( server, options, errorText ) = 0 ) then
    print errorText
    end 1
end if

/' This call waits for one viewer. '/
if( FbVncServerAccept( server, errorText ) = 0 ) then
    print errorText
    FbVncServerClose server
    end 1
end if

do
	/' Batch a complete local frame without allocating a page-copy surface. '/
	screenlock
	/' Draw the application here. '/
	screenunlock

    if( FbVncServerUpdate( server, errorText ) = 0 ) then exit do

    while( FbVncServerNextEvent( server, eventData ) )
        /' Apply eventData to the application if desired. '/
    wend
loop

FbVncServerClose server
```

Compile an application with:

```text
fbc -O 2 -exx -i src application.bas libfbvncsrv.a
```

For a gfxlib3 application, build and link the matching archive:

```text
make gfx3
fbc -gfx3 -O 2 -exx -i src application.bas libfbvncsrv-gfx3.a
```

`FbVncServerAccept` is the only deliberately blocking lifecycle call. `FbVncServerUpdate` performs non-blocking client reads, responds to a pending framebuffer request, and returns control to the application. It must be called from the thread that owns gfxlib because it snapshots the current work page selected by `ScreenSet`.

The server does not inject remote input into the host. `FbVncServerNextEvent` returns `FBVNC_EVENT_KEY`, `FBVNC_EVENT_POINTER`, and `FBVNC_EVENT_CLIPBOARD` records so the application can apply them using its own portable input model. `FbVncServerSendClipboard` sends application text to the viewer without accessing the host clipboard.

## Network and security behavior

The default listener is `127.0.0.1::5900`. A caller can bind a particular public address or all interfaces without using a platform API:

```freebasic
options.bindHost = FBVNC_SERVER_BIND_ALL_IPV4
/' Use FBVNC_SERVER_BIND_ALL_IPV6 for an IPv6 wildcard listener. '/
```

Security is an explicit application policy. The default remains None-only for compatibility with a minimal local demo. A public application can require the standard RFB type 2 challenge-response exchange:

```freebasic
options.securityMode = FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED
options.password = "secret42"  /' Classic VNC permits one to eight bytes. '/
```

`FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH` offers both types to RFB 3.7 and 3.8 clients. An RFB 3.3 client cannot choose from a list, so the server selects VNC authentication whenever that mode makes it available.

The library creates non-repeating challenges with a private portable generator. A microcontroller with a hardware entropy source can replace it through `options.randomBytes`; the callback receives `options.randomBytesContext`, a 16-byte destination, and its byte count, and returns `-1` after filling the destination. This keeps board-specific entropy outside the portable library.

Classic VNC authentication is compatible, but it is not modern transport security. It uses an eight-byte DES password and does not encrypt framebuffer, input, or clipboard traffic. Public listeners should therefore be used on a network appropriate for that threat model or behind a secure tunnel.

The library deliberately serves one viewer at a time. After a disconnection, the application may call `FbVncServerAccept` again on the existing listener.

Incremental requests use framebuffer comparison because gfxlib has no portable dirty-region notification API. `options.detectChanges` defaults to enabled and retains one additional 32-bit framebuffer. A changed request receives the smallest bounding Raw rectangle; an unchanged request receives an empty update. If the extra allocation is unavailable, the server safely falls back to full requested rectangles. Set `options.detectChanges = 0` when memory is more important than bandwidth.

`options.maximumFramesPerSecond` defaults to 60 so a viewer cannot make an otherwise idle GUI capture hundreds of frames per second. Set it to `0` for no library-side limit or choose a lower value for a slower board.

## Profiling

`make profile` runs a capture microbenchmark and two localhost end-to-end sessions. `make profile-compare` runs the same workloads against gfxlib2 and gfxlib3. The transport workload compares full Raw updates with incremental updates while changing one pixel per frame. It prints measured frames per second and total transferred bytes instead of enforcing a machine-specific threshold.

On the development machine, gfxlib2 captured the 1280 by 720 workload in 0.657 to 0.759 ms per frame, while gfxlib3 required 1.637 to 1.736 ms. In the 120-frame incremental workload, change detection reduced transferred data from 421.88 MiB to 3.52 MiB. FreeBASIC's function profiler identified SCREEN capture as the remaining dominant CPU cost; mutexes are not involved because the server library intentionally retains a serial caller-owned model. The full paired record is in the viewer project's [performance findings](../doc/performance-findings-2026-08-27.md).

## Tests

`make test` checks true-colour wire conversion, captures real 8-bit, 16-bit, and 32-bit SCREEN modes, and runs end-to-end OPEN TCP sessions. The integration test binds the all-IPv4-interfaces address, verifies full and incremental Raw updates, and exchanges keyboard, pointer, and clipboard messages. The authentication test checks both successful and rejected passwords, a known DES vector, an application entropy callback, and RFB 3.3 and 3.8 handshakes.

<!-- end of README.md -->
