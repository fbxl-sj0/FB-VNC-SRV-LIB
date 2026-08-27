/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: test_server_integration.bas

    Purpose:

        Exercise a complete localhost RFB session against a real SCREEN.

    Responsibilities:

        - verify the RFB 3.8 None-security handshake
        - verify an explicit all-IPv4-interfaces listener accepts a client
        - request and inspect a Raw framebuffer update
        - reduce changed and unchanged incremental requests to minimal updates
        - verify server and client clipboard messages
        - verify queued keyboard and pointer events

    This file intentionally does NOT contain:

        - operating-system socket APIs
        - a third-party VNC implementation
        - interactive user input
'/

#include once "fbvnc_server.bi"
#include once "network.bi"
#include once "fbgfx.bi"

using fb

const TEST_PORT = 5998
const TEST_WIDTH = 32
const TEST_HEIGHT = 24
const TEST_CLIPBOARD_FROM_SERVER = "server clipboard"
const TEST_CLIPBOARD_FROM_CLIENT = "client clipboard"
const TEST_ACKNOWLEDGEMENT = "events received"
const TEST_BACKGROUND_COLOR = &h000A141Eu
const TEST_MARKER_COLOR = &h00C86432u
const TEST_DIRTY_COLOR = &h0028DC78u
const TEST_DIRTY_X = 4
const TEST_DIRTY_Y = 5

type IntegrationClientState
	result as integer
	errorText as string
	firstPixel as ulong
	markedPixel as ulong
	dirtyPixel as ulong
	dirtyRectangleX as integer
	dirtyRectangleY as integer
	dirtyRectangleWidth as integer
	dirtyRectangleHeight as integer
	emptyIncrementalUpdate as integer
end type

private sub ClientFail( byval state as IntegrationClientState ptr, byref message as const string, byref handle as integer )
	state->result = 0
	state->errorText = message
	FbVncNetClose handle
end sub

