/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: common.bi

    Purpose:

        Define the public configuration, event, and server state types.

    Responsibilities:

        - centralize protocol and allocation safety limits
        - describe the RFB pixel format negotiated with one viewer
        - store the library state supplied by the calling application
        - define portable keyboard, pointer, and clipboard events

    This file intentionally does NOT contain:

        - OPEN TCP operations
        - RFB packet processing
        - gfxlib framebuffer access
'/

#ifndef FBVNC_SERVER_COMMON_BI
#define FBVNC_SERVER_COMMON_BI

const FBVNC_SERVER_VERSION = "0.2"
const FBVNC_SERVER_DEFAULT_BIND_HOST = "127.0.0.1"
/' Explicit wildcard addresses keep public binding a deliberate application choice. '/
const FBVNC_SERVER_BIND_ALL_IPV4 = "0.0.0.0"
const FBVNC_SERVER_BIND_ALL_IPV6 = "::"
const FBVNC_SERVER_DEFAULT_PORT = 5900
const FBVNC_SERVER_DEFAULT_NAME = "FreeBASIC SCREEN"

const FBVNC_SERVER_SECURITY_NONE_ONLY = 0
const FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED = 1
const FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH = 2

/'
    These limits are checked before allocation or length arithmetic. The
    framebuffer limit permits a 16,384 by 8,192 32-bit screen while preventing
    a malformed request from consuming all address space on a 32-bit target.
'/
const FBVNC_SERVER_MAX_DIMENSION = 16384
const FBVNC_SERVER_MAX_FRAMEBUFFER_BYTES = 536870912u
const FBVNC_SERVER_MAX_CLIPBOARD_BYTES = 1048576
const FBVNC_SERVER_MAX_DESKTOP_NAME_BYTES = 1048576
const FBVNC_SERVER_MAX_ENCODING_COUNT = 1024
const FBVNC_SERVER_RECEIVE_BYTES = FBVNC_SERVER_MAX_CLIPBOARD_BYTES + 8
const FBVNC_SERVER_EVENT_QUEUE_SIZE = 256

const FBVNC_EVENT_NONE = 0
const FBVNC_EVENT_KEY = 1
const FBVNC_EVENT_POINTER = 2
const FBVNC_EVENT_CLIPBOARD = 3

/'
    Optional challenge entropy callback

    Return -1 after filling every requested byte or return 0 on failure. A
    board may use this hook to supply hardware entropy without introducing a
    platform dependency into the library. The destination remains valid only
    for the duration of the callback.
'/
type FbVncRandomBytesFunction as function( _
	byval context as any ptr, _
	byval destination as ubyte ptr, _
	byval byteCount as integer _
) as integer

/'
    Server configuration

    Initialise this record before changing individual fields. Change detection
    retains one additional 32-bit framebuffer and is enabled by default. A
    zero maximumFramesPerSecond removes the default 60-frame presentation cap.
'/
type FbVncServerOptions
	bindHost as string
	port as integer
	backlog as integer
	desktopName as string
	securityMode as integer
	password as string
	randomBytes as FbVncRandomBytesFunction
	randomBytesContext as any ptr
	detectChanges as integer
	maximumFramesPerSecond as integer
end type

type FbVncPixelFormat
	bitsPerPixel as ubyte
	depth as ubyte
	bigEndian as ubyte
	trueColour as ubyte
	redMaximum as ushort
	greenMaximum as ushort
	blueMaximum as ushort
	redShift as ubyte
	greenShift as ubyte
	blueShift as ubyte
end type

type FbVncServerEvent
	eventType as integer
	keyDown as integer
	keySymbol as ulong
	buttonMask as ubyte
	x as integer
	y as integer
	text as string
end type

/'
    Server ownership

    One FbVncServer belongs to one application thread. FbVncServerUpdate reads
    OPEN TCP state and captures SCREEN on that thread. The library never starts
    hidden workers, so callers may add their own threading without making
    gfxlib calls from a non-window thread.
'/
type FbVncServer
	listenerHandle as integer
	clientHandle as integer
	listening as integer
	connected as integer
	protocolMinor as integer
	clientShared as integer
	bindHost as string
	port as integer
	desktopName as string
	securityMode as integer
	password as string
	randomBytes as FbVncRandomBytesFunction
	randomBytesContext as any ptr
	challengeState as ulongint
	detectChanges as integer
	maximumFramesPerSecond as integer
	lastCaptureAt as double
	lastCaptureTimeValid as integer
	announcedWidth as integer
	announcedHeight as integer
	clientSupportsDesktopSize as integer
	pixelFormat as FbVncPixelFormat
	updateRequested as integer
	requestIncremental as integer
	requestX as integer
	requestY as integer
	requestWidth as integer
	requestHeight as integer
	receiveData as ubyte ptr
	receiveOffset as integer
	receiveCount as integer
	sendData as ubyte ptr
	sendCapacity as ulongint
	captureImage as any ptr
	capturePixels as ulong ptr
	captureWidth as integer
	captureHeight as integer
	capturePitch as integer
	previousPixels as ulong ptr
	previousCapacity as ulongint
	previousWidth as integer
	previousHeight as integer
	previousValid as integer
	events( 0 to FBVNC_SERVER_EVENT_QUEUE_SIZE - 1 ) as FbVncServerEvent
	eventHead as integer
	eventTail as integer
	eventCount as integer
	droppedEventCount as ulong
end type

#endif

/' end of common.bi '/
