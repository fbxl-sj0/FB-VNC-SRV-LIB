/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: network.bas

    Purpose:

        Implement the server transport using only FreeBASIC OPEN TCP.

    Responsibilities:

        - listen for and accept one TCP client
        - implement bounded blocking handshake reads
        - provide non-blocking reads for the application update loop
        - encode and decode RFB big-endian integers

    This file intentionally does NOT contain:

        - native socket calls or headers
        - RFB handshaking and message parsing
        - graphics operations
'/

#include once "network.bi"

/' Large Raw rectangles should not be split into a system call per MiB. '/
const FBVNC_TCP_IO_CHUNK_BYTES = 16777216

/'
    FreeBASIC file-error behavior

    With runtime checking enabled, a failed GET or PUT transfers control before
    the following ERR check can run. Each routine that touches an OPEN TCP file
    therefore installs a local error target and translates the failure into the
    library's normal return value and errorText convention.
'/

private function FbVncElapsedMilliseconds( byval startedAt as double ) as ulong
	dim as double elapsed = timer - startedAt

	/' TIMER wraps at midnight on every supported FreeBASIC target. '/
	if( elapsed < 0.0 ) then elapsed += 86400.0
	return culng( elapsed * 1000.0 )
end function

private function FbVncBindHostIsSafe( byref bindHost as const string ) as integer
	for characterIndex as integer = 1 to len( bindHost )
		dim as integer characterValue = asc( mid( bindHost, characterIndex, 1 ) )
		if( characterValue <= 32 orelse characterValue = asc( "," ) orelse characterValue = asc( "=" ) ) then return 0
	next characterIndex
	return -1
end function

