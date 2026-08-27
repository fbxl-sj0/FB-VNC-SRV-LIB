/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: server.bas

    Purpose:

        Serve SCREEN snapshots and portable application events over RFB 3.x.

    Responsibilities:

        - negotiate RFB 3.3, 3.7, and 3.8 security and initialise sessions
        - authenticate classic VNC password challenge responses when configured
        - buffer and parse client messages without blocking the update loop
        - send requested Raw rectangles and DesktopSize notifications
        - queue key, pointer, and clipboard messages for the application

    This file intentionally does NOT contain:

        - native sockets, threads, or window-system APIs
        - gfxlib window creation or application drawing
        - host keyboard, mouse, or clipboard injection
'/

#include once "server.bi"
#include once "network.bi"
#include once "capture.bi"
#include once "des.bi"
#include once "builtin.bi"

const FBVNC_RFB_MAJOR = 3
const FBVNC_RFB_MINOR = 8
const FBVNC_HANDSHAKE_TIMEOUT_MILLISECONDS = 10000
const FBVNC_MAX_MESSAGES_PER_PUMP = 256

const FBVNC_SECURITY_NONE = 1
const FBVNC_SECURITY_VNC_AUTH = 2
const FBVNC_CLIENT_SET_PIXEL_FORMAT = 0
const FBVNC_CLIENT_SET_ENCODINGS = 2
const FBVNC_CLIENT_FRAMEBUFFER_REQUEST = 3
const FBVNC_CLIENT_KEY_EVENT = 4
const FBVNC_CLIENT_POINTER_EVENT = 5
const FBVNC_CLIENT_CUT_TEXT = 6
const FBVNC_SERVER_FRAMEBUFFER_UPDATE = 0
const FBVNC_SERVER_CUT_TEXT = 3
const FBVNC_ENCODING_RAW = 0
/' DesktopSize is signed encoding -223, represented as its 32-bit wire value. '/
const FBVNC_ENCODING_DESKTOP_SIZE = &hFFFFFF21u

/' ------------------------------------------------------------------------- '/
/' State and event helpers                                                   '/
/' ------------------------------------------------------------------------- '/

private sub FbVncClearEvent( byref eventData as FbVncServerEvent )
	eventData.eventType = FBVNC_EVENT_NONE
	eventData.keyDown = 0
	eventData.keySymbol = 0
	eventData.buttonMask = 0
	eventData.x = 0
	eventData.y = 0
	eventData.text = ""
end sub

private sub FbVncClearEventQueue( byref server as FbVncServer )
	for eventIndex as integer = 0 to FBVNC_SERVER_EVENT_QUEUE_SIZE - 1
		FbVncClearEvent server.events( eventIndex )
	next eventIndex
	server.eventHead = 0
	server.eventTail = 0
	server.eventCount = 0
end sub

private function FbVncQueueEvent( byref server as FbVncServer, byref eventData as const FbVncServerEvent ) as integer
	dim as integer previousIndex

	/' Consecutive pointer moves have no useful intermediate state. '/
	if( eventData.eventType = FBVNC_EVENT_POINTER andalso server.eventCount > 0 ) then
		previousIndex = server.eventTail - 1
		if( previousIndex < 0 ) then previousIndex = FBVNC_SERVER_EVENT_QUEUE_SIZE - 1
		if( server.events( previousIndex ).eventType = FBVNC_EVENT_POINTER ) then
			server.events( previousIndex ) = eventData
			return -1
		end if
	end if

	if( server.eventCount >= FBVNC_SERVER_EVENT_QUEUE_SIZE ) then
		server.droppedEventCount += 1
		return 0
	end if
	server.events( server.eventTail ) = eventData
	server.eventTail = ( server.eventTail + 1 ) mod FBVNC_SERVER_EVENT_QUEUE_SIZE
	server.eventCount += 1
	return -1
end function

sub FbVncServerOptionsInitialise( byref options as FbVncServerOptions )
	options.bindHost = FBVNC_SERVER_DEFAULT_BIND_HOST
	options.port = FBVNC_SERVER_DEFAULT_PORT
	options.backlog = 1
	options.desktopName = FBVNC_SERVER_DEFAULT_NAME
	options.securityMode = FBVNC_SERVER_SECURITY_NONE_ONLY
	options.password = ""
	options.randomBytes = 0
	options.randomBytesContext = 0
	options.detectChanges = -1
	options.maximumFramesPerSecond = 60
end sub

sub FbVncServerInitialise( byref server as FbVncServer )
	server.listenerHandle = 0
	server.clientHandle = 0
	server.listening = 0
	server.connected = 0
	server.protocolMinor = 0
	server.clientShared = 0
	server.bindHost = ""
	server.port = 0
	server.desktopName = ""
	server.securityMode = FBVNC_SERVER_SECURITY_NONE_ONLY
	server.password = ""
	server.randomBytes = 0
	server.randomBytesContext = 0
	server.challengeState = 0
	server.detectChanges = -1
	server.maximumFramesPerSecond = 60
	server.lastCaptureAt = 0.0
	server.lastCaptureTimeValid = 0
	server.announcedWidth = 0
	server.announcedHeight = 0
	server.clientSupportsDesktopSize = 0
	FbVncPixelFormatInitialise server.pixelFormat
	server.updateRequested = 0
	server.requestIncremental = 0
	server.requestX = 0
	server.requestY = 0
	server.requestWidth = 0
	server.requestHeight = 0
	server.receiveData = 0
	server.receiveOffset = 0
	server.receiveCount = 0
	server.sendData = 0
	server.sendCapacity = 0
	server.captureImage = 0
	server.capturePixels = 0
	server.captureWidth = 0
	server.captureHeight = 0
	server.capturePitch = 0
	server.previousPixels = 0
	server.previousCapacity = 0
	server.previousWidth = 0
	server.previousHeight = 0
	server.previousValid = 0
	server.droppedEventCount = 0
	FbVncClearEventQueue server
end sub

function FbVncServerIsListening( byref server as const FbVncServer ) as integer
	return server.listening
end function

function FbVncServerIsConnected( byref server as const FbVncServer ) as integer
	return server.connected
end function

