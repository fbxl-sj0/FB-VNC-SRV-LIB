/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: test_authentication.bas

    Purpose:

        Verify classic VNC authentication over a complete RFB 3.8 handshake.

    Responsibilities:

        - verify the DES response helper against a known protocol vector
        - reject one incorrect password response
        - accept correct RFB 3.8 and RFB 3.3 responses on the same listener
        - exercise the application's portable random-byte callback

    This file intentionally does NOT contain:

        - operating-system socket or entropy APIs
        - framebuffer update testing
        - encrypted transport or non-RFB authentication methods
'/

#include once "fbvnc_server.bi"
#include once "network.bi"
#include once "des.bi"
#include once "fbgfx.bi"

using fb

const TEST_AUTH_PORT = 5999
const TEST_AUTH_PASSWORD = "password"

type AuthenticationClientState
	password as string
	protocolMinor as integer
	expectSuccess as integer
	result as integer
	errorText as string
end type

private function FixedChallengeBytes( byval context as any ptr, byval destination as ubyte ptr, byval byteCount as integer ) as integer
	dim as integer ptr callCount = cptr( integer ptr, context )

	if( destination = 0 orelse byteCount <> 16 orelse callCount = 0 ) then return 0
	for byteIndex as integer = 0 to byteCount - 1
		destination[byteIndex] = byteIndex
	next byteIndex
	*callCount += 1
	return -1
end function

private sub AuthenticationClientFail( byval state as AuthenticationClientState ptr, byref message as const string, byref handle as integer )
	state->result = 0
	state->errorText = message
	FbVncNetClose handle
end sub