function FbVncNetListen( byref bindHost as const string, byval port as integer, byval backlog as integer, byref handle as integer, byref errorText as string ) as integer
	dim as string specification
	dim as integer ioError

	on local error goto listen_failure

	handle = 0
	errorText = ""
	if( port < 1 orelse port > 65535 ) then
		errorText = "The TCP port must be between 1 and 65535."
		return 0
	end if
	if( backlog < 1 orelse backlog > 64 ) then
		errorText = "The TCP backlog must be between 1 and 64."
		return 0
	end if
	if( len( bindHost ) > 0 andalso FbVncBindHostIsSafe( bindHost ) = 0 ) then
		errorText = "The TCP bind host contains an invalid option character."
		return 0
	end if

	specification = "port=" & ltrim( str( port ) ) & ",backlog=" & ltrim( str( backlog ) )
	if( len( bindHost ) > 0 ) then specification = "host=" & bindHost & "," & specification
	handle = freefile()
	if( open tcp server( specification as #handle ) <> 0 ) then
		errorText = "OPEN TCP SERVER failed with FreeBASIC error " & ltrim( str( err ) ) & "."
		handle = 0
		return 0
	end if

	return -1

listen_failure:
	ioError = err
	errorText = "OPEN TCP SERVER failed with FreeBASIC error " & ltrim( str( ioError ) ) & "."
	handle = 0
	return 0
end function

function FbVncNetAccept( byval listenerHandle as integer, byref clientHandle as integer, byref errorText as string ) as integer
	dim as integer ioError

	on local error goto accept_failure
	clientHandle = 0
	errorText = ""
	if( listenerHandle = 0 ) then
		errorText = "A VNC client cannot be accepted without a listener."
		return 0
	end if

	/' TCP ACCEPT is deliberately blocking in standard FreeBASIC. '/
	clientHandle = tcp accept( #listenerHandle )
	if( clientHandle = 0 ) then
		errorText = "TCP ACCEPT failed with FreeBASIC error " & ltrim( str( err ) ) & "."
		return 0
	end if
	return -1

accept_failure:
	ioError = err
	errorText = "TCP ACCEPT failed with FreeBASIC error " & ltrim( str( ioError ) ) & "."
	clientHandle = 0
	return 0
end function

sub FbVncNetClose( byref handle as integer )
	on local error goto close_failure
	if( handle <> 0 ) then
		close #handle
		handle = 0
	end if
	exit sub

close_failure:
	/' A disconnected TCP file number must never remain reusable as a handle. '/
	handle = 0
end sub

function FbVncNetHasData( byval handle as integer ) as integer
	on local error goto readiness_failure
	if( handle = 0 ) then return 0
	/' EOF means that no received byte is waiting on an OPEN TCP handle. '/
	return ( eof( handle ) = 0 )

readiness_failure:
	return 0
end function

function FbVncNetConnectionEnded( byval handle as integer ) as integer
	on local error goto connection_failure
	if( handle = 0 ) then return -1
	/' EOC is the connection-lost test and must not be used as readiness. '/
	return ( eoc( handle ) <> 0 )

connection_failure:
	return -1
end function

function FbVncNetReadSomeNow( byval handle as integer, byval buffer as ubyte ptr, byval maximumBytes as integer, byref bytesRead as integer, byref errorText as string ) as integer
	dim as integer ioError

	on local error goto read_failure
	bytesRead = 0
	errorText = ""
	if( handle = 0 orelse buffer = 0 orelse maximumBytes < 1 ) then
		errorText = "An invalid non-blocking TCP read was requested."
		return 0
	end if
	/' Drain bytes already on the wire before reporting the final EOC state. '/
	if( FbVncNetHasData( handle ) ) then
		get #handle, , buffer[0], maximumBytes, bytesRead
		if( err <> 0 ) then
			errorText = "TCP read failed with FreeBASIC error " & ltrim( str( err ) ) & "."
			bytesRead = 0
			return 0
		end if
	elseif( FbVncNetConnectionEnded( handle ) ) then
		errorText = "The VNC client closed the connection."
		return 0
	end if
	return -1

read_failure:
	ioError = err
	errorText = "TCP read failed with FreeBASIC error " & ltrim( str( ioError ) ) & "."
	bytesRead = 0
	return 0
end function

function FbVncNetReadExact( byval handle as integer, byval buffer as ubyte ptr, byval byteCount as ulongint, byval timeoutMilliseconds as integer, byref errorText as string ) as integer
	dim as ulongint totalRead = 0
	dim as integer bytesRead
	dim as integer requested
	dim as double startedAt = timer
	dim as integer ioError

	on local error goto read_failure

	errorText = ""
	if( handle = 0 orelse buffer = 0 ) then
		errorText = "An invalid TCP read was requested."
		return 0
	end if
	if( byteCount = 0 ) then return -1

	while( totalRead < byteCount )
		if( FbVncNetHasData( handle ) ) then
			/' Keep each GET count portable while amortizing large Raw frames. '/
			if( byteCount - totalRead > FBVNC_TCP_IO_CHUNK_BYTES ) then
				requested = FBVNC_TCP_IO_CHUNK_BYTES
			else
				requested = cint( byteCount - totalRead )
			end if
			bytesRead = 0
			get #handle, , buffer[totalRead], requested, bytesRead
			if( err <> 0 ) then
				errorText = "TCP read failed with FreeBASIC error " & ltrim( str( err ) ) & "."
				return 0
			end if
			if( bytesRead > 0 ) then totalRead += culngint( bytesRead )
		elseif( FbVncNetConnectionEnded( handle ) ) then
			errorText = "The VNC client closed the connection."
			return 0
		else
			sleep 1, 1
		end if

		if( timeoutMilliseconds >= 0 ) then
			if( FbVncElapsedMilliseconds( startedAt ) >= culng( timeoutMilliseconds ) ) then
				errorText = "Timed out while waiting for the VNC client."
				return 0
			end if
		end if
	wend
	return -1

read_failure:
	ioError = err
	errorText = "TCP read failed with FreeBASIC error " & ltrim( str( ioError ) ) & "."
	return 0
end function

function FbVncNetWriteExact( byval handle as integer, byval buffer as const ubyte ptr, byval byteCount as ulongint, byref errorText as string ) as integer
	dim as ulongint totalWritten = 0
	dim as integer requested
	dim as integer ioError

	on local error goto write_failure

	errorText = ""
	if( handle = 0 orelse buffer = 0 ) then
		errorText = "An invalid TCP write was requested."
		return 0
	end if
	if( byteCount = 0 ) then return -1

	while( totalWritten < byteCount )
		if( byteCount - totalWritten > FBVNC_TCP_IO_CHUNK_BYTES ) then
			requested = FBVNC_TCP_IO_CHUNK_BYTES
		else
			requested = cint( byteCount - totalWritten )
		end if
		put #handle, , buffer[totalWritten], requested
		if( err <> 0 ) then
			errorText = "TCP write failed with FreeBASIC error " & ltrim( str( err ) ) & "."
			return 0
		end if
		totalWritten += culngint( requested )
	wend
	return -1

write_failure:
	ioError = err
	errorText = "TCP write failed with FreeBASIC error " & ltrim( str( ioError ) ) & "."
	return 0
end function

function FbVncReadU16BE( byval buffer as const ubyte ptr ) as ushort
	if( buffer = 0 ) then return 0
	return cushort( cushort( buffer[0] ) shl 8 ) or cushort( buffer[1] )
end function

function FbVncReadU32BE( byval buffer as const ubyte ptr ) as ulong
	if( buffer = 0 ) then return 0
	return ( culng( buffer[0] ) shl 24 ) or _
		( culng( buffer[1] ) shl 16 ) or _
		( culng( buffer[2] ) shl 8 ) or culng( buffer[3] )
end function

sub FbVncWriteU16BE( byval buffer as ubyte ptr, byval value as ushort )
	if( buffer = 0 ) then exit sub
	buffer[0] = cubyte( ( value shr 8 ) and 255 )
	buffer[1] = cubyte( value and 255 )
end sub

sub FbVncWriteU32BE( byval buffer as ubyte ptr, byval value as ulong )
	if( buffer = 0 ) then exit sub
	buffer[0] = cubyte( ( value shr 24 ) and 255 )
	buffer[1] = cubyte( ( value shr 16 ) and 255 )
	buffer[2] = cubyte( ( value shr 8 ) and 255 )
	buffer[3] = cubyte( value and 255 )
end sub

/' end of network.bas '/