sub FbVncServerDisconnect( byref server as FbVncServer )
	FbVncNetClose server.clientHandle
	server.connected = 0
	server.protocolMinor = 0
	server.clientShared = 0
	server.announcedWidth = 0
	server.announcedHeight = 0
	server.clientSupportsDesktopSize = 0
	server.updateRequested = 0
	server.requestIncremental = 0
	server.receiveOffset = 0
	server.receiveCount = 0
	server.previousValid = 0
	server.lastCaptureTimeValid = 0
	FbVncPixelFormatInitialise server.pixelFormat
end sub

sub FbVncServerClose( byref server as FbVncServer )
	FbVncServerDisconnect server
	FbVncNetClose server.listenerHandle
	if( server.receiveData <> 0 ) then deallocate server.receiveData
	if( server.sendData <> 0 ) then deallocate server.sendData
	if( server.previousPixels <> 0 ) then deallocate server.previousPixels
	server.receiveData = 0
	server.sendData = 0
	server.sendCapacity = 0
	server.previousPixels = 0
	server.previousCapacity = 0
	server.previousWidth = 0
	server.previousHeight = 0
	server.previousValid = 0
	FbVncCaptureDestroy server
	server.listening = 0
	server.bindHost = ""
	server.port = 0
	server.desktopName = ""
	server.securityMode = FBVNC_SERVER_SECURITY_NONE_ONLY
	server.password = ""
	server.randomBytes = 0
	server.randomBytesContext = 0
	server.challengeState = 0
	server.detectChanges = -1
	server.maximumFramesPerSecond = 60
	server.lastCaptureAt = 0.0
	server.lastCaptureTimeValid = 0
	FbVncClearEventQueue server
end sub

private function FbVncClientFailure( byref server as FbVncServer, byref message as const string, byref errorText as string ) as integer
	errorText = message
	FbVncServerDisconnect server
	return 0
end function

/' ------------------------------------------------------------------------- '/
/' Listener and handshake                                                    '/
/' ------------------------------------------------------------------------- '/

function FbVncServerListen( byref server as FbVncServer, byref options as const FbVncServerOptions, byref errorText as string ) as integer
	dim as ubyte ptr receiveData
	dim as double currentTime

	errorText = ""
	if( server.listening ) then
		errorText = "The VNC server is already listening."
		return 0
	end if
	if( len( options.desktopName ) > FBVNC_SERVER_MAX_DESKTOP_NAME_BYTES ) then
		errorText = "The VNC desktop name exceeds the safety limit."
		return 0
	end if
	select case options.securityMode
	case FBVNC_SERVER_SECURITY_NONE_ONLY
	case FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED, FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH
		if( len( options.password ) < 1 orelse len( options.password ) > 8 ) then
			errorText = "Classic VNC authentication requires a password from one to eight bytes."
			return 0
		end if
	case else
		errorText = "The VNC security mode is invalid."
		return 0
	end select
	if( options.maximumFramesPerSecond < 0 orelse options.maximumFramesPerSecond > 1000 ) then
		errorText = "The VNC frame-rate limit must be from zero to 1000 frames per second."
		return 0
	end if

	receiveData = allocate( FBVNC_SERVER_RECEIVE_BYTES )
	if( receiveData = 0 ) then
		errorText = "The VNC receive buffer could not be allocated."
		return 0
	end if
	if( FbVncNetListen( options.bindHost, options.port, options.backlog, server.listenerHandle, errorText ) = 0 ) then
		deallocate receiveData
		return 0
	end if

	server.receiveData = receiveData
	server.bindHost = options.bindHost
	server.port = options.port
	server.desktopName = options.desktopName
	if( len( server.desktopName ) = 0 ) then server.desktopName = FBVNC_SERVER_DEFAULT_NAME
	server.securityMode = options.securityMode
	server.password = options.password
	server.randomBytes = options.randomBytes
	server.randomBytesContext = options.randomBytesContext
	server.detectChanges = ( options.detectChanges <> 0 )
	server.maximumFramesPerSecond = options.maximumFramesPerSecond
	/'
	    The portable fallback keeps a private generator instead of disturbing
	    FreeBASIC's process-wide Rnd state. Timer and the state address prevent
	    ordinary repeated launches from starting with an identical challenge.
	    Applications with a hardware entropy source should install randomBytes.
	'/
	currentTime = timer
	server.challengeState = culngint( currentTime * 1000000.0 ) xor _
		culngint( @server ) xor culngint( options.port ) shl 32 xor _
		culngint( len( options.desktopName ) + 1 )
	if( server.challengeState = 0 ) then server.challengeState = &h9E3779B97F4A7C15ull
	server.listening = -1
	return -1
end function

private function FbVncSendServerInitialisation( byref server as FbVncServer, byref errorText as string ) as integer
	dim as ubyte initialisation( 0 to 23 )

	/'
	    RFB ServerInitialisation layout:

	        0-1   framebuffer width
	        2-3   framebuffer height
	        4-19  sixteen-byte server pixel format
	        20-23 desktop-name byte count
	        24... desktop-name bytes
	'/
	for byteIndex as integer = 0 to ubound( initialisation )
		initialisation( byteIndex ) = 0
	next byteIndex
	FbVncWriteU16BE @initialisation( 0 ), cushort( server.captureWidth )
	FbVncWriteU16BE @initialisation( 2 ), cushort( server.captureHeight )
	initialisation( 4 ) = 32
	initialisation( 5 ) = 24
	initialisation( 6 ) = 0
	initialisation( 7 ) = 1
	FbVncWriteU16BE @initialisation( 8 ), 255
	FbVncWriteU16BE @initialisation( 10 ), 255
	FbVncWriteU16BE @initialisation( 12 ), 255
	initialisation( 14 ) = 16
	initialisation( 15 ) = 8
	initialisation( 16 ) = 0
	FbVncWriteU32BE @initialisation( 20 ), len( server.desktopName )

	/' ServerInitialisation is exactly 24 bytes in every RFB 3.x version. '/
	if( FbVncNetWriteExact( server.clientHandle, @initialisation( 0 ), 24, errorText ) = 0 ) then return 0
	if( len( server.desktopName ) > 0 ) then
		if( FbVncNetWriteExact( server.clientHandle, cptr( const ubyte ptr, strptr( server.desktopName ) ), len( server.desktopName ), errorText ) = 0 ) then return 0
	end if
	return -1
