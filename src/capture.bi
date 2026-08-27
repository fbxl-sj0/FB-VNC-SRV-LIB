/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: capture.bi

    Purpose:

        Declare SCREEN capture and RFB pixel conversion helpers.

    Responsibilities:

        - snapshot the current gfxlib work page into a 32-bit FB image
        - validate client-selected true-colour pixel formats
        - convert native 0x00RRGGBB pixels into RFB wire pixels

    This file intentionally does NOT contain:

        - TCP communication
        - RFB message framing
        - application event handling
'/

#ifndef FBVNC_SERVER_CAPTURE_BI
#define FBVNC_SERVER_CAPTURE_BI

#include once "common.bi"

declare sub FbVncPixelFormatInitialise( byref pixelFormat as FbVncPixelFormat )
declare function FbVncPixelFormatValid( byref pixelFormat as const FbVncPixelFormat, byref errorText as string ) as integer
declare function FbVncPixelFormatIsNative32( byref pixelFormat as const FbVncPixelFormat ) as integer
declare function FbVncEncodePixels( byval sourcePixels as const ulong ptr, byval pixelCount as integer, byref pixelFormat as const FbVncPixelFormat, byval destination as ubyte ptr, byval destinationBytes as ulongint, byref bytesWritten as ulongint, byref errorText as string ) as integer

declare function FbVncCaptureCurrentScreen( byref server as FbVncServer, byref dimensionsChanged as integer, byref errorText as string ) as integer
declare sub FbVncCaptureDestroy( byref server as FbVncServer )

#endif

/' end of capture.bi '/
