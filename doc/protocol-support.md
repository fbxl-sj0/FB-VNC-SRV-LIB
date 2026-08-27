# Protocol support

FB-VNC-SRV-LIB implements the RFB subset needed to export a FreeBASIC gfxlib framebuffer and return portable application input. This document distinguishes negotiated support from extensions that are deliberately absent.

## Connection negotiation

The server supports RFB protocol versions 3.3, 3.7, and 3.8. It negotiates down to the newest supported version not newer than the viewer's proposal.

Supported security types are:

- type 1, None;
- type 2, classic VNC authentication.

RFB 3.7 and 3.8 can receive a list of types. RFB 3.3 requires the server to select one type directly. The configured behavior for each mode is described in [Networking and security](networking-and-security.md).

After authentication and ClientInit, ServerInit reports the current screen dimensions, the configured desktop name, and the server's native 32-bit true-colour pixel format.

## Client messages accepted

| Message | Behavior |
| --- | --- |
| SetPixelFormat | Accepts validated 8-bit, 16-bit, or 32-bit true-colour formats. Palette modes are rejected. |
| SetEncodings | Scans for DesktopSize support. Unknown encodings are ignored; Raw remains the server's framebuffer encoding. |
| FramebufferUpdateRequest | Stores the requested rectangle and incremental flag. A later `Present` answers it. |
| KeyEvent | Queues a key event containing the RFB key-down flag and 32-bit keysym. |
| PointerEvent | Queues the button mask and pointer coordinates. Consecutive pointer records may be coalesced. |
| ClientCutText | Queues bounded clipboard text for the application. |

Pixel formats are validated before their shifts and masks are used. Component maxima must describe non-overlapping true-colour fields that fit the selected bits per pixel. Byte order is honored when serializing values.

Client clipboard text is limited to 1 MiB. Larger declared payloads are rejected before allocation.

## Server messages sent

| Message or encoding | Behavior |
| --- | --- |
| FramebufferUpdate | Contains zero or more rectangles in response to a viewer request. |
| Raw encoding | Sends uncompressed pixels in the viewer's negotiated true-colour format. |
| DesktopSize pseudo-encoding | Announces a changed gfxlib `SCREEN` size when the viewer advertised support. |
| ServerCutText | Sends application-provided clipboard text through `FbVncServerSendClipboard`. |

An unchanged incremental request receives a FramebufferUpdate with zero rectangles. This is a completed response, not a stalled request.

## Update request rules

The server clips viewer requests to the current framebuffer and validates all arithmetic before allocating or copying. A non-incremental request asks for the requested area regardless of prior content. An incremental request allows change detection to send only the dirty bounding rectangle or an empty update.

Only one framebuffer request is held at a time. After parsing one, `Pump` stops before parsing further buffered messages. `Present` answers and clears that request, after which a later `Pump` may process the next one. This preserves one response for every pipelined framebuffer request without an unbounded request queue.

## Input representation

The library preserves RFB input instead of translating it through a host operating system:

- key events expose the RFB/X11 keysym unchanged;
- pointer events expose the RFB button bit mask and framebuffer-relative coordinates;
- wheel motion arrives through the standard RFB pointer button bits;
- clipboard events contain the received byte string.

The application decides how those values map to widgets, device controls, or its own input abstraction. This boundary is essential for platforms with no desktop input or clipboard API.

## Deliberately unsupported features

The current server does not implement:

- multiple simultaneous viewers;
- CopyRect, RRE, CoRRE, Hextile, ZRLE, Tight, JPEG, or other compressed server encodings;
- palette-based client pixel formats;
- TLS, VeNCrypt, SASL, or RFB protocol encryption;
- cursor-shape or pointer-position pseudo-encodings;
- continuous updates, Fence, extended clipboard, or file transfer extensions;
- host keyboard, pointer, or clipboard injection.

Compression formats require codecs or substantially more protocol machinery and are outside the pure standard-FreeBASIC baseline. The matching FB-VNC viewer accepts Raw and DesktopSize, so the two projects interoperate without optional extensions.

## Compatibility expectations

Conforming VNC viewers that accept Raw encoding and a standard true-colour format should be able to connect. A viewer must advertise DesktopSize if the application can resize its `SCREEN` while connected.

For a strict compatibility check, test at least one RFB 3.3 client and one RFB 3.8 client, exercise both None and VNC authentication as appropriate, request a non-default pixel format, resize the screen, and exchange input plus clipboard messages.

<!-- end of FB-VNC-SRV-LIB/doc/protocol-support.md -->