end function

private function FbVncFillAuthenticationChallenge( byref server as FbVncServer, byval destination as ubyte ptr, byval byteCount as integer, byref errorText as string ) as integer
	dim as ulongint stateValue
	dim as integer stateByte

	if( destination = 0 orelse byteCount < 1 ) then
		errorText = "The VNC authentication challenge buffer is invalid."
		return 0
	end if
	if( server.randomBytes <> 0 ) then
		if( server.randomBytes( server.randomBytesContext, destination, byteCount ) = 0 ) then
			errorText = "The application's VNC challenge generator failed."
			return 0
		end if
		return -1
	end if

	/'
	    Portable fallback challenge generator

	    Xorshift64 requires a non-zero state and uses only standard unsigned
	    integer operations. It prevents challenge reuse during an ordinary
	    server run, but it is not a cryptographic random-number generator.
	    Hardware targets should provide options.randomBytes when possible.
	'/
	server.challengeState xor= culngint( timer * 1000000.0 )
	if( server.challengeState = 0 ) then server.challengeState = &hD1B54A32D192ED03ull
	for byteIndex as integer = 0 to byteCount - 1
		stateByte = byteIndex and 7
		if( stateByte = 0 ) then
			stateValue = server.challengeState
			stateValue xor= stateValue shl 13
			stateValue xor= stateValue shr 7
			stateValue xor= stateValue shl 17
			if( stateValue = 0 ) then stateValue = &hA24BAED4963EE407ull
			server.challengeState = stateValue
		end if
		destination[byteIndex] = cubyte( ( stateValue shr ( stateByte * 8 ) ) and 255u )
	next byteIndex
	return -1
end function

private function FbVncSendSecurityResult( byref server as FbVncServer, byval resultCode as ulong, byref reason as const string, byref errorText as string ) as integer
	dim as ubyte resultBytes( 0 to 3 )
	dim as ubyte reasonLengthBytes( 0 to 3 )

	/' SecurityResult is a big-endian U32 followed by a 3.8 failure reason. '/
	FbVncWriteU32BE @resultBytes( 0 ), resultCode
	if( FbVncNetWriteExact( server.clientHandle, @resultBytes( 0 ), 4, errorText ) = 0 ) then return 0
	if( resultCode <> 0 andalso server.protocolMinor >= 8 ) then
		FbVncWriteU32BE @reasonLengthBytes( 0 ), len( reason )
		if( FbVncNetWriteExact( server.clientHandle, @reasonLengthBytes( 0 ), 4, errorText ) = 0 ) then return 0
		if( len( reason ) > 0 ) then
			if( FbVncNetWriteExact( server.clientHandle, cptr( const ubyte ptr, strptr( reason ) ), len( reason ), errorText ) = 0 ) then return 0
		end if
	end if
	return -1
end function

private function FbVncPerformVncAuthentication( byref server as FbVncServer, byref errorText as string ) as integer
	dim as ubyte challenge( 0 to 15 )
	dim as ubyte expectedResponse( 0 to 15 )
	dim as ubyte clientResponse( 0 to 15 )
	dim as integer mismatch = 0
	dim as string failureReason = "Classic VNC authentication failed."

	/'
	    Classic VNC authentication exchange:

	        server to client   16-byte challenge
	        client to server   16-byte DES response
	        server to client    4-byte SecurityResult

	    The response encrypts both eight-byte challenge halves with the first
	    eight password bytes after reversing the bits within each password byte.
	'/
	if( FbVncFillAuthenticationChallenge( server, @challenge( 0 ), 16, errorText ) = 0 ) then
		return 0
	end if
	for byteIndex as integer = 0 to 15
		expectedResponse( byteIndex ) = challenge( byteIndex )
	next byteIndex
	FbVncEncryptChallenge server.password, @expectedResponse( 0 )
	if( FbVncNetWriteExact( server.clientHandle, @challenge( 0 ), 16, errorText ) = 0 ) then return 0
	if( FbVncNetReadExact( server.clientHandle, @clientResponse( 0 ), 16, FBVNC_HANDSHAKE_TIMEOUT_MILLISECONDS, errorText ) = 0 ) then return 0

	/' Examine every byte so the first mismatch does not alter comparison time. '/
	for byteIndex as integer = 0 to 15
		mismatch or= clientResponse( byteIndex ) xor expectedResponse( byteIndex )
	next byteIndex
	if( mismatch <> 0 ) then
		if( FbVncSendSecurityResult( server, 1, failureReason, errorText ) = 0 ) then return 0
		errorText = failureReason
		return 0
	end if
	return FbVncSendSecurityResult( server, 0, "", errorText )
end function

