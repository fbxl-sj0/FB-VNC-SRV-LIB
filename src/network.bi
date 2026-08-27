/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: network.bi

    Purpose:

        Declare the portable OPEN TCP server transport helpers.

    Responsibilities:

        - create and accept FreeBASIC TCP server handles
        - distinguish EOC disconnection from EOF readiness
        - perform complete binary reads and writes
        - convert RFB integers to and from network byte order

    This file intentionally does NOT contain:

        - operating-system socket APIs
        - RFB protocol decisions
        - framebuffer capture
'/

#ifndef FBVNC_SERVER_NETWORK_BI
#define FBVNC_SERVER_NETWORK_BI

declare function FbVncNetListen( byref bindHost as const string, byval port as integer, byval backlog as integer, byref handle as integer, byref errorText as string ) as integer
declare function FbVncNetAccept( byval listenerHandle as integer, byref clientHandle as integer, byref errorText as string ) as integer
declare sub FbVncNetClose( byref handle as integer )
declare function FbVncNetHasData( byval handle as integer ) as integer
declare function FbVncNetConnectionEnded( byval handle as integer ) as integer
declare function FbVncNetReadSomeNow( byval handle as integer, byval buffer as ubyte ptr, byval maximumBytes as integer, byref bytesRead as integer, byref errorText as string ) as integer
declare function FbVncNetReadExact( byval handle as integer, byval buffer as ubyte ptr, byval byteCount as ulongint, byval timeoutMilliseconds as integer, byref errorText as string ) as integer
declare function FbVncNetWriteExact( byval handle as integer, byval buffer as const ubyte ptr, byval byteCount as ulongint, byref errorText as string ) as integer

declare function FbVncReadU16BE( byval buffer as const ubyte ptr ) as ushort
declare function FbVncReadU32BE( byval buffer as const ubyte ptr ) as ulong
declare sub FbVncWriteU16BE( byval buffer as ubyte ptr, byval value as ushort )
declare sub FbVncWriteU32BE( byval buffer as ubyte ptr, byval value as ulong )

#endif

/' end of network.bi '/