private sub AuthenticationClient( byval parameter as any ptr )
	dim as AuthenticationClientState ptr state = cptr( AuthenticationClientState ptr, parameter )
	dim as integer handle
	dim as string specification = "host=127.0.0.1,port=" & ltrim( str( TEST_AUTH_PORT ) )
	dim as string clientVersion
	dim as string errorText
	dim as ubyte banner( 0 to 11 )
	dim as ubyte securityCount
	dim as ubyte securityTypes( 0 to 1 )
	dim as ubyte selection = 2
	dim as ubyte challenge( 0 to 15 )
	dim as ubyte resultBytes( 0 to 3 )
	dim as ulong resultCode
	dim as ulong reasonLength
	dim as string failureReason
	dim as ubyte sharedFlag = 1
	dim as ubyte initialisation( 0 to 23 )
	dim as ulong desktopNameLength
	dim as string desktopName

	state->result = 0
	state->errorText = ""
	handle = freefile()
	if( open tcp( specification as #handle ) <> 0 ) then
		AuthenticationClientFail state, "The authentication client could not connect.", handle
		exit sub
	end if
	if( state->protocolMinor = 3 ) then
		clientVersion = !"RFB 003.003\n"
	else
		clientVersion = !"RFB 003.008\n"
	end if
	if( FbVncNetReadExact( handle, @banner( 0 ), 12, 5000, errorText ) = 0 ) then goto client_failure
	if( FbVncNetWriteExact( handle, cptr( const ubyte ptr, strptr( clientVersion ) ), 12, errorText ) = 0 ) then goto client_failure
	if( state->protocolMinor = 3 ) then
		if( FbVncNetReadExact( handle, @resultBytes( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
		if( FbVncReadU32BE( @resultBytes( 0 ) ) <> 2 ) then
			errorText = "The RFB 3.3 server did not select classic VNC authentication."
			goto client_failure
		end if
	else
		if( FbVncNetReadExact( handle, @securityCount, 1, 5000, errorText ) = 0 ) then goto client_failure
		if( securityCount <> 1 ) then
			errorText = "The server offered an unexpected number of security types."
			goto client_failure
		end if
		if( FbVncNetReadExact( handle, @securityTypes( 0 ), securityCount, 5000, errorText ) = 0 ) then goto client_failure
		if( securityTypes( 0 ) <> 2 ) then
			errorText = "The server did not require classic VNC authentication."
			goto client_failure
		end if
		if( FbVncNetWriteExact( handle, @selection, 1, errorText ) = 0 ) then goto client_failure
	end if
	if( FbVncNetReadExact( handle, @challenge( 0 ), 16, 5000, errorText ) = 0 ) then goto client_failure
	FbVncEncryptChallenge state->password, @challenge( 0 )
	if( FbVncNetWriteExact( handle, @challenge( 0 ), 16, errorText ) = 0 ) then goto client_failure
	if( FbVncNetReadExact( handle, @resultBytes( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
	resultCode = FbVncReadU32BE( @resultBytes( 0 ) )

	if( state->expectSuccess ) then
		if( resultCode <> 0 ) then
			errorText = "The server rejected the correct VNC password."
			goto client_failure
		end if
		if( FbVncNetWriteExact( handle, @sharedFlag, 1, errorText ) = 0 ) then goto client_failure
		if( FbVncNetReadExact( handle, @initialisation( 0 ), 24, 5000, errorText ) = 0 ) then goto client_failure
		desktopNameLength = FbVncReadU32BE( @initialisation( 20 ) )
		if( desktopNameLength > 1024 ) then
			errorText = "The authentication server returned an unreasonable desktop name."
			goto client_failure
		end if
		if( desktopNameLength > 0 ) then
			desktopName = space( desktopNameLength )
			if( FbVncNetReadExact( handle, cptr( ubyte ptr, strptr( desktopName ) ), desktopNameLength, 5000, errorText ) = 0 ) then goto client_failure
		end if
	else
		if( resultCode = 0 ) then
			errorText = "The server accepted an incorrect VNC password."
			goto client_failure
		end if
		if( FbVncNetReadExact( handle, @resultBytes( 0 ), 4, 5000, errorText ) = 0 ) then goto client_failure
		reasonLength = FbVncReadU32BE( @resultBytes( 0 ) )
		if( reasonLength < 1 orelse reasonLength > 1024 ) then
			errorText = "The authentication failure reason has an invalid length."
			goto client_failure
		end if
		failureReason = space( reasonLength )
		if( FbVncNetReadExact( handle, cptr( ubyte ptr, strptr( failureReason ) ), reasonLength, 5000, errorText ) = 0 ) then goto client_failure
	end if

	state->result = -1
	FbVncNetClose handle
	exit sub

client_failure:
	AuthenticationClientFail state, errorText, handle
end sub

private function RunAuthenticationAttempt( byref server as FbVncServer, byref state as AuthenticationClientState, byval expectServerSuccess as integer, byref errorText as string ) as integer
	dim as any ptr clientThread
	dim as integer accepted

	clientThread = threadcreate( @AuthenticationClient, @state )
	if( clientThread = 0 ) then
		errorText = "The authentication client thread could not be created."
		return 0
	end if
	accepted = FbVncServerAccept( server, errorText )
	threadwait clientThread
	if( state.result = 0 ) then
		errorText = state.errorText
		return 0
	end if
	if( ( accepted <> 0 ) <> ( expectServerSuccess <> 0 ) ) then
		if( expectServerSuccess ) then
			errorText = "The server rejected the expected successful authentication."
		else
			errorText = "The server accepted the expected failed authentication."
		end if
		return 0
	end if
	if( accepted ) then FbVncServerDisconnect server
	return -1
end function

dim as ubyte knownChallenge( 0 to 15 )
dim as ubyte knownResponse( 0 to 15 ) = { _
	&hB8, &h66, &h92, &h41, &h25, &hC8, &hEE, &hBB, _
	&h9D, &hEB, &hC1, &hDB, &h61, &hC5, &h38, &hE2 }
dim as FbVncServer server
dim as FbVncServerOptions options
dim as AuthenticationClientState clientState
dim as integer randomCallbackCount = 0
dim as integer failures = 0
dim as string errorText

for byteIndex as integer = 0 to 15
	knownChallenge( byteIndex ) = byteIndex
next byteIndex
FbVncEncryptChallenge TEST_AUTH_PASSWORD, @knownChallenge( 0 )
for byteIndex as integer = 0 to 15
	if( knownChallenge( byteIndex ) <> knownResponse( byteIndex ) ) then failures += 1
next byteIndex

if( screenres( 16, 16, 32 ) <> 0 orelse screenptr = 0 ) then
	print "The authentication test could not create a gfxlib SCREEN."
	end 1
end if
FbVncServerInitialise server
FbVncServerOptionsInitialise options
options.port = TEST_AUTH_PORT
options.desktopName = "FB VNC authentication test"
options.securityMode = FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED
options.password = TEST_AUTH_PASSWORD
options.randomBytes = @FixedChallengeBytes
options.randomBytesContext = @randomCallbackCount
if( FbVncServerListen( server, options, errorText ) = 0 ) then
	print errorText
	screen 0
	end 1
end if

clientState.password = "incorrect"
clientState.protocolMinor = 8
clientState.expectSuccess = 0
if( RunAuthenticationAttempt( server, clientState, 0, errorText ) = 0 ) then failures += 1

clientState.password = TEST_AUTH_PASSWORD
clientState.protocolMinor = 8
clientState.expectSuccess = -1
if( RunAuthenticationAttempt( server, clientState, -1, errorText ) = 0 ) then failures += 1

clientState.password = TEST_AUTH_PASSWORD
clientState.protocolMinor = 3
clientState.expectSuccess = -1
if( RunAuthenticationAttempt( server, clientState, -1, errorText ) = 0 ) then failures += 1

if( randomCallbackCount <> 3 ) then failures += 1
FbVncServerClose server
screen 0

if( failures = 0 ) then
	print "Classic VNC authentication test passed."
else
	print "Classic VNC authentication failures:"; failures
	if( len( errorText ) > 0 ) then print errorText
end if
end failures

/' end of test_authentication.bas '/