private function FbVncPerformHandshake( byref server as FbVncServer, byref errorText as string ) as integer
	dim as string serverVersion = !"RFB 003.008\n"
	dim as string clientVersion
	dim as ubyte versionBytes( 0 to 11 )
	dim as ubyte securityTypes( 0 to 3 )
	dim as ubyte selectedSecurity = 0
	dim as ubyte clientInitialisation
	dim as integer clientMajor
	dim as integer clientMinor
	dim as integer securityTypeCount
	dim as integer noneOffered
	dim as integer authenticationOffered

	if( FbVncNetWriteExact( server.clientHandle, cptr( const ubyte ptr, strptr( serverVersion ) ), 12, errorText ) = 0 ) then return 0
	if( FbVncNetReadExact( server.clientHandle, @versionBytes( 0 ), 12, FBVNC_HANDSHAKE_TIMEOUT_MILLISECONDS, errorText ) = 0 ) then return 0
	clientVersion = space( 12 )
	for byteIndex as integer = 0 to 11
		mid( clientVersion, byteIndex + 1, 1 ) = chr( versionBytes( byteIndex ) )
	next byteIndex
	if( left( clientVersion, 4 ) <> "RFB " orelse mid( clientVersion, 8, 1 ) <> "." orelse right( clientVersion, 1 ) <> chr( 10 ) ) then
		errorText = "The VNC client supplied an invalid protocol banner."
		return 0
	end if
	clientMajor = valint( mid( clientVersion, 5, 3 ) )
	clientMinor = valint( mid( clientVersion, 9, 3 ) )
	if( clientMajor <> FBVNC_RFB_MAJOR orelse clientMinor < 3 ) then
		errorText = "The VNC client does not support RFB 3.3 or newer."
		return 0
	end if
	if( clientMinor >= FBVNC_RFB_MINOR ) then
		server.protocolMinor = FBVNC_RFB_MINOR
	elseif( clientMinor >= 7 ) then
		server.protocolMinor = 7
	else
		server.protocolMinor = 3
	end if

	noneOffered = ( server.securityMode = FBVNC_SERVER_SECURITY_NONE_ONLY orelse _
		server.securityMode = FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH )
	authenticationOffered = ( server.securityMode = FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED orelse _
		server.securityMode = FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH )

	if( server.protocolMinor = 3 ) then
		/' RFB 3.3 permits one server-selected type. Prefer authentication. '/
		if( authenticationOffered ) then
			selectedSecurity = FBVNC_SECURITY_VNC_AUTH
		else
			selectedSecurity = FBVNC_SECURITY_NONE
		end if
		FbVncWriteU32BE @securityTypes( 0 ), selectedSecurity
		if( FbVncNetWriteExact( server.clientHandle, @securityTypes( 0 ), 4, errorText ) = 0 ) then return 0
	else
		securityTypeCount = 0
		if( noneOffered ) then
			securityTypeCount += 1
			securityTypes( securityTypeCount ) = FBVNC_SECURITY_NONE
		end if
		if( authenticationOffered ) then
			securityTypeCount += 1
			securityTypes( securityTypeCount ) = FBVNC_SECURITY_VNC_AUTH
		end if
		securityTypes( 0 ) = securityTypeCount
		if( FbVncNetWriteExact( server.clientHandle, @securityTypes( 0 ), securityTypeCount + 1, errorText ) = 0 ) then return 0
		if( FbVncNetReadExact( server.clientHandle, @selectedSecurity, 1, FBVNC_HANDSHAKE_TIMEOUT_MILLISECONDS, errorText ) = 0 ) then return 0
		if( ( selectedSecurity = FBVNC_SECURITY_NONE andalso noneOffered = 0 ) orelse _
			( selectedSecurity = FBVNC_SECURITY_VNC_AUTH andalso authenticationOffered = 0 ) orelse _
			( selectedSecurity <> FBVNC_SECURITY_NONE andalso selectedSecurity <> FBVNC_SECURITY_VNC_AUTH ) ) then
			errorText = "The VNC client selected a security type the server did not offer."
			return 0
		end if
	end if
	if( selectedSecurity = FBVNC_SECURITY_VNC_AUTH ) then
		if( FbVncPerformVncAuthentication( server, errorText ) = 0 ) then return 0
	elseif( server.protocolMinor >= 8 ) then
		if( FbVncSendSecurityResult( server, 0, "", errorText ) = 0 ) then return 0
	end if

	if( FbVncNetReadExact( server.clientHandle, @clientInitialisation, 1, FBVNC_HANDSHAKE_TIMEOUT_MILLISECONDS, errorText ) = 0 ) then return 0
	server.clientShared = ( clientInitialisation <> 0 )
	return FbVncSendServerInitialisation( server, errorText )
end function

function FbVncServerAccept( byref server as FbVncServer, byref errorText as string ) as integer
	dim as integer dimensionsChanged

	errorText = ""
	if( server.listening = 0 orelse server.listenerHandle = 0 ) then
		errorText = "The VNC server is not listening."
		return 0
	end if
	if( server.connected ) then
		errorText = "A VNC client is already connected."
		return 0
	end if
	if( server.receiveData = 0 ) then
		errorText = "The VNC receive buffer is unavailable."
		return 0
	end if

	if( FbVncNetAccept( server.listenerHandle, server.clientHandle, errorText ) = 0 ) then return 0
	/' Capture after the blocking accept so ServerInitialisation is current. '/
	if( FbVncCaptureCurrentScreen( server, dimensionsChanged, errorText ) = 0 ) then
		FbVncNetClose server.clientHandle
		return 0
	end if
	server.receiveOffset = 0
	server.receiveCount = 0
	server.clientSupportsDesktopSize = 0
	server.updateRequested = 0
	server.droppedEventCount = 0
	FbVncPixelFormatInitialise server.pixelFormat
	FbVncClearEventQueue server

	if( FbVncPerformHandshake( server, errorText ) = 0 ) then
		FbVncNetClose server.clientHandle
		return 0
	end if
	server.announcedWidth = server.captureWidth
	server.announcedHeight = server.captureHeight
	server.connected = -1
	return -1
end function

/' ------------------------------------------------------------------------- '/
/' Client message parser                                                     '/
/' ------------------------------------------------------------------------- '/

/'
    Supported client message layouts, including their one-byte type:

        0 SetPixelFormat             20 bytes
        2 SetEncodings                4 bytes plus four per encoding
        3 FramebufferUpdateRequest    10 bytes
        4 KeyEvent                     8 bytes
        5 PointerEvent                 6 bytes
        6 ClientCutText                8 bytes plus the declared text

    Variable lengths are checked against fixed limits before conversion to an
    Integer or before any string is allocated.
'/

