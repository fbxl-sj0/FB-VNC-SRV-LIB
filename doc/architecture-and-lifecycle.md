# Architecture and lifecycle

FB-VNC-SRV-LIB is a serial, caller-owned server library. It creates no worker threads and never takes control of the application's main loop. The application decides when to accept a viewer, when to process network input, and when to capture the current gfxlib work page.

## Source layout

| File | Responsibility |
| --- | --- |
| `src/fbvnc_server.bi` | Public types, constants, callback declarations, and API declarations |
| `src/common.bi` | Public option, event, pixel-format, server-state, and safety-limit definitions |
| `src/server.bi` | Public procedure declarations |
| `src/network.bas` | `OPEN TCP` transport and RFB integer helpers |
| `src/capture.bas` | gfxlib framebuffer capture and pixel conversion |
| `src/des.bas` | Classic VNC DES challenge-response support |
| `src/server.bas` | Lifecycle, RFB negotiation, message parsing, change detection, and server output |
| `src/main.bas` | Resizable backend-aware example application |
| `tests/` | Unit, capture, authentication, transport, and profiling programs |

Protocol parsing does not draw, framebuffer capture does not process input, and the public lifecycle layer does not contain encoding details. Keeping these boundaries narrow makes it possible to replace an application or board adapter without changing the RFB implementation.

## State progression

```text
FbVncServerInitialise
          |
          v
FbVncServerListen  ---- failure ----> close or retry Listen
          |
          v
FbVncServerAccept  ---- failure ----> listener remains available when possible
          |
          v
      connected
       |       |
       |       +--> Pump: parse input and queue events
       |       +--> Present: answer a pending framebuffer request
       |       +--> Update: Pump followed by Present
       |
       v
FbVncServerDisconnect
          |
          +--------------------------> Accept another viewer

FbVncServerClose closes both client and listener and releases all storage.
```

`FbVncServerAccept` is deliberately blocking. Once it returns successfully, `Pump`, `Present`, `Update`, event retrieval, and clipboard sending fit into an application-owned loop. `Pump` does not wait for new input, but `Present` and clipboard output can spend time in a TCP `PUT` when the peer or link is slow.

## Initialisation and ownership

The caller allocates the `FbVncServer` value. Call `FbVncServerInitialise` before first use, then call `FbVncServerClose` when the object is no longer needed. `Close` is also safe after a failed `Listen` or `Accept`.

The server value owns:

- the listener and current client file numbers;
- negotiated RFB and pixel-format state;
- receive and send buffers;
- the latest captured 32-bit framebuffer;
- the optional comparison framebuffer;
- queued input and clipboard events.

The caller must not copy an active `FbVncServer` by value. A copy would duplicate file numbers and pointers without transferring ownership.

## Accept and negotiation

`FbVncServerListen` validates the options, opens the listener, and stores the configuration required by later calls. It does not wait for a viewer.

`FbVncServerAccept` waits for one TCP client and completes the RFB handshake. It also reads the current `SCREEN` dimensions and captures the selected work page. Capturing at accept time gives the new viewer valid dimensions and initial pixels before it can request an update.

Only one client is active at a time. The client's Shared flag is recorded as protocol state, but it does not change this single-client ownership rule.

## Pump, Present, and Update

`FbVncServerPump` is the communications and decoder step. It reads currently available bytes, preserves incomplete messages for the next call, parses complete client messages, and places input into the event queue. A FreeBASIC `EOF` result means that no byte is waiting at that instant. `EOC` means that the peer ended the connection.

`FbVncServerPresent` is the rendering and transmit step. It does nothing unless a framebuffer request is pending and the configured frame-rate interval has elapsed. When work is due, it captures the selected gfxlib page, detects a resize or dirty region, converts pixels if necessary, and sends the response.

`FbVncServerUpdate` calls `Pump` and then `Present`. It is the normal choice for a single application loop. The separate calls exist for applications that want to process remote input before drawing the frame that answers the viewer.

```freebasic
if( FbVncServerPump( server, errorText ) = 0 ) then
    /' Handle the disconnect or error. '/
end if

while( FbVncServerNextEvent( server, eventData ) )
    /' Apply remote input to application state. '/
wend

/' Draw the new state into the selected work page here. '/

if( FbVncServerPresent( server, errorText ) = 0 ) then
    /' Handle the disconnect or error. '/
end if
```

## Threading rules

The library contains no mutexes because its public contract is serial. All calls that use the same server object must come from one thread at a time. `Accept`, `Present`, and `Update` must run on the thread permitted to call gfxlib on the target platform.

An application may have unrelated worker threads, but it must marshal VNC work back to the gfxlib-owning thread. If an application chooses to share a server object across threads, it must provide external locking around the entire public call. That arrangement does not remove the gfxlib thread-affinity requirement and is not the recommended scheduling model.

## Event queue behavior

The event queue holds 256 records. Consecutive pointer motion records are coalesced so a slow consumer receives the most recent location instead of a long trail of obsolete positions. When the queue cannot accept another event, the library increments `server.droppedEventCount` and keeps the connection alive.

Applications should drain events on every loop. A nonzero drop count means the application is not consuming input as quickly as the viewer produces it.

## Disconnection and recovery

`FbVncServerDisconnect` closes only the current client and resets negotiated client state. The listener and queued application events remain available. The application may inspect remaining events, then call `FbVncServerAccept` to wait for another viewer.

`FbVncServerClose` is the terminal operation. It closes client and listener files, frees capture and protocol buffers, clears stored strings and events, and returns the object to an inert state.

<!-- end of FB-VNC-SRV-LIB/doc/architecture-and-lifecycle.md -->
