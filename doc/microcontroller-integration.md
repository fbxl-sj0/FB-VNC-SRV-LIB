# Microcontroller integration

## Intended arrangement

The library is designed for a board on which FreeBASIC and gfxlib provide the application framebuffer:

```text
board GUI model
      |
      v
draw current state into SCREEN work page
      |
      +---------------------> local display, if present
      |
      v
FB-VNC-SRV-LIB captures SCREEN
      |
      v
standard OPEN TCP RFB session
      |
      v
desktop or portable VNC viewer
```

Remote input comes back as application events. The board updates its own GUI model and redraws. No attempt is made to synthesize an operating-system mouse or keyboard.

## Recommended configuration

For a board intentionally reachable from its network:

```freebasic
FbVncServerOptionsInitialise options
options.bindHost = FBVNC_SERVER_BIND_ALL_IPV4
options.port = 5900
options.desktopName = "Controller GUI"
options.securityMode = FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED
options.password = "ctrl123"
options.detectChanges = -1
options.maximumFramesPerSecond = 30
```

A 20 to 30 fps cap is usually sufficient for controls, meters, and menus and can materially reduce capture load. Set zero only when the application deliberately wants every request serviced without a library-side cap.

## Supplying board entropy

If the board has an entropy peripheral or a platform service already owned by the application, adapt it through the portable callback rather than adding a platform dependency to the library:

```freebasic
private function BoardRandomBytes( _
	byval context as any ptr, _
	byval destination as ubyte ptr, _
	byval byteCount as integer _
) as integer
	if( destination = 0 orelse byteCount < 1 ) then return 0

	for byteIndex as integer = 0 to byteCount - 1
		/' BoardEntropyByte is supplied by the board application. '/
		destination[byteIndex] = BoardEntropyByte( context )
	next byteIndex

	return -1
end function

options.randomBytes = @BoardRandomBytes
options.randomBytesContext = @boardEntropyState
```

The placeholder `BoardEntropyByte` is not part of FB-VNC-SRV-LIB. Replace it with the board's existing source and test that the callback always fills all 16 requested bytes. If the callback returns zero, authentication is aborted and the client is closed.

The built-in fallback generator avoids repeated challenges during an ordinary run, but it is not a cryptographic random-number generator. Classic VNC authentication itself is also limited and does not encrypt the session.

## Event-loop pattern

Keep all server calls on the same thread as gfxlib. A useful split loop is:

```freebasic
if( FbVncServerPump( server, errorText ) = 0 ) then
	/' Handle disconnect and later accept another viewer. '/
end if

while( FbVncServerNextEvent( server, remoteEvent ) )
	ApplyRemoteEventToGuiModel remoteEvent
wend

if( guiNeedsRedraw ) then
	screenlock
	DrawCompleteGuiFrame
	screenunlock
end if

if( FbVncServerPresent( server, errorText ) = 0 ) then
	/' Handle disconnect. '/
end if
```

Pump is non-blocking. Present is also non-blocking with respect to incoming data, but a large `PUT` can take as long as the TCP runtime needs to transfer the rectangle. The one deliberate wait is `FbVncServerAccept`.

The example uses one CPU framebuffer page. If the board GUI already uses separate gfxlib pages, retain its page policy and call Present while the completed page is still the selected work page. Do not add a GPU surface or page copy solely for VNC capture.

## Input mapping

Treat `FbVncServerEvent` as another input source beside local buttons, touch, or keyboard hardware:

- map pointer coordinates into the same widgets used by local touch input;
- apply button transitions from `buttonMask`;
- translate only the X11 keysyms the application needs;
- decide explicitly whether incoming clipboard text is meaningful for the device.

Consecutive pointer moves are coalesced, which prevents a slow board from filling its event queue with obsolete positions. Monitor `server.droppedEventCount` during development to discover sustained input overload.

## Memory planning

For a `W` by `H` screen, the main allocations are:

| Allocation | Approximate size |
| --- | --- |
| 32-bit capture image | `4 * W * H` bytes |
| Previous framebuffer when change detection is enabled | `4 * W * H` bytes |
| Pixel conversion/send buffer | Up to `4 * W * H` bytes when conversion or packing is needed |
| Receive buffer | Slightly more than 1 MiB |
| Event queue and state | Small compared with framebuffer storage |

The native 32-bit full-width path sends the capture image directly and may avoid allocating the large send buffer. A conservative worst-case budget is therefore about `12 * W * H` bytes plus gfxlib pages and protocol storage.

On a memory-limited board:

1. choose the smallest useful logical SCREEN;
2. use 32-bit SCREEN if memory permits, because it has the fastest capture and send path;
3. set `detectChanges = 0` to save one framebuffer when bandwidth is acceptable;
4. limit the viewer to the board's intended pixel format and workload during validation;
5. check every SCREEN and server return value rather than assuming an allocation succeeded.

## Reconnection policy

The server accepts one viewer at a time. When Update reports a disconnect, the application can continue its local GUI, drain queued events, and return to `FbVncServerAccept` when it is ready to wait for another viewer. The listener does not need to be recreated.

If the board cannot afford a blocking accept in its main control loop, coordinate that policy at the application level. The server object itself is not internally synchronized, and `FbVncServerAccept` captures gfxlib SCREEN, so do not call different server functions concurrently without a carefully documented owner and synchronization design.

<!-- end of microcontroller-integration.md -->
