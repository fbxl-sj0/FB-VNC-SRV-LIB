/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: test_pixel_format.bas

    Purpose:

        Verify portable Raw pixel conversion and format validation.

    Responsibilities:

        - check the default 32-bit little-endian wire layout
        - check RGB565 little-endian and big-endian output
        - reject overlapping or out-of-range channel masks

    This file intentionally does NOT contain:

        - a gfxlib window
        - network traffic
        - performance thresholds
'/

#include once "capture.bi"

dim as integer failures = 0
dim as FbVncPixelFormat pixelFormat
dim as ulong sourcePixels( 0 to 1 ) = { &h00123456u, &h00FF0000u }
dim as ubyte encoded( 0 to 7 )
dim as ulongint bytesWritten
dim as string errorText

FbVncPixelFormatInitialise pixelFormat
if( FbVncEncodePixels( @sourcePixels( 0 ), 2, pixelFormat, @encoded( 0 ), 8, bytesWritten, errorText ) = 0 ) then
	print "Default pixel conversion failed: "; errorText
	failures += 1
elseif( bytesWritten <> 8 orelse _
	encoded( 0 ) <> &h56 orelse encoded( 1 ) <> &h34 orelse encoded( 2 ) <> &h12 orelse encoded( 3 ) <> 0 orelse _
	encoded( 4 ) <> 0 orelse encoded( 5 ) <> 0 orelse encoded( 6 ) <> &hFF orelse encoded( 7 ) <> 0 ) then
	print "Default 32-bit pixels have the wrong wire layout."
	failures += 1
end if

pixelFormat.bitsPerPixel = 16
pixelFormat.depth = 16
pixelFormat.bigEndian = 0
pixelFormat.trueColour = 1
pixelFormat.redMaximum = 31
pixelFormat.greenMaximum = 63
pixelFormat.blueMaximum = 31
pixelFormat.redShift = 11
pixelFormat.greenShift = 5
pixelFormat.blueShift = 0
if( FbVncEncodePixels( @sourcePixels( 1 ), 1, pixelFormat, @encoded( 0 ), 2, bytesWritten, errorText ) = 0 orelse _
	encoded( 0 ) <> &h00 orelse encoded( 1 ) <> &hF8 ) then
	print "Little-endian RGB565 conversion failed: "; errorText
	failures += 1
end if

pixelFormat.bigEndian = 1
if( FbVncEncodePixels( @sourcePixels( 1 ), 1, pixelFormat, @encoded( 0 ), 2, bytesWritten, errorText ) = 0 orelse _
	encoded( 0 ) <> &hF8 orelse encoded( 1 ) <> &h00 ) then
	print "Big-endian RGB565 conversion failed: "; errorText
	failures += 1
end if

pixelFormat.bigEndian = 0
pixelFormat.greenShift = 11
if( FbVncPixelFormatValid( pixelFormat, errorText ) ) then
	print "An overlapping pixel format was accepted."
	failures += 1
end if

pixelFormat.greenShift = 5
pixelFormat.redShift = 15
if( FbVncPixelFormatValid( pixelFormat, errorText ) ) then
	print "An out-of-range pixel channel was accepted."
	failures += 1
end if

if( failures = 0 ) then print "RFB pixel-format test passed."
end failures

/' end of test_pixel_format.bas '/
