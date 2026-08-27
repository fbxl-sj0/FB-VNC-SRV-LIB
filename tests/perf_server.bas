/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: perf_server.bas

    Purpose:

        Compare full Raw and change-detected incremental update throughput.

    Responsibilities:

        - run two complete localhost RFB 3.8 sessions
        - change one framebuffer pixel between incremental requests
        - measure end-to-end frame rate and wire payload

    This file intentionally does NOT contain:

        - pass or fail performance thresholds
        - platform socket or timing APIs
        - compressed RFB encodings
'/

#include once "fbvnc_server.bi"
#include once "network.bi"
#include once "fbgfx.bi"

using fb

const PERF_SERVER_WIDTH = 1280
const PERF_SERVER_HEIGHT = 720
const PERF_SERVER_FRAMES = 120
const PERF_SERVER_FIRST_PORT = 6000

type ServerProfileClientState
	port as integer
	result as integer
	errorText as string
	elapsedSeconds as double
	wireBytes as ulongint
end type

private sub ServerProfileClientFail( byval state as ServerProfileClientState ptr, byref message as const string, byref handle as integer )
	state->result = 0
	state->errorText = message
	FbVncNetClose handle
end sub

private sub ServerProfileClient( byval parameter as any ptr )
	dim as ServerProfileClientState ptr state = cptr( ServerProfileClientState ptr, parameter )
	dim as integer handle
	dim as string specification = "host=127.0.0.1,port=" & ltrim( str( state->port ) )
	dim as string clientVersion = !"RFB 003.008\n"
	dim as string errorText
	dim as ubyte banner( 0 to 11 )
	dim as ubyte securityTypes( 0 to 1 )
	dim as ubyte securitySelection = 1
	dim as ubyte securityResult( 0 to 3 )
	dim as ubyte sharedFlag = 1
	dim as ubyte initialisation( 0 to 23 )
	dim as ulong desktopNameLength
	dim as string desktopName
	dim as ubyte requestMessage( 0 to 9 )
	dim as ubyte updateHeader( 0 to 3 )
	dim as ubyte rectangleHeader( 0 to 11 )
	dim as ushort rectangleCount
	dim as integer rectangleWidth
	dim as integer rectangleHeight
	dim as ulongint rectangleBytes
	dim as ulongint maximumFrameBytes = culngint( PERF_SERVER_WIDTH ) * PERF_SERVER_HEIGHT * 4u
	dim as ubyte ptr pixels
	dim as double startedAt

	state->result = 0
	state->errorText = ""
	state->elapsedSeconds = 0.0
	state->wireBytes = 0
	pixels = allocate( maximumFrameBytes )
	if( pixels = 0 ) then
		state->errorText = "The server profile client could not allocate its receive buffer."
		exit sub
	end if
	handle = freefile()
	if( open tcp( specification as #handle ) <> 0 ) then
		deallocate pixels
		ServerProfileClientFail state, "The server profile client could not connect.", handle
		exit sub
	end if

	if( FbVncNetReadExact( handle, @banner( 0 ), 12, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncNetWriteExact( handle, cptr( const ubyte ptr, strptr( clientVersion ) ), 12, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @securityTypes( 0 ), 2, 5000, errorText ) = 0 ) then goto client_failure
	if( securityTypes( 0 ) <> 1 orelse securityTypes( 1 ) <> 1 ) then
		errorText = "The server profile did not offer None security."
		goto client_failure
	end if
	if( FbVncNetWriteExact( handle, @securitySelection, 1, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @securityResult( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncReadU32BE( @securityResult( 0 ) ) <> 0 ) then
		errorText = "The server profile rejected None security."
		goto client_failure
	end if
	if( FbVncNetWriteExact( handle, @sharedFlag, 1, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @initialisation( 0 ), 24, 5000, errorText ) = 0 ) then goto client_failure
	desktopNameLength = FbVncReadU32BE( @initialisation( 20 ) )
	if( desktopNameLength > 1024 ) then
		errorText = "The server profile announced an unreasonable desktop name."
		goto client_failure
	end if
	if( desktopNameLength > 0 ) then
		desktopName = space( desktopNameLength )
		if( FbVncNetReadExact( handle, cptr( ubyte ptr, strptr( desktopName ) ), desktopNameLength, 5000, errorText ) = 0 ) then goto client_failure
	end if

	for byteIndex as integer = 0 to ubound( requestMessage )
		requestMessage( byteIndex ) = 0
	next byteIndex
	requestMessage( 0 ) = 3
	FbVncWriteU16BE @requestMessage( 6 ), PERF_SERVER_WIDTH
	FbVncWriteU16BE @requestMessage( 8 ), PERF_SERVER_HEIGHT
	startedAt = timer
	for frameIndex as integer = 1 to PERF_SERVER_FRAMES
		requestMessage( 1 ) = ( frameIndex > 1 )
		if( FbVncNetWriteExact( handle, @requestMessage( 0 ), 10, errorText ) = 0 ) then goto client_failure
		if( FbVncNetReadExact( handle, @updateHeader( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
		if( updateHeader( 0 ) <> 0 ) then
			errorText = "The server profile returned an invalid update type."
			goto client_failure
		end if
		state->wireBytes += 4
		rectangleCount = FbVncReadU16BE( @updateHeader( 2 ) )
		if( rectangleCount > 1 ) then
			errorText = "The server profile returned too many rectangles."
			goto client_failure
		end if
		for rectangleIndex as integer = 1 to rectangleCount
			if( FbVncNetReadExact( handle, @rectangleHeader( 0 ), 12, 5000, errorText ) = 0 ) then goto client_failure
			if( FbVncReadU32BE( @rectangleHeader( 8 ) ) <> 0 ) then
				errorText = "The server profile returned a non-Raw rectangle."
				goto client_failure
			end if
			rectangleWidth = FbVncReadU16BE( @rectangleHeader( 4 ) )
			rectangleHeight = FbVncReadU16BE( @rectangleHeader( 6 ) )
			rectangleBytes = culngint( rectangleWidth ) * rectangleHeight * 4u
			if( rectangleBytes > maximumFrameBytes ) then
				errorText = "The server profile rectangle exceeded its receive buffer."
				goto client_failure
			end if
			if( rectangleBytes > 0 ) then
				if( FbVncNetReadExact( handle, pixels, rectangleBytes, 5000, errorText ) = 0 ) then goto client_failure
			end if
			state->wireBytes += 12u + rectangleBytes
		next rectangleIndex
	next frameIndex
	state->elapsedSeconds = timer - startedAt
	if( state->elapsedSeconds < 0.0 ) then state->elapsedSeconds += 86400.0
	state->result = -1
	deallocate pixels
	FbVncNetClose handle
	exit sub

client_failure:
	deallocate pixels
	ServerProfileClientFail state, errorText, handle
end sub

private function RunServerProfile( byval detectChanges as integer, byval port as integer, byref state as ServerProfileClientState, byref errorText as string ) as integer
	dim as FbVncServer server
	dim as FbVncServerOptions options
	dim as any ptr clientThread
	dim as integer framesPresented = 0

	FbVncServerInitialise server
	FbVncServerOptionsInitialise options
	options.port = port
	options.desktopName = "FB VNC server profile"
	options.detectChanges = detectChanges
	/' Measure the data paths without the library's normal GUI frame-rate cap. '/
	options.maximumFramesPerSecond = 0
	if( FbVncServerListen( server, options, errorText ) = 0 ) then return 0

	state.port = port
	state.result = 0
	state.errorText = "The server profile client did not finish."
	clientThread = threadcreate( @ServerProfileClient, @state )
	if( clientThread = 0 ) then
		errorText = "The server profile client thread could not be created."
		FbVncServerClose server
		return 0
	end if
	if( FbVncServerAccept( server, errorText ) = 0 ) then
		threadwait clientThread
		FbVncServerClose server
		return 0
	end if

	while( framesPresented < PERF_SERVER_FRAMES )
		if( FbVncServerPump( server, errorText ) = 0 ) then exit while
		if( server.updateRequested ) then
			if( framesPresented > 0 ) then
				pset ( ( framesPresented * 7919 ) mod PERF_SERVER_WIDTH, _
					( framesPresented * 3571 ) mod PERF_SERVER_HEIGHT ), _
					rgb( framesPresented and 255, 120, 210 )
			end if
			if( FbVncServerPresent( server, errorText ) = 0 ) then exit while
			framesPresented += 1
		else
			sleep 1, 1
		end if
	wend
	threadwait clientThread
	FbVncServerClose server
	if( state.result = 0 ) then
		errorText = state.errorText
		return 0
	end if
	if( framesPresented <> PERF_SERVER_FRAMES ) then return 0
	return -1
end function

dim as ServerProfileClientState fullState
dim as ServerProfileClientState incrementalState
dim as string errorText

if( screenres( PERF_SERVER_WIDTH, PERF_SERVER_HEIGHT, 32 ) <> 0 orelse screenptr = 0 ) then
	print "The server profile could not create its gfxlib SCREEN."
	end 1
end if
line ( 0, 0 )-( PERF_SERVER_WIDTH - 1, PERF_SERVER_HEIGHT - 1 ), rgb( 15, 30, 45 ), bf

if( RunServerProfile( 0, PERF_SERVER_FIRST_PORT, fullState, errorText ) = 0 ) then
	screen 0
	print errorText
	end 1
end if
if( RunServerProfile( -1, PERF_SERVER_FIRST_PORT + 1, incrementalState, errorText ) = 0 ) then
	screen 0
	print errorText
	end 1
end if
screen 0

print using "Full Raw:    ###.## frames/s, ####.## MiB transferred"; _
	PERF_SERVER_FRAMES / fullState.elapsedSeconds; cdbl( fullState.wireBytes ) / 1048576.0
print using "Incremental: ###.## frames/s, ####.## MiB transferred"; _
	PERF_SERVER_FRAMES / incrementalState.elapsedSeconds; cdbl( incrementalState.wireBytes ) / 1048576.0

/' end of perf_server.bas '/