private function FbVncRequiredMessageBytes( byval message as const ubyte ptr, byval availableBytes as integer, byref errorText as string ) as integer
	dim as ulongint requiredBytes
	dim as ulong payloadBytes
	dim as ushort encodingCount

	errorText = ""
	if( message = 0 orelse availableBytes < 1 ) then return 0
	select case message[0]
	case FBVNC_CLIENT_SET_PIXEL_FORMAT
		requiredBytes = 20
	case FBVNC_CLIENT_SET_ENCODINGS
		if( availableBytes < 4 ) then return 0
		encodingCount = FbVncReadU16BE( message + 2 )
		if( encodingCount > FBVNC_SERVER_MAX_ENCODING_COUNT ) then
			errorText = "The VNC client supplied an unreasonable encoding count."
			return 0
		end if
		requiredBytes = 4u + culngint( encodingCount ) * 4u
	case FBVNC_CLIENT_FRAMEBUFFER_REQUEST
		requiredBytes = 10
	case FBVNC_CLIENT_KEY_EVENT
		requiredBytes = 8
	case FBVNC_CLIENT_POINTER_EVENT
		requiredBytes = 6
	case FBVNC_CLIENT_CUT_TEXT
		if( availableBytes < 8 ) then return 0
		payloadBytes = FbVncReadU32BE( message + 4 )
		if( payloadBytes > FBVNC_SERVER_MAX_CLIPBOARD_BYTES ) then
			errorText = "The VNC client supplied an unreasonable clipboard length."
			return 0
		end if
		requiredBytes = 8u + payloadBytes
	case else
		errorText = "The VNC client sent an unsupported message type."
		return 0
	end select

	if( requiredBytes > FBVNC_SERVER_RECEIVE_BYTES ) then
		errorText = "The VNC client message exceeds the receive-buffer limit."
		return 0
	end if
	if( requiredBytes > culngint( availableBytes ) ) then return 0
	return cint( requiredBytes )
end function

private function FbVncProcessPixelFormat( byref server as FbVncServer, byval message as const ubyte ptr, byref errorText as string ) as integer
	dim as FbVncPixelFormat requestedFormat

	requestedFormat.bitsPerPixel = message[4]
	requestedFormat.depth = message[5]
	requestedFormat.bigEndian = message[6]
	requestedFormat.trueColour = message[7]
	requestedFormat.redMaximum = FbVncReadU16BE( message + 8 )
	requestedFormat.greenMaximum = FbVncReadU16BE( message + 10 )
	requestedFormat.blueMaximum = FbVncReadU16BE( message + 12 )
	requestedFormat.redShift = message[14]
	requestedFormat.greenShift = message[15]
	requestedFormat.blueShift = message[16]
	if( FbVncPixelFormatValid( requestedFormat, errorText ) = 0 ) then return 0
	server.pixelFormat = requestedFormat
	return -1
end function

private sub FbVncProcessEncodings( byref server as FbVncServer, byval message as const ubyte ptr )
	dim as ushort encodingCount = FbVncReadU16BE( message + 2 )
	dim as ulong encodingValue

	server.clientSupportsDesktopSize = 0
	for encodingIndex as integer = 0 to encodingCount - 1
		encodingValue = FbVncReadU32BE( message + 4 + encodingIndex * 4 )
		if( encodingValue = FBVNC_ENCODING_DESKTOP_SIZE ) then server.clientSupportsDesktopSize = -1
	next encodingIndex
end sub

private sub FbVncProcessFramebufferRequest( byref server as FbVncServer, byval message as const ubyte ptr )
	server.requestIncremental = ( message[1] <> 0 )
	server.requestX = FbVncReadU16BE( message + 2 )
	server.requestY = FbVncReadU16BE( message + 4 )
	server.requestWidth = FbVncReadU16BE( message + 6 )
	server.requestHeight = FbVncReadU16BE( message + 8 )
	server.updateRequested = -1
end sub

private sub FbVncProcessKeyEvent( byref server as FbVncServer, byval message as const ubyte ptr )
	dim as FbVncServerEvent eventData

	FbVncClearEvent eventData
	eventData.eventType = FBVNC_EVENT_KEY
	eventData.keyDown = ( message[1] <> 0 )
	eventData.keySymbol = FbVncReadU32BE( message + 4 )
	FbVncQueueEvent server, eventData
end sub

private sub FbVncProcessPointerEvent( byref server as FbVncServer, byval message as const ubyte ptr )
	dim as FbVncServerEvent eventData

	FbVncClearEvent eventData
	eventData.eventType = FBVNC_EVENT_POINTER
	eventData.buttonMask = message[1]
	eventData.x = FbVncReadU16BE( message + 2 )
	eventData.y = FbVncReadU16BE( message + 4 )
	FbVncQueueEvent server, eventData
end sub

private sub FbVncProcessClipboardEvent( byref server as FbVncServer, byval message as const ubyte ptr )
	dim as FbVncServerEvent eventData
	dim as ulong textLength = FbVncReadU32BE( message + 4 )

	FbVncClearEvent eventData
	eventData.eventType = FBVNC_EVENT_CLIPBOARD
	if( textLength > 0 ) then
		eventData.text = space( textLength )
		__builtin_memcpy strptr( eventData.text ), message + 8, textLength
	end if
	FbVncQueueEvent server, eventData
end sub

private function FbVncProcessClientMessage( byref server as FbVncServer, byval message as const ubyte ptr, byref errorText as string ) as integer
	select case message[0]
	case FBVNC_CLIENT_SET_PIXEL_FORMAT
		return FbVncProcessPixelFormat( server, message, errorText )
	case FBVNC_CLIENT_SET_ENCODINGS
		FbVncProcessEncodings server, message
	case FBVNC_CLIENT_FRAMEBUFFER_REQUEST
		FbVncProcessFramebufferRequest server, message
	case FBVNC_CLIENT_KEY_EVENT
		FbVncProcessKeyEvent server, message
	case FBVNC_CLIENT_POINTER_EVENT
		FbVncProcessPointerEvent server, message
	case FBVNC_CLIENT_CUT_TEXT
		FbVncProcessClipboardEvent server, message
	end select
	return -1
end function

