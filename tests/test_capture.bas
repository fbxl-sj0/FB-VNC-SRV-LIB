/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: test_capture.bas

    Purpose:

        Verify SCREEN snapshot conversion at common gfxlib colour depths.

    Responsibilities:

        - capture indexed 8-bit, RGB565 16-bit, and 32-bit work pages
        - verify dimensions, pitch, and selected pixel colours
        - ensure capture storage is safely reusable across SCREEN mode changes

    This file intentionally does NOT contain:

        - TCP communication
        - RFB packet framing
        - interactive input
'/

#include once "fbvnc_server.bi"
#include once "capture.bi"
#include once "fbgfx.bi"

using fb

const TEST_CAPTURE_WIDTH = 20
const TEST_CAPTURE_HEIGHT = 14
const TEST_CAPTURE_X = 3
const TEST_CAPTURE_Y = 4

private sub CheckCaptureDepth( byref server as FbVncServer, byval colourDepth as integer, byref failures as integer )
	dim as integer dimensionsChanged
	dim as string errorText
	dim as ulong expectedColour
	dim as ulong actualColour

	if( screenres( TEST_CAPTURE_WIDTH, TEST_CAPTURE_HEIGHT, colourDepth ) <> 0 ) then
		failures += 1
		exit sub
	end if
	select case colourDepth
	case 8
		palette 1, 255, 0, 0
		line ( 0, 0 )-( TEST_CAPTURE_WIDTH - 1, TEST_CAPTURE_HEIGHT - 1 ), 0, bf
		pset ( TEST_CAPTURE_X, TEST_CAPTURE_Y ), 1
		expectedColour = &h00FF0000u
	case 16
		line ( 0, 0 )-( TEST_CAPTURE_WIDTH - 1, TEST_CAPTURE_HEIGHT - 1 ), rgb( 0, 0, 0 ), bf
		pset ( TEST_CAPTURE_X, TEST_CAPTURE_Y ), rgb( 0, 255, 0 )
		expectedColour = &h0000FF00u
	case 32
		line ( 0, 0 )-( TEST_CAPTURE_WIDTH - 1, TEST_CAPTURE_HEIGHT - 1 ), rgb( 0, 0, 0 ), bf
		pset ( TEST_CAPTURE_X, TEST_CAPTURE_Y ), rgb( 20, 40, 220 )
		expectedColour = &h001428DCu
	end select

	if( FbVncCaptureCurrentScreen( server, dimensionsChanged, errorText ) = 0 ) then
		failures += 1
		exit sub
	end if
	if( server.captureWidth <> TEST_CAPTURE_WIDTH orelse _
		server.captureHeight <> TEST_CAPTURE_HEIGHT orelse _
		server.capturePitch < TEST_CAPTURE_WIDTH * 4 ) then
		failures += 1
		exit sub
	end if
	actualColour = cptr( ulong ptr, _
		cptr( ubyte ptr, server.capturePixels ) + culngint( TEST_CAPTURE_Y ) * server.capturePitch _
	)[TEST_CAPTURE_X]
	if( actualColour <> expectedColour ) then failures += 1
end sub

dim as FbVncServer server
dim as integer failures = 0

FbVncServerInitialise server
CheckCaptureDepth server, 8, failures
CheckCaptureDepth server, 16, failures
CheckCaptureDepth server, 32, failures
FbVncCaptureDestroy server
screen 0

if( failures = 0 ) then
	print "SCREEN capture-depth test passed."
else
	print "SCREEN capture-depth failures:"; failures
end if
end failures

/' end of test_capture.bas '/
