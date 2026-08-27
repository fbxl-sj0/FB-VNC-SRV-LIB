# Getting started

## Build the library and demo

From `FB-VNC-SRV-LIB`:

```text
make
```

This creates:

- `libfbvncsrv.a`, the static library;
- `fbvnc-server-demo`, a resizable gfxlib2 example.

The default demo uses one CPU framebuffer page and brackets each complete draw with `ScreenLock` and `ScreenUnlock`. This avoids a local page copy competing with capture. Run `make gfx3` for separately named gfxlib3 library and demo artifacts.

Run the default loopback demo on port 5900:

```text
./fbvnc-server-demo
```

Use an alternate port and bind address:

```text
./fbvnc-server-demo 5999 127.0.0.1
```

The demo's first argument is the port and its optional second argument is the bind host. The demo deliberately keeps the default None-security policy. Applications choose their own policy through `FbVncServerOptions`.

## Minimal application

```freebasic
#include once "fbvnc_server.bi"
#include once "fbgfx.bi"

using fb

dim as FbVncServer server
dim as FbVncServerOptions options
dim as FbVncServerEvent remoteEvent
dim as string errorText
dim as integer running = -1

screenres 800, 600, 32, 1, GFX_RESIZABLE
if( screenptr = 0 ) then end 1

FbVncServerInitialise server
FbVncServerOptionsInitialise options
options.desktopName = "Board control panel"

if( FbVncServerListen( server, options, errorText ) = 0 ) then
	print errorText
	end 1
end if

/' TCP ACCEPT blocks until one viewer connects. '/
if( FbVncServerAccept( server, errorText ) = 0 ) then
	print errorText
	FbVncServerClose server
	end 1
end if

do while( running andalso FbVncServerIsConnected( server ) )
	/' Keep local presentation from observing a partially drawn CPU frame. '/
	screenlock
	line ( 0, 0 )-( 799, 599 ), rgb( 20, 25, 35 ), bf
	draw string ( 24, 24 ), "Served by pure FreeBASIC", rgb( 240, 240, 240 )
	screenunlock

	if( FbVncServerUpdate( server, errorText ) = 0 ) then exit do

	while( FbVncServerNextEvent( server, remoteEvent ) )
		select case remoteEvent.eventType
		case FBVNC_EVENT_KEY
			if( remoteEvent.keyDown andalso remoteEvent.keySymbol = &hFF1B ) then running = 0
		case FBVNC_EVENT_POINTER
			/' Apply remoteEvent.x, y, and buttonMask to the GUI model. '/
		case FBVNC_EVENT_CLIPBOARD
			/' Apply remoteEvent.text if the application uses clipboard text. '/
		end select
	wend

	sleep 2, 1
loop

if( len( errorText ) > 0 ) then print errorText
FbVncServerClose server
```

Compile it from the library directory:

```text
fbc -O 2 -exx -i src application.bas libfbvncsrv.a
```

For a gfxlib3 application, run `make gfx3`, compile with `-gfx3`, and link `libfbvncsrv-gfx3.a`.

## Initialization order

Always use this order:

1. Create the gfxlib `SCREEN` and select the intended work page.
2. Call `FbVncServerInitialise` on the server value.
3. Call `FbVncServerOptionsInitialise` before overriding options.
4. Call `FbVncServerListen` once.
5. Call `FbVncServerAccept` for a viewer.
6. Call `FbVncServerUpdate`, or the split Pump and Present functions, from the application loop.
7. Drain remote events.
8. Call `FbVncServerClose` on every exit path.

`FbVncServerAccept` captures SCREEN after the TCP accept so the dimensions in `ServerInit` are current. A valid gfxlib SCREEN must therefore exist before accepting.

## Selecting the framebuffer page

`ScreenPtr` refers to the current gfxlib work page selected by `ScreenSet`. The library captures that complete logical page, including areas outside a temporarily smaller resizable-window viewport.

For a single CPU page, bracket the application's complete draw with `ScreenLock` and `ScreenUnlock`; call the server only after unlocking. For double buffering, select a hidden work page, draw the full application frame there, and present it using the application's normal gfxlib page policy. The VNC server captures the selected work page, so call it before selecting a different work page and keep page ownership consistent throughout the loop.

Do not call `ScreenRes` merely because `EVENT_WINDOW_RESIZE` arrived. A resizable gfxlib SCREEN has already reallocated its logical pages before posting that event. The next server capture reads the new `ScreenInfo` dimensions and emits DesktopSize.

## Updating and reconnecting

`FbVncServerUpdate` combines a non-blocking client-message pump with presentation of one pending framebuffer request. It returns quickly when no request is pending or when the configured frame interval has not elapsed.

After a client disconnects, the listener remains available. Drain any queued events, then call `FbVncServerAccept` again to serve the next viewer. `FbVncServerClose` closes both client and listener and releases all buffers.

For applications that need to process input even when no frame should be captured, call `FbVncServerPump` every loop and call `FbVncServerPresent` at the point where SCREEN is ready.

<!-- end of getting-started.md -->