function FbVncServerPump( byref server as FbVncServer, byref errorText as string ) as integer
	dim as integer requiredBytes
	dim as integer bytesRead
	dim as integer tailOffset
	dim as integer freeBytes
	dim as integer messagesProcessed = 0
	dim as string parserError

	errorText = ""
	if( server.connected = 0 orelse server.clientHandle = 0 ) then
		errorText = "No VNC client is connected."
		return 0
	end if
	if( server.receiveData = 0 ) then
		return FbVncClientFailure( server, "The VNC receive buffer is unavailable.", errorText )
	end if
	/' Preserve one response for every pipelined framebuffer request. '/
	if( server.updateRequested ) then return -1

	do
		while( server.receiveCount > 0 andalso messagesProcessed < FBVNC_MAX_MESSAGES_PER_PUMP )
			requiredBytes = FbVncRequiredMessageBytes( server.receiveData + server.receiveOffset, server.receiveCount, parserError )
			if( len( parserError ) > 0 ) then return FbVncClientFailure( server, parserError, errorText )
			if( requiredBytes = 0 ) then exit while
			if( FbVncProcessClientMessage( server, server.receiveData + server.receiveOffset, parserError ) = 0 ) then
				return FbVncClientFailure( server, parserError, errorText )
			end if
			server.receiveOffset += requiredBytes
			server.receiveCount -= requiredBytes
			messagesProcessed += 1
			if( server.updateRequested ) then exit do
		wend
		if( messagesProcessed >= FBVNC_MAX_MESSAGES_PER_PUMP ) then exit do

		if( server.receiveCount = 0 ) then
			server.receiveOffset = 0
		elseif( server.receiveOffset + server.receiveCount >= FBVNC_SERVER_RECEIVE_BYTES andalso server.receiveOffset > 0 ) then
			__builtin_memmove server.receiveData, server.receiveData + server.receiveOffset, server.receiveCount
			server.receiveOffset = 0
		end if
		tailOffset = server.receiveOffset + server.receiveCount
		freeBytes = FBVNC_SERVER_RECEIVE_BYTES - tailOffset
		if( freeBytes < 1 ) then
			return FbVncClientFailure( server, "The VNC receive buffer contains an incomplete oversized message.", errorText )
		end if

		if( FbVncNetReadSomeNow( server.clientHandle, server.receiveData + tailOffset, freeBytes, bytesRead, errorText ) = 0 ) then
			FbVncServerDisconnect server
			return 0
		end if
		if( bytesRead = 0 ) then exit do
		server.receiveCount += bytesRead
	loop
	return -1
end function

/' ------------------------------------------------------------------------- '/
/' Framebuffer and clipboard output                                          '/
/' ------------------------------------------------------------------------- '/

private function FbVncEnsureSendCapacity( byref server as FbVncServer, byval requiredBytes as ulongint, byref errorText as string ) as integer
	dim as ubyte ptr newData

	if( requiredBytes = 0 ) then return -1
	if( requiredBytes > FBVNC_SERVER_MAX_FRAMEBUFFER_BYTES ) then
		errorText = "The requested Raw rectangle exceeds the framebuffer limit."
		return 0
	end if
	if( server.sendData <> 0 andalso server.sendCapacity >= requiredBytes ) then return -1
	newData = allocate( requiredBytes )
	if( newData = 0 ) then
		errorText = "The Raw rectangle output buffer could not be allocated."
		return 0
	end if
	if( server.sendData <> 0 ) then deallocate server.sendData
	server.sendData = newData
	server.sendCapacity = requiredBytes
	return -1
end function

private function FbVncEnsurePreviousFramebuffer( byref server as FbVncServer ) as integer
	dim as ulongint requiredBytes
	dim as ulong ptr newPixels

	if( server.captureWidth < 1 orelse server.captureHeight < 1 ) then return 0
	requiredBytes = culngint( server.captureWidth ) * server.captureHeight * 4u
	if( requiredBytes = 0 orelse requiredBytes > FBVNC_SERVER_MAX_FRAMEBUFFER_BYTES ) then return 0
	if( server.previousPixels = 0 orelse server.previousCapacity < requiredBytes ) then
		newPixels = cptr( ulong ptr, allocate( requiredBytes ) )
		if( newPixels = 0 ) then return 0
		if( server.previousPixels <> 0 ) then deallocate server.previousPixels
		server.previousPixels = newPixels
		server.previousCapacity = requiredBytes
	end if
	if( server.previousWidth <> server.captureWidth orelse _
		server.previousHeight <> server.captureHeight ) then
		server.previousWidth = server.captureWidth
		server.previousHeight = server.captureHeight
		server.previousValid = 0
	end if
	return -1
end function

private sub FbVncFindDirtyRectangle( byref server as FbVncServer, byref rectangleX as integer, byref rectangleY as integer, byref rectangleWidth as integer, byref rectangleHeight as integer )
	dim as integer dirtyLeft = rectangleWidth
	dim as integer dirtyRight = -1
	dim as integer dirtyTop = rectangleHeight
	dim as integer dirtyBottom = -1
	dim as integer rowLeft
	dim as integer rowRight
	dim as const ulong ptr currentRow
	dim as const ulong ptr previousRow

	if( server.previousValid = 0 orelse server.previousPixels = 0 orelse _
		rectangleWidth < 1 orelse rectangleHeight < 1 ) then exit sub
	for rowIndex as integer = 0 to rectangleHeight - 1
		currentRow = cptr( const ulong ptr, _
			cptr( const ubyte ptr, server.capturePixels ) + _
			culngint( rectangleY + rowIndex ) * server.capturePitch + rectangleX * 4 _
		)
		previousRow = server.previousPixels + _
			culngint( rectangleY + rowIndex ) * server.previousWidth + rectangleX
		if( __builtin_memcmp( currentRow, previousRow, rectangleWidth * 4 ) <> 0 ) then
			rowLeft = 0
			while( rowLeft < rectangleWidth andalso currentRow[rowLeft] = previousRow[rowLeft] )
				rowLeft += 1
			wend
			rowRight = rectangleWidth - 1
			while( rowRight > rowLeft andalso currentRow[rowRight] = previousRow[rowRight] )
				rowRight -= 1
			wend
			if( rowLeft < dirtyLeft ) then dirtyLeft = rowLeft
			if( rowRight > dirtyRight ) then dirtyRight = rowRight
			if( rowIndex < dirtyTop ) then dirtyTop = rowIndex
			dirtyBottom = rowIndex
		end if
	next rowIndex

	if( dirtyRight < dirtyLeft orelse dirtyBottom < dirtyTop ) then
		rectangleWidth = 0
		rectangleHeight = 0
	else
		rectangleX += dirtyLeft
		rectangleY += dirtyTop
		rectangleWidth = dirtyRight - dirtyLeft + 1
		rectangleHeight = dirtyBottom - dirtyTop + 1
	end if
end sub

