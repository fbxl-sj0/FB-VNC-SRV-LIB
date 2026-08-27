/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: perf_capture.bas

    Purpose:

        Measure the cost of capturing a representative 32-bit SCREEN.

    Responsibilities:

        - create a 1280 by 720 gfxlib framebuffer
        - time repeated snapshots using the public capture path
        - report frame time, frame rate, and source-pixel throughput

    This file intentionally does NOT contain:

        - TCP communication
        - pass or fail performance thresholds
        - platform-specific profilers or timers
'/

#include once "fbvnc_server.bi"
#include once "capture.bi"
#include once "fbgfx.bi"

using fb

const PERF_WIDTH = 1280
const PERF_HEIGHT = 720
const PERF_WARMUP_FRAMES = 20
const PERF_MEASURED_FRAMES = 240

dim as FbVncServer server
dim as integer dimensionsChanged
dim as string errorText
dim as double startedAt
dim as double elapsedSeconds
dim as double millisecondsPerFrame
dim as double framesPerSecond
dim as double megapixelsPerSecond
dim as ulong checksum = 0

if( screenres( PERF_WIDTH, PERF_HEIGHT, 32 ) <> 0 orelse screenptr = 0 ) then
	print "The capture profile could not create its gfxlib SCREEN."
	end 1
end if

line ( 0, 0 )-( PERF_WIDTH - 1, PERF_HEIGHT - 1 ), rgb( 17, 34, 51 ), bf
line ( 100, 100 )-( 900, 600 ), rgb( 180, 90, 45 ), bf

FbVncServerInitialise server
for frameIndex as integer = 1 to PERF_WARMUP_FRAMES
	if( FbVncCaptureCurrentScreen( server, dimensionsChanged, errorText ) = 0 ) then
		print errorText
		FbVncCaptureDestroy server
		screen 0
		end 1
	end if
next frameIndex

startedAt = timer
for frameIndex as integer = 1 to PERF_MEASURED_FRAMES
	if( FbVncCaptureCurrentScreen( server, dimensionsChanged, errorText ) = 0 ) then
		print errorText
		FbVncCaptureDestroy server
		screen 0
		end 1
	end if
	/' Keep the captured image observable so an optimizing compiler cannot discard it. '/
	checksum xor= server.capturePixels[( frameIndex * 7919 ) mod ( PERF_WIDTH * PERF_HEIGHT )]
next frameIndex
elapsedSeconds = timer - startedAt
if( elapsedSeconds < 0 ) then elapsedSeconds += 86400.0

if( elapsedSeconds > 0 ) then
	millisecondsPerFrame = elapsedSeconds * 1000.0 / PERF_MEASURED_FRAMES
	framesPerSecond = PERF_MEASURED_FRAMES / elapsedSeconds
	megapixelsPerSecond = cdbl( PERF_WIDTH ) * PERF_HEIGHT * PERF_MEASURED_FRAMES / elapsedSeconds / 1000000.0
end if

FbVncCaptureDestroy server
screen 0

print using "Capture: ##.### ms/frame, ####.## frames/s, ####.## MPixels/s"; _
	millisecondsPerFrame; framesPerSecond; megapixelsPerSecond
print "Checksum: &h"; hex( checksum, 8 )

/' end of perf_capture.bas '/
