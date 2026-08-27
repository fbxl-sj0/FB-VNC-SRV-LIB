/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: main.bas

    Purpose:

        Demonstrate serving an animated, resizable SCREEN framebuffer.

    Responsibilities:

        - create and draw a portable gfxlib demonstration window
        - accept one VNC viewer through the library
        - call the serial update API from the gfxlib owner thread
        - display remote pointer, key, and clipboard activity

    This file intentionally does NOT contain:

        - RFB packet parsing
        - OPEN TCP calls
        - platform-specific input or window APIs
'/

#include once "fbvnc_server.bi"
#include once "fbgfx.bi"

using fb

const DEMO_INITIAL_WIDTH = 800
const DEMO_INITIAL_HEIGHT = 600
const DEMO_COLOR_DEPTH = 32
#Ifdef __FB_GFXLIB3__
const DEMO_PAGE_COUNT = 2
#Else
/' gfxlib2 capture is fastest and most reliable without a local page copy. '/
const DEMO_PAGE_COUNT = 1
#EndIf
/' Keep local presentation from competing with VNC SCREEN capture. '/
const DEMO_MAXIMUM_FRAMES_PER_SECOND = 60
const DEMO_FRAME_INTERVAL_SECONDS = 1.0 / DEMO_MAXIMUM_FRAMES_PER_SECOND

dim as FbVncServer server
dim as FbVncServerOptions options
dim as FbVncServerEvent remoteEvent
dim as Event windowEvent
dim as string errorText
dim as string lastRemoteEvent = "No remote input yet"
dim as integer running = -1
dim as integer remoteX
dim as integer remoteY
dim as ubyte remoteButtons
dim as integer screenWidth
dim as integer screenHeight
dim as double startedAt = timer
dim as double lastFrameAt
dim as integer lastFrameTimeValid

private function DemoElapsedSeconds( byval earlierTime as double ) as double
	dim as double elapsed = timer - earlierTime

	/' TIMER wraps at midnight on every supported FreeBASIC target. '/
	if( elapsed < 0.0 ) then elapsed += 86400.0
	return elapsed
end function

FbVncServerInitialise server
FbVncServerOptionsInitialise options
if( len( command( 1 ) ) > 0 ) then options.port = valint( command( 1 ) )
if( len( command( 2 ) ) > 0 ) then options.bindHost = command( 2 )
options.desktopName = "FreeBASIC VNC server demo"

screenres DEMO_INITIAL_WIDTH, DEMO_INITIAL_HEIGHT, DEMO_COLOR_DEPTH, DEMO_PAGE_COUNT, GFX_RESIZABLE
if( screenptr = 0 ) then
	print "Unable to create the gfxlib demo window."
	end 1
end if
#Ifdef __FB_GFXLIB3__
screenset 1, 0
#EndIf
screencontrol SET_WINDOW_TITLE, "FreeBASIC VNC server demo"

#Ifndef __FB_GFXLIB3__
screenlock
#EndIf
line ( 0, 0 )-( DEMO_INITIAL_WIDTH - 1, DEMO_INITIAL_HEIGHT - 1 ), rgb( 24, 28, 36 ), bf
draw string ( 24, 24 ), "Waiting for a VNC viewer...", rgb( 235, 235, 235 )
#Ifdef __FB_GFXLIB3__
screencopy
#Else
screenunlock
#EndIf

if( FbVncServerListen( server, options, errorText ) = 0 ) then
	print errorText
	FbVncServerClose server
	end 1
end if
print "Listening on " & options.bindHost & "::" & ltrim( str( options.port ) )
print "FbVncServerAccept is blocking until the viewer connects."
if( FbVncServerAccept( server, errorText ) = 0 ) then
	print errorText
	FbVncServerClose server
	end 1
end if

do while( running andalso FbVncServerIsConnected( server ) )
	while( screenevent( @windowEvent ) )
		if( windowEvent.type = EVENT_WINDOW_CLOSE ) then running = 0
		if( windowEvent.type = EVENT_WINDOW_RESIZE andalso windowEvent.width > 0 andalso windowEvent.height > 0 ) then
			/'
			    A resizable gfxlib SCREEN has already reallocated its pages before it
			    posts EVENT_WINDOW_RESIZE. Calling SCREENRES again from this handler is
			    redundant and can stall gfxlib2 presentation while a VNC capture is in
			    progress. The next library update observes SCREENINFO and emits the RFB
			    DesktopSize pseudo-rectangle.
			'/
			lastFrameTimeValid = 0
		end if
	wend
	if( multikey( SC_ESCAPE ) ) then running = 0

	if( lastFrameTimeValid = 0 orelse DemoElapsedSeconds( lastFrameAt ) >= DEMO_FRAME_INTERVAL_SECONDS ) then
		screeninfo screenWidth, screenHeight
		dim as double elapsed = DemoElapsedSeconds( startedAt )
		dim as integer boxX = 30 + cint( elapsed * 120.0 ) mod iif( screenWidth > 190, screenWidth - 190, 1 )
		dim as integer eventTextY = screenHeight - 30
		if( eventTextY < 0 ) then eventTextY = 0
#Ifndef __FB_GFXLIB3__
		/' Hold presentation until this complete CPU framebuffer is ready. '/
		screenlock
#EndIf
		line ( 0, 0 )-( screenWidth - 1, screenHeight - 1 ), rgb( 24, 28, 36 ), bf
		line ( boxX, 90 )-( boxX + 160, 210 ), rgb( 45, 125, 210 ), bf
		circle ( remoteX, remoteY ), 8, iif( remoteButtons, rgb( 255, 95, 75 ), rgb( 255, 220, 80 ) )
		draw string ( 24, 24 ), "Current SCREEN is being served as Raw RFB", rgb( 235, 235, 235 )
		draw string ( 24, 48 ), "Esc closes the demo", rgb( 180, 185, 195 )
		draw string ( 24, eventTextY ), lastRemoteEvent, rgb( 210, 215, 225 )
#Ifdef __FB_GFXLIB3__
		screencopy
#Else
		screenunlock
#EndIf
		lastFrameAt = timer
		lastFrameTimeValid = -1
	end if

	if( FbVncServerUpdate( server, errorText ) = 0 ) then exit do
	while( FbVncServerNextEvent( server, remoteEvent ) )
		select case remoteEvent.eventType
		case FBVNC_EVENT_KEY
			lastRemoteEvent = "Remote key 0x" & hex( remoteEvent.keySymbol, 8 )
			if( remoteEvent.keyDown andalso remoteEvent.keySymbol = &hFF1B ) then running = 0
		case FBVNC_EVENT_POINTER
			remoteX = remoteEvent.x
			remoteY = remoteEvent.y
			remoteButtons = remoteEvent.buttonMask
			lastRemoteEvent = "Remote pointer " & str( remoteX ) & "," & str( remoteY )
		case FBVNC_EVENT_CLIPBOARD
			lastRemoteEvent = "Remote clipboard: " & left( remoteEvent.text, 60 )
		end select
	wend
	sleep 2, 1
loop

if( len( errorText ) > 0 ) then print errorText
FbVncServerClose server

/' end of main.bas '/