private sub FbVncRememberRectangle( byref server as FbVncServer, byval rectangleX as integer, byval rectangleY as integer, byval rectangleWidth as integer, byval rectangleHeight as integer )
	dim as const ubyte ptr sourceRow
	dim as ubyte ptr destinationRow
	dim as integer rowBytes

	if( server.previousPixels = 0 orelse server.capturePixels = 0 orelse _
		rectangleWidth < 1 orelse rectangleHeight < 1 ) then exit sub
	rowBytes = rectangleWidth * 4
	if( rectangleX = 0 andalso rectangleWidth = server.captureWidth andalso _
		server.capturePitch = rowBytes ) then
		sourceRow = cptr( const ubyte ptr, server.capturePixels ) + culngint( rectangleY ) * server.capturePitch
		destinationRow = cptr( ubyte ptr, server.previousPixels ) + culngint( rectangleY ) * rowBytes
		__builtin_memcpy destinationRow, sourceRow, culngint( rowBytes ) * rectangleHeight
	else
		for rowIndex as integer = 0 to rectangleHeight - 1
			sourceRow = cptr( const ubyte ptr, server.capturePixels ) + _
				culngint( rectangleY + rowIndex ) * server.capturePitch + rectangleX * 4
			destinationRow = cptr( ubyte ptr, server.previousPixels ) + _
				( culngint( rectangleY + rowIndex ) * server.previousWidth + rectangleX ) * 4u
			__builtin_memcpy destinationRow, sourceRow, rowBytes
		next rowIndex
	end if
	if( rectangleX = 0 andalso rectangleY = 0 andalso _
		rectangleWidth = server.captureWidth andalso rectangleHeight = server.captureHeight ) then
		server.previousValid = -1
	end if
end sub

private function FbVncSendRawPixels( byref server as FbVncServer, byval rectangleX as integer, byval rectangleY as integer, byval rectangleWidth as integer, byval rectangleHeight as integer, byref errorText as string ) as integer
	dim as integer bytesPerPixel = server.pixelFormat.bitsPerPixel \ 8
	dim as ulongint rowBytes = culngint( rectangleWidth ) * bytesPerPixel
	dim as ulongint rectangleBytes = rowBytes * rectangleHeight
	dim as const ubyte ptr sourceRow
	dim as ubyte ptr destinationRow
	dim as ulongint rowWritten
	dim as ulongint outputOffset

	if( rectangleWidth < 1 orelse rectangleHeight < 1 ) then return -1
	if( server.capturePixels = 0 orelse server.capturePitch < server.captureWidth * 4 ) then
		errorText = "The SCREEN snapshot pixels are unavailable."
		return 0
	end if

	/' A full native 32-bit snapshot is already the viewer's Raw wire payload. '/
	if( FbVncPixelFormatIsNative32( server.pixelFormat ) andalso _
		rectangleX = 0 andalso rectangleWidth = server.captureWidth andalso _
		server.capturePitch = server.captureWidth * 4 ) then
		sourceRow = cptr( const ubyte ptr, server.capturePixels ) + culngint( rectangleY ) * server.capturePitch
		return FbVncNetWriteExact( server.clientHandle, sourceRow, rectangleBytes, errorText )
	end if

	if( FbVncEnsureSendCapacity( server, rectangleBytes, errorText ) = 0 ) then return 0
	for rowIndex as integer = 0 to rectangleHeight - 1
		sourceRow = cptr( const ubyte ptr, server.capturePixels ) + _
			culngint( rectangleY + rowIndex ) * server.capturePitch + rectangleX * 4
		outputOffset = culngint( rowIndex ) * rowBytes
		destinationRow = server.sendData + outputOffset
		if( FbVncPixelFormatIsNative32( server.pixelFormat ) ) then
			__builtin_memcpy destinationRow, sourceRow, rowBytes
		else
			if( FbVncEncodePixels( cptr( const ulong ptr, sourceRow ), rectangleWidth, server.pixelFormat, destinationRow, rowBytes, rowWritten, errorText ) = 0 ) then return 0
			if( rowWritten <> rowBytes ) then
				errorText = "The Raw pixel encoder produced an unexpected row length."
				return 0
			end if
		end if
	next rowIndex
	return FbVncNetWriteExact( server.clientHandle, server.sendData, rectangleBytes, errorText )
end function

private function FbVncFrameIntervalElapsed( byref server as const FbVncServer ) as integer
	dim as double elapsedSeconds
	dim as double minimumSeconds

	if( server.maximumFramesPerSecond = 0 orelse server.lastCaptureTimeValid = 0 ) then return -1
	elapsedSeconds = timer - server.lastCaptureAt
	/' TIMER wraps at midnight on every supported FreeBASIC target. '/
	if( elapsedSeconds < 0.0 ) then elapsedSeconds += 86400.0
	minimumSeconds = 1.0 / server.maximumFramesPerSecond
	return ( elapsedSeconds >= minimumSeconds )
end function

