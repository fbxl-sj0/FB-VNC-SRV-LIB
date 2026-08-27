# API reference

Include the public interface with:

```freebasic
#include once "fbvnc_server.bi"
```

Unless stated otherwise, functions return `-1` on success and `0` on failure. A failing lifecycle or output function writes a stable explanation to `errorText`.

## `FbVncServerOptions`

Call `FbVncServerOptionsInitialise` before changing fields.

| Field | Default | Contract |
| --- | --- | --- |
| `bindHost` | `127.0.0.1` | Address or host passed to `OPEN TCP SERVER`. Use a wildcard constant for all interfaces. |
| `port` | 5900 | TCP port from 1 through 65535. |
| `backlog` | 1 | Listener backlog from 1 through 64. The library still serves one active viewer. |
| `desktopName` | `FreeBASIC SCREEN` | RFB desktop name, limited to 1 MiB. Empty selects the default. |
| `securityMode` | `FBVNC_SERVER_SECURITY_NONE_ONLY` | None-only, VNC-auth-required, or both. |
| `password` | empty | Required to contain one through eight bytes when VNC authentication is enabled. |
| `randomBytes` | `0` | Optional authentication challenge entropy callback. |
| `randomBytesContext` | `0` | Opaque value passed to `randomBytes`. |
| `detectChanges` | `-1` | Retains a previous framebuffer and minimizes incremental Raw updates. |
| `maximumFramesPerSecond` | 60 | Capture and presentation limit from 1 through 1000. Zero means unlimited. |

Wildcard bind constants:

```freebasic
FBVNC_SERVER_BIND_ALL_IPV4  /' "0.0.0.0" '/
FBVNC_SERVER_BIND_ALL_IPV6  /' "::" '/
```

Security policy constants:

```freebasic
FBVNC_SERVER_SECURITY_NONE_ONLY
FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED
FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH
```

## Random-byte callback

```freebasic
type FbVncRandomBytesFunction as function( _
	byval context as any ptr, _
	byval destination as ubyte ptr, _
	byval byteCount as integer _
) as integer
```

Fill exactly `byteCount` bytes and return `-1`. Return `0` on failure. The current authentication exchange requests 16 bytes. The destination is valid only during the callback. The callback executes synchronously inside `FbVncServerAccept` on the calling thread.

## Lifecycle

### `FbVncServerOptionsInitialise`

```freebasic
FbVncServerOptionsInitialise( options )
```

Sets every option to a valid documented default. Do not depend on an uninitialized FreeBASIC UDT containing suitable values.

### `FbVncServerInitialise`

```freebasic
FbVncServerInitialise( server )
```

Establishes the empty, disconnected state. Call it once before any other server operation.

### `FbVncServerListen`

```freebasic
result = FbVncServerListen( server, options, errorText )
```

Validates options, allocates the bounded receive buffer, and opens the listener. It does not accept a viewer. Calling it while already listening fails.

### `FbVncServerAccept`

```freebasic
result = FbVncServerAccept( server, errorText )
```

Blocks in standard `TCP ACCEPT`, captures the current SCREEN, negotiates RFB and security, sends `ServerInit`, and marks the viewer connected. It fails if no listener or SCREEN exists, if a viewer is already active, or if negotiation fails.

The listener remains open after a failed authentication or later disconnection, so the application may accept again.

### `FbVncServerPump`

```freebasic
result = FbVncServerPump( server, errorText )
```

Reads bytes already waiting on the client handle and processes at most 256 complete messages in one call. It does not wait for new bytes. Once it sees a framebuffer request, it preserves that request for `FbVncServerPresent` before parsing another request.

### `FbVncServerPresent`

```freebasic
result = FbVncServerPresent( server, errorText )
```

Returns success without work when no framebuffer request is pending. If the configured frame interval has not elapsed, it leaves the request pending and returns success.

When a request is ready, it captures SCREEN, handles resize, calculates the requested or dirty rectangle, sends one `FramebufferUpdate`, records the sent pixels for incremental comparison, and clears the request. A transport or capture failure disconnects the client.

The function does not wait for new client input. Its TCP `PUT` can still take time when a large Raw rectangle is sent to a slow peer.

### `FbVncServerUpdate`

```freebasic
result = FbVncServerUpdate( server, errorText )
```

Equivalent to calling Pump and then Present. It is the normal single-call event-loop API.

### `FbVncServerDisconnect`

```freebasic
FbVncServerDisconnect server
```

Closes only the active client and resets per-client protocol state. It keeps the listener and reusable allocations. Received events remain queued until the application drains them.

### `FbVncServerClose`

```freebasic
FbVncServerClose server
```

Disconnects the client, closes the listener, frees receive, send, capture, and comparison buffers, clears configuration strings, and clears the event queue.

### State queries

```freebasic
isListening = FbVncServerIsListening( server )
isConnected = FbVncServerIsConnected( server )
```

Each returns nonzero when the named state is active.

## Remote events

```freebasic
result = FbVncServerNextEvent( server, eventData )
```

Returns `-1` and removes the oldest event, or returns `0` after clearing `eventData` when the queue is empty.

| `eventType` | Relevant fields |
| --- | --- |
| `FBVNC_EVENT_KEY` | `keyDown`, `keySymbol` |
| `FBVNC_EVENT_POINTER` | `buttonMask`, `x`, `y` |
| `FBVNC_EVENT_CLIPBOARD` | `text` |

Key symbols are RFB/X11 keysyms, not gfxlib scan codes. Pointer button bits use the RFB convention: bits 0, 1, and 2 are left, middle, and right; later bits include wheel buttons. Coordinates are framebuffer coordinates supplied by the viewer.

The queue contains 256 records. Consecutive pointer messages replace the most recent queued pointer record because intermediate motion is normally not useful. Other events are never overwritten. When full, a new event is dropped and the public diagnostic `server.droppedEventCount` increments.

Treat all other `FbVncServer` fields as library-owned implementation state.

## Clipboard output

```freebasic
result = FbVncServerSendClipboard( server, text, errorText )
```

Sends one RFB `ServerCutText` message. The client must be connected and the text must not exceed 1 MiB. Empty text is valid. This function does not access a host clipboard.

## Advanced helper headers

`capture.bi`, `network.bi`, and `des.bi` expose focused helpers used by tests and internal modules. They are not included by `fbvnc_server.bi` and are not required by ordinary applications. Prefer the lifecycle API unless implementing or testing the library itself.

<!-- end of api-reference.md -->