private sub IntegrationClient( byval parameter as any ptr )
	dim as IntegrationClientState ptr state = cptr( IntegrationClientState ptr, parameter )
	dim as integer handle
	dim as string errorText
	dim as string host = "127.0.0.1"
	dim as string specification
	dim as string clientVersion = !"RFB 003.008\n"
	dim as ubyte banner( 0 to 11 )
	dim as ubyte securityTypes( 0 to 1 )
	dim as ubyte selection = 1
	dim as ubyte securityResult( 0 to 3 )
	dim as ubyte sharedFlag = 1
	dim as ubyte initialisation( 0 to 23 )
	dim as ulong nameLength
	dim as string desktopName
	dim as ubyte pixelFormatMessage( 0 to 19 )
	dim as ubyte encodingsMessage( 0 to 7 )
	dim as ubyte requestMessage( 0 to 9 )
	dim as ubyte updateHeader( 0 to 3 )
	dim as ubyte rectangleHeader( 0 to 11 )
	dim as ubyte ptr pixels
	dim as ulongint pixelBytes
	dim as ubyte dirtyPixelBytes( 0 to 3 )
	dim as ubyte clipboardHeader( 0 to 7 )
	dim as ulong clipboardLength
	dim as string clipboardText
	dim as ubyte keyMessage( 0 to 7 )
	dim as ubyte pointerMessage( 0 to 5 )
	dim as ubyte clientClipboardHeader( 0 to 7 )
	dim as ubyte acknowledgementHeader( 0 to 7 )
	dim as ulong acknowledgementLength
	dim as string acknowledgementText

	state->result = 0
	state->errorText = ""
	handle = freefile()
	specification = "host=" & host & ",port=" & ltrim( str( TEST_PORT ) )
	if( open tcp( specification as #handle ) <> 0 ) then
		ClientFail state, "The integration client could not connect.", handle
		exit sub
	end if

	if( FbVncNetReadExact( handle, @banner( 0 ), 12, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncNetWriteExact( handle, cptr( const ubyte ptr, strptr( clientVersion ) ), 12, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @securityTypes( 0 ), 2, 5000, errorText ) = 0 ) then goto client_failure
	if( securityTypes( 0 ) <> 1 orelse securityTypes( 1 ) <> 1 ) then
		errorText = "The server did not offer None security."
		goto client_failure
	end if
	if( FbVncNetWriteExact( handle, @selection, 1, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @securityResult( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncReadU32BE( @securityResult( 0 ) ) <> 0 ) then
		errorText = "The server rejected None security."
		goto client_failure
	end if
	if( FbVncNetWriteExact( handle, @sharedFlag, 1, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @initialisation( 0 ), 24, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncReadU16BE( @initialisation( 0 ) ) <> TEST_WIDTH orelse FbVncReadU16BE( @initialisation( 2 ) ) <> TEST_HEIGHT ) then
		errorText = "The server announced unexpected SCREEN dimensions."
		goto client_failure
	end if
	nameLength = FbVncReadU32BE( @initialisation( 20 ) )
	if( nameLength > 1024 ) then
		errorText = "The server announced an unreasonable test desktop name."
		goto client_failure
	end if
	if( nameLength > 0 ) then
		desktopName = space( nameLength )
		if( FbVncNetReadExact( handle, cptr( ubyte ptr, strptr( desktopName ) ), nameLength, 5000, errorText ) = 0 ) then goto client_failure
	end if

	for byteIndex as integer = 0 to ubound( pixelFormatMessage )
		pixelFormatMessage( byteIndex ) = 0
	next byteIndex
	pixelFormatMessage( 0 ) = 0
	pixelFormatMessage( 4 ) = 32
	pixelFormatMessage( 5 ) = 24
	pixelFormatMessage( 7 ) = 1
	FbVncWriteU16BE @pixelFormatMessage( 8 ), 255
	FbVncWriteU16BE @pixelFormatMessage( 10 ), 255
	FbVncWriteU16BE @pixelFormatMessage( 12 ), 255
	pixelFormatMessage( 14 ) = 16
	pixelFormatMessage( 15 ) = 8
	if( FbVncNetWriteExact( handle, @pixelFormatMessage( 0 ), 20, errorText ) = 0 ) then goto client_failure

	for byteIndex as integer = 0 to ubound( encodingsMessage )
		encodingsMessage( byteIndex ) = 0
	next byteIndex
	encodingsMessage( 0 ) = 2
	FbVncWriteU16BE @encodingsMessage( 2 ), 1
	FbVncWriteU32BE @encodingsMessage( 4 ), &hFFFFFF21u
	if( FbVncNetWriteExact( handle, @encodingsMessage( 0 ), 8, errorText ) = 0 ) then goto client_failure

	for byteIndex as integer = 0 to ubound( requestMessage )
		requestMessage( byteIndex ) = 0
	next byteIndex
	requestMessage( 0 ) = 3
	FbVncWriteU16BE @requestMessage( 6 ), TEST_WIDTH
	FbVncWriteU16BE @requestMessage( 8 ), TEST_HEIGHT
	if( FbVncNetWriteExact( handle, @requestMessage( 0 ), 10, errorText ) = 0 ) then goto client_failure

	if( FbVncNetReadExact( handle, @updateHeader( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	if( updateHeader( 0 ) <> 0 orelse FbVncReadU16BE( @updateHeader( 2 ) ) <> 1 ) then
		errorText = "The server returned an invalid framebuffer update header."
		goto client_failure
	end if
	if( FbVncNetReadExact( handle, @rectangleHeader( 0 ), 12, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncReadU16BE( @rectangleHeader( 4 ) ) <> TEST_WIDTH orelse _
		FbVncReadU16BE( @rectangleHeader( 6 ) ) <> TEST_HEIGHT orelse _
		FbVncReadU32BE( @rectangleHeader( 8 ) ) <> 0 ) then
		errorText = "The server returned an invalid Raw rectangle."
		goto client_failure
	end if
	pixelBytes = culngint( TEST_WIDTH ) * TEST_HEIGHT * 4u
	pixels = allocate( pixelBytes )
	if( pixels = 0 ) then
		errorText = "The integration client could not allocate its framebuffer."
		goto client_failure
	end if
	if( FbVncNetReadExact( handle, pixels, pixelBytes, 5000, errorText ) = 0 ) then goto client_failure
	state->firstPixel = cptr( ulong ptr, pixels )[0]
	state->markedPixel = cptr( ulong ptr, pixels )[3 * TEST_WIDTH + 2]
	deallocate pixels
	pixels = 0

	if( FbVncNetReadExact( handle, @clipboardHeader( 0 ), 8, 5000, errorText ) = 0 ) then goto client_failure
	clipboardLength = FbVncReadU32BE( @clipboardHeader( 4 ) )
	if( clipboardHeader( 0 ) <> 3 orelse clipboardLength <> len( TEST_CLIPBOARD_FROM_SERVER ) ) then
		errorText = "The server returned an invalid clipboard header."
		goto client_failure
	end if
	clipboardText = space( clipboardLength )
	if( FbVncNetReadExact( handle, cptr( ubyte ptr, strptr( clipboardText ) ), clipboardLength, 5000, errorText ) = 0 ) then goto client_failure
	if( clipboardText <> TEST_CLIPBOARD_FROM_SERVER ) then
		errorText = "The server clipboard payload changed in transit."
		goto client_failure
	end if

	/' The first incremental request follows one changed SCREEN pixel. '/
	requestMessage( 1 ) = 1
	if( FbVncNetWriteExact( handle, @requestMessage( 0 ), 10, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @updateHeader( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	if( updateHeader( 0 ) <> 0 orelse FbVncReadU16BE( @updateHeader( 2 ) ) <> 1 ) then
		errorText = "The changed incremental update did not contain one rectangle."
		goto client_failure
	end if
	if( FbVncNetReadExact( handle, @rectangleHeader( 0 ), 12, 5000, errorText ) = 0 ) then goto client_failure
	state->dirtyRectangleX = FbVncReadU16BE( @rectangleHeader( 0 ) )
	state->dirtyRectangleY = FbVncReadU16BE( @rectangleHeader( 2 ) )
	state->dirtyRectangleWidth = FbVncReadU16BE( @rectangleHeader( 4 ) )
	state->dirtyRectangleHeight = FbVncReadU16BE( @rectangleHeader( 6 ) )
	if( FbVncReadU32BE( @rectangleHeader( 8 ) ) <> 0 ) then
		errorText = "The changed incremental update was not Raw."
		goto client_failure
	end if
	if( FbVncNetReadExact( handle, @dirtyPixelBytes( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	state->dirtyPixel = culng( dirtyPixelBytes( 0 ) ) or _
		culng( dirtyPixelBytes( 1 ) ) shl 8 or _
		culng( dirtyPixelBytes( 2 ) ) shl 16 or _
		culng( dirtyPixelBytes( 3 ) ) shl 24

	/' No pixels change before the next incremental request. '/
	if( FbVncNetWriteExact( handle, @requestMessage( 0 ), 10, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @updateHeader( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	state->emptyIncrementalUpdate = ( updateHeader( 0 ) = 0 andalso FbVncReadU16BE( @updateHeader( 2 ) ) = 0 )
	if( state->emptyIncrementalUpdate = 0 ) then
		errorText = "The unchanged incremental update was not empty."
		goto client_failure
	end if

	for byteIndex as integer = 0 to ubound( keyMessage )
		keyMessage( byteIndex ) = 0
	next byteIndex
	keyMessage( 0 ) = 4
	keyMessage( 1 ) = 1
	FbVncWriteU32BE @keyMessage( 4 ), &h00000041u
	if( FbVncNetWriteExact( handle, @keyMessage( 0 ), 8, errorText ) = 0 ) then goto client_failure

	for byteIndex as integer = 0 to ubound( pointerMessage )
		pointerMessage( byteIndex ) = 0
	next byteIndex
	pointerMessage( 0 ) = 5
	pointerMessage( 1 ) = 3
	FbVncWriteU16BE @pointerMessage( 2 ), 7
	FbVncWriteU16BE @pointerMessage( 4 ), 9
	if( FbVncNetWriteExact( handle, @pointerMessage( 0 ), 6, errorText ) = 0 ) then goto client_failure

	for byteIndex as integer = 0 to ubound( clientClipboardHeader )
		clientClipboardHeader( byteIndex ) = 0
	next byteIndex
	clientClipboardHeader( 0 ) = 6
	FbVncWriteU32BE @clientClipboardHeader( 4 ), len( TEST_CLIPBOARD_FROM_CLIENT )
	if( FbVncNetWriteExact( handle, @clientClipboardHeader( 0 ), 8, errorText ) = 0 ) then goto client_failure
	if( FbVncNetWriteExact( handle, cptr( const ubyte ptr, strptr( TEST_CLIPBOARD_FROM_CLIENT ) ), len( TEST_CLIPBOARD_FROM_CLIENT ), errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @acknowledgementHeader( 0 ), 8, 5000, errorText ) = 0 ) then goto client_failure
	acknowledgementLength = FbVncReadU32BE( @acknowledgementHeader( 4 ) )
	if( acknowledgementHeader( 0 ) <> 3 orelse acknowledgementLength <> len( TEST_ACKNOWLEDGEMENT ) ) then
		errorText = "The server returned an invalid event acknowledgement."
		goto client_failure
	end if
	acknowledgementText = space( acknowledgementLength )
	if( FbVncNetReadExact( handle, cptr( ubyte ptr, strptr( acknowledgementText ) ), acknowledgementLength, 5000, errorText ) = 0 ) then goto client_failure
	if( acknowledgementText <> TEST_ACKNOWLEDGEMENT ) then
		errorText = "The server event acknowledgement changed in transit."
		goto client_failure
	end if

	state->result = -1
	FbVncNetClose handle
	exit sub

client_failure:
	if( pixels <> 0 ) then deallocate pixels
	ClientFail state, errorText, handle
end sub

dim as integer failures = 0
dim as FbVncServer server
dim as FbVncServerOptions options
dim as FbVncServerEvent eventData
dim as IntegrationClientState clientState
dim as any ptr clientThread
dim as string errorText
dim as integer frameSent = 0
dim as integer foundKey = 0
dim as integer foundPointer = 0
dim as integer foundClipboard = 0
dim as integer acknowledgementSent = 0
dim as integer updatePass

screenres TEST_WIDTH, TEST_HEIGHT, 32
if( screenptr = 0 ) then
	print "The integration test could not create a gfxlib SCREEN."
	end 1
end if
line ( 0, 0 )-( TEST_WIDTH - 1, TEST_HEIGHT - 1 ), rgb( 10, 20, 30 ), bf
pset ( 2, 3 ), rgb( 200, 100, 50 )

FbVncServerInitialise server
FbVncServerOptionsInitialise options
options.bindHost = FBVNC_SERVER_BIND_ALL_IPV4
options.port = TEST_PORT
options.desktopName = "FB VNC integration test"
if( FbVncServerListen( server, options, errorText ) = 0 ) then
	print errorText
	end 1
end if

clientState.result = 0
clientState.errorText = "The integration client did not finish."
clientThread = threadcreate( @IntegrationClient, @clientState )
if( clientThread = 0 ) then
	print "The integration client thread could not be created."
	FbVncServerClose server
	end 1
end if
if( FbVncServerAccept( server, errorText ) = 0 ) then
	print errorText
	FbVncServerClose server
	threadwait clientThread
	end 1
end if

for updatePass = 1 to 5000
	if( FbVncServerPump( server, errorText ) = 0 ) then exit for
	if( server.updateRequested ) then
		if( FbVncServerPresent( server, errorText ) = 0 ) then exit for
		if( frameSent = 0 ) then
			frameSent = -1
			/' This is the only change before the client's incremental requests. '/
			pset ( TEST_DIRTY_X, TEST_DIRTY_Y ), TEST_DIRTY_COLOR
			if( FbVncServerSendClipboard( server, TEST_CLIPBOARD_FROM_SERVER, errorText ) = 0 ) then exit for
		end if
	end if
	while( FbVncServerNextEvent( server, eventData ) )
		select case eventData.eventType
		case FBVNC_EVENT_KEY
			if( eventData.keyDown andalso eventData.keySymbol = &h41 ) then foundKey = -1
		case FBVNC_EVENT_POINTER
			if( eventData.buttonMask = 3 andalso eventData.x = 7 andalso eventData.y = 9 ) then foundPointer = -1
		case FBVNC_EVENT_CLIPBOARD
			if( eventData.text = TEST_CLIPBOARD_FROM_CLIENT ) then foundClipboard = -1
		end select
	wend
	if( foundKey andalso foundPointer andalso foundClipboard andalso acknowledgementSent = 0 ) then
		if( FbVncServerSendClipboard( server, TEST_ACKNOWLEDGEMENT, errorText ) = 0 ) then exit for
		acknowledgementSent = -1
	end if
	if( frameSent andalso acknowledgementSent ) then exit for
	sleep 1, 1
next updatePass

threadwait clientThread
while( FbVncServerNextEvent( server, eventData ) )
	select case eventData.eventType
	case FBVNC_EVENT_KEY
		if( eventData.keyDown andalso eventData.keySymbol = &h41 ) then foundKey = -1
	case FBVNC_EVENT_POINTER
		if( eventData.buttonMask = 3 andalso eventData.x = 7 andalso eventData.y = 9 ) then foundPointer = -1
	case FBVNC_EVENT_CLIPBOARD
		if( eventData.text = TEST_CLIPBOARD_FROM_CLIENT ) then foundClipboard = -1
	end select
wend

FbVncServerClose server
screen 0

if( clientState.result = 0 ) then
	print "Integration client failed: "; clientState.errorText
	failures += 1
end if
if( clientState.firstPixel <> TEST_BACKGROUND_COLOR orelse clientState.markedPixel <> TEST_MARKER_COLOR ) then
	print "The captured SCREEN pixels did not match the Raw update: "; _
		hex( clientState.firstPixel, 8 ); " "; hex( clientState.markedPixel, 8 )
	failures += 1
end if
if( clientState.dirtyRectangleX <> TEST_DIRTY_X orelse _
	clientState.dirtyRectangleY <> TEST_DIRTY_Y orelse _
	clientState.dirtyRectangleWidth <> 1 orelse clientState.dirtyRectangleHeight <> 1 orelse _
	clientState.dirtyPixel <> TEST_DIRTY_COLOR orelse clientState.emptyIncrementalUpdate = 0 ) then
	print "The incremental dirty-rectangle result was incorrect."
	failures += 1
end if
if( frameSent = 0 orelse foundKey = 0 orelse foundPointer = 0 orelse foundClipboard = 0 orelse acknowledgementSent = 0 ) then
	print "The integration session did not deliver every expected message."
	failures += 1
end if

if( failures = 0 ) then print "VNC server integration test passed."
end failures

/' end of test_server_integration.bas '/