function FbVncServerPresent( byref server as FbVncServer, byref errorText as string ) as integer
	dim as integer dimensionsChanged
	dim as integer resized
	dim as integer rectangleX
	dim as integer rectangleY
	dim as integer rectangleWidth
	dim as integer rectangleHeight
	dim as ulongint requestRight
	dim as ulongint requestBottom
	dim as integer rectangleCount
	dim as ubyte header( 0 to 27 )
	dim as integer headerBytes = 4

	/'
	    FramebufferUpdate begins with type, padding, and a rectangle count.
    Each rectangle then has x, y, width, height, and a signed 32-bit encoding.
    A resized SCREEN uses one DesktopSize header followed by one Raw rectangle.
	'/
	errorText = ""
	if( server.connected = 0 ) then
		errorText = "No VNC client is connected."
		return 0
	end if
	if( server.updateRequested = 0 ) then return -1
	/' Leave the request pending until the configured presentation interval. '/
	if( FbVncFrameIntervalElapsed( server ) = 0 ) then return -1
	if( FbVncCaptureCurrentScreen( server, dimensionsChanged, errorText ) = 0 ) then
		dim as string captureError = errorText
		return FbVncClientFailure( server, captureError, errorText )
	end if
	server.lastCaptureAt = timer
	server.lastCaptureTimeValid = -1

	resized = ( server.captureWidth <> server.announcedWidth orelse server.captureHeight <> server.announcedHeight )
	if( resized andalso server.clientSupportsDesktopSize = 0 ) then
		return FbVncClientFailure( server, "SCREEN changed size, but the VNC client did not advertise DesktopSize.", errorText )
	end if
	if( resized ) then
		rectangleX = 0
		rectangleY = 0
		rectangleWidth = server.captureWidth
		rectangleHeight = server.captureHeight
	else
		rectangleX = server.requestX
		rectangleY = server.requestY
		requestRight = culngint( server.requestX ) + server.requestWidth
		requestBottom = culngint( server.requestY ) + server.requestHeight
		if( rectangleX > server.captureWidth ) then rectangleX = server.captureWidth
		if( rectangleY > server.captureHeight ) then rectangleY = server.captureHeight
		if( requestRight > culngint( server.captureWidth ) ) then requestRight = server.captureWidth
		if( requestBottom > culngint( server.captureHeight ) ) then requestBottom = server.captureHeight
		rectangleWidth = cint( requestRight ) - rectangleX
		rectangleHeight = cint( requestBottom ) - rectangleY
		if( rectangleWidth < 0 ) then rectangleWidth = 0
		if( rectangleHeight < 0 ) then rectangleHeight = 0
	end if

	/'
	    Incremental update model

	    gfxlib has no portable dirty-region notification. A retained copy of
	    the last complete framebuffer lets the server find the smallest bounding
	    rectangle containing changes requested by the viewer. If that optional
	    allocation is unavailable, full requested rectangles remain functional.
	'/
	if( server.detectChanges ) then
		if( FbVncEnsurePreviousFramebuffer( server ) = 0 ) then
			server.detectChanges = 0
		elseif( resized = 0 andalso server.requestIncremental andalso server.previousValid ) then
			FbVncFindDirtyRectangle server, rectangleX, rectangleY, rectangleWidth, rectangleHeight
		end if
	end if

	for byteIndex as integer = 0 to ubound( header )
		header( byteIndex ) = 0
	next byteIndex
	header( 0 ) = FBVNC_SERVER_FRAMEBUFFER_UPDATE
	if( resized ) then rectangleCount += 1
	if( rectangleWidth > 0 andalso rectangleHeight > 0 ) then rectangleCount += 1
	FbVncWriteU16BE @header( 2 ), cushort( rectangleCount )

	if( resized ) then
		FbVncWriteU16BE @header( headerBytes ), 0
		FbVncWriteU16BE @header( headerBytes + 2 ), 0
		FbVncWriteU16BE @header( headerBytes + 4 ), cushort( server.captureWidth )
		FbVncWriteU16BE @header( headerBytes + 6 ), cushort( server.captureHeight )
		FbVncWriteU32BE @header( headerBytes + 8 ), FBVNC_ENCODING_DESKTOP_SIZE
		headerBytes += 12
	end if
	if( rectangleWidth > 0 andalso rectangleHeight > 0 ) then
		FbVncWriteU16BE @header( headerBytes ), cushort( rectangleX )
		FbVncWriteU16BE @header( headerBytes + 2 ), cushort( rectangleY )
		FbVncWriteU16BE @header( headerBytes + 4 ), cushort( rectangleWidth )
		FbVncWriteU16BE @header( headerBytes + 6 ), cushort( rectangleHeight )
		FbVncWriteU32BE @header( headerBytes + 8 ), FBVNC_ENCODING_RAW
		headerBytes += 12
	end if

	if( FbVncNetWriteExact( server.clientHandle, @header( 0 ), headerBytes, errorText ) = 0 ) then
		FbVncServerDisconnect server
		return 0
	end if
	if( rectangleWidth > 0 andalso rectangleHeight > 0 ) then
		if( FbVncSendRawPixels( server, rectangleX, rectangleY, rectangleWidth, rectangleHeight, errorText ) = 0 ) then
			FbVncServerDisconnect server
			return 0
		end if
		if( server.detectChanges ) then
			FbVncRememberRectangle server, rectangleX, rectangleY, rectangleWidth, rectangleHeight
		end if
	end if
	server.announcedWidth = server.captureWidth
	server.announcedHeight = server.captureHeight
	server.updateRequested = 0
	return -1
end function

function FbVncServerUpdate( byref server as FbVncServer, byref errorText as string ) as integer
	if( FbVncServerPump( server, errorText ) = 0 ) then return 0
	return FbVncServerPresent( server, errorText )
end function

function FbVncServerSendClipboard( byref server as FbVncServer, byref text as const string, byref errorText as string ) as integer
	dim as ubyte header( 0 to 7 )

	errorText = ""
	if( server.connected = 0 ) then
		errorText = "No VNC client is connected."
		return 0
	end if
	if( len( text ) > FBVNC_SERVER_MAX_CLIPBOARD_BYTES ) then
		errorText = "The clipboard text exceeds the VNC safety limit."
		return 0
	end if
	for byteIndex as integer = 0 to ubound( header )
		header( byteIndex ) = 0
	next byteIndex
	header( 0 ) = FBVNC_SERVER_CUT_TEXT
	FbVncWriteU32BE @header( 4 ), len( text )
	if( FbVncNetWriteExact( server.clientHandle, @header( 0 ), 8, errorText ) = 0 ) then
		FbVncServerDisconnect server
		return 0
	end if
	if( len( text ) > 0 ) then
		if( FbVncNetWriteExact( server.clientHandle, cptr( const ubyte ptr, strptr( text ) ), len( text ), errorText ) = 0 ) then
			FbVncServerDisconnect server
			return 0
		end if
	end if
	return -1
end function

function FbVncServerNextEvent( byref server as FbVncServer, byref eventData as FbVncServerEvent ) as integer
	FbVncClearEvent eventData
	if( server.eventCount < 1 ) then return 0
	eventData = server.events( server.eventHead )
	FbVncClearEvent server.events( server.eventHead )
	server.eventHead = ( server.eventHead + 1 ) mod FBVNC_SERVER_EVENT_QUEUE_SIZE
	server.eventCount -= 1
	return -1
end function

/' end of server.bas '/
