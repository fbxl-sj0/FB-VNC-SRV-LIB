/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: capture.bas

    Purpose:

        Capture the current SCREEN and encode its pixels for RFB viewers.

    Responsibilities:

        - maintain a reusable 32-bit gfxlib snapshot image
        - copy the current work page through standard ScreenPtr information
        - validate true-colour channel masks and byte order
        - encode 8-bit, 16-bit, and 32-bit Raw pixels

    This file intentionally does NOT contain:

        - OPEN TCP access
        - RFB handshaking or update headers
        - window creation or page selection
'/

#include once "capture.bi"
#include once "builtin.bi"
#include once "fbgfx.bi"

using fb

private function FbVncChannelBitCount( byval maximumValue as ushort ) as integer
	dim as ulong value = maximumValue
	dim as integer bitCount = 0

	while( value > 0 )
		bitCount += 1
		value shr= 1
	wend
	return bitCount
end function

private function FbVncChannelMask( byval bitCount as integer, byval channelShift as ubyte ) as ulongint
	return ( ( culngint( 1 ) shl bitCount ) - 1u ) shl channelShift
end function

sub FbVncPixelFormatInitialise( byref pixelFormat as FbVncPixelFormat )
	pixelFormat.bitsPerPixel = 32
	pixelFormat.depth = 24
	pixelFormat.bigEndian = 0
	pixelFormat.trueColour = 1
	pixelFormat.redMaximum = 255
	pixelFormat.greenMaximum = 255
	pixelFormat.blueMaximum = 255
	pixelFormat.redShift = 16
	pixelFormat.greenShift = 8
	pixelFormat.blueShift = 0
end sub

function FbVncPixelFormatValid( byref pixelFormat as const FbVncPixelFormat, byref errorText as string ) as integer
	dim as integer redBits
	dim as integer greenBits
	dim as integer blueBits
	dim as ulongint redMask
	dim as ulongint greenMask
	dim as ulongint blueMask

	errorText = ""
	select case pixelFormat.bitsPerPixel
	case 8, 16, 32
	case else
		errorText = "The VNC client requested an unsupported bits-per-pixel value."
		return 0
	end select
	if( pixelFormat.depth < 1 orelse pixelFormat.depth > pixelFormat.bitsPerPixel ) then
		errorText = "The VNC client requested an invalid pixel depth."
		return 0
	end if
	if( pixelFormat.trueColour <> 1 ) then
		errorText = "Palette pixel formats are not supported."
		return 0
	end if
	if( pixelFormat.bigEndian > 1 ) then
		errorText = "The VNC client supplied an invalid endian flag."
		return 0
	end if
	if( pixelFormat.redMaximum = 0 orelse pixelFormat.greenMaximum = 0 orelse pixelFormat.blueMaximum = 0 ) then
		errorText = "The VNC client supplied an empty colour channel."
		return 0
	end if

	redBits = FbVncChannelBitCount( pixelFormat.redMaximum )
	greenBits = FbVncChannelBitCount( pixelFormat.greenMaximum )
	blueBits = FbVncChannelBitCount( pixelFormat.blueMaximum )
	if( redBits + greenBits + blueBits > pixelFormat.depth ) then
		errorText = "The VNC colour channels exceed the declared pixel depth."
		return 0
	end if
	if( pixelFormat.redShift + redBits > pixelFormat.bitsPerPixel orelse _
		pixelFormat.greenShift + greenBits > pixelFormat.bitsPerPixel orelse _
		pixelFormat.blueShift + blueBits > pixelFormat.bitsPerPixel ) then
		errorText = "A VNC colour channel extends beyond its wire pixel."
		return 0
	end if

	redMask = FbVncChannelMask( redBits, pixelFormat.redShift )
	greenMask = FbVncChannelMask( greenBits, pixelFormat.greenShift )
	blueMask = FbVncChannelMask( blueBits, pixelFormat.blueShift )
	if( ( redMask and greenMask ) <> 0 orelse _
		( redMask and blueMask ) <> 0 orelse _
		( greenMask and blueMask ) <> 0 ) then
		errorText = "The VNC client supplied overlapping colour channels."
		return 0
	end if

	return -1
end function

function FbVncPixelFormatIsNative32( byref pixelFormat as const FbVncPixelFormat ) as integer
	dim as ulong endianMarker = 1
	dim as integer littleEndianHost = ( cptr( ubyte ptr, @endianMarker )[0] = 1 )

	return ( littleEndianHost andalso _
		pixelFormat.bitsPerPixel = 32 andalso pixelFormat.depth = 24 andalso _
		pixelFormat.bigEndian = 0 andalso pixelFormat.trueColour <> 0 andalso _
		pixelFormat.redMaximum = 255 andalso pixelFormat.greenMaximum = 255 andalso pixelFormat.blueMaximum = 255 andalso _
		pixelFormat.redShift = 16 andalso pixelFormat.greenShift = 8 andalso pixelFormat.blueShift = 0 )
end function

function FbVncEncodePixels( byval sourcePixels as const ulong ptr, byval pixelCount as integer, byref pixelFormat as const FbVncPixelFormat, byval destination as ubyte ptr, byval destinationBytes as ulongint, byref bytesWritten as ulongint, byref errorText as string ) as integer
	dim as integer bytesPerPixel
	dim as ulongint requiredBytes
	dim as ulong sourcePixel
	dim as ulong wirePixel
	dim as ulong redValue
	dim as ulong greenValue
	dim as ulong blueValue
	dim as integer outputOffset
	dim as integer wireShift

	bytesWritten = 0
	errorText = ""
	if( sourcePixels = 0 orelse destination = 0 orelse pixelCount < 0 ) then
		errorText = "An invalid pixel conversion was requested."
		return 0
	end if
	if( FbVncPixelFormatValid( pixelFormat, errorText ) = 0 ) then return 0
	bytesPerPixel = pixelFormat.bitsPerPixel \ 8
	requiredBytes = culngint( pixelCount ) * bytesPerPixel
	if( requiredBytes > destinationBytes ) then
		errorText = "The RFB pixel output buffer is too small."
		return 0
	end if

	for pixelIndex as integer = 0 to pixelCount - 1
		sourcePixel = sourcePixels[pixelIndex]
		redValue = ( ( ( sourcePixel shr 16 ) and 255u ) * pixelFormat.redMaximum + 127u ) \ 255u
		greenValue = ( ( ( sourcePixel shr 8 ) and 255u ) * pixelFormat.greenMaximum + 127u ) \ 255u
		blueValue = ( ( sourcePixel and 255u ) * pixelFormat.blueMaximum + 127u ) \ 255u
		wirePixel = ( redValue shl pixelFormat.redShift ) or _
			( greenValue shl pixelFormat.greenShift ) or _
			( blueValue shl pixelFormat.blueShift )

		outputOffset = pixelIndex * bytesPerPixel
		for byteIndex as integer = 0 to bytesPerPixel - 1
			if( pixelFormat.bigEndian ) then
				wireShift = ( bytesPerPixel - 1 - byteIndex ) * 8
			else
				wireShift = byteIndex * 8
			end if
			destination[outputOffset + byteIndex] = cubyte( ( wirePixel shr wireShift ) and 255u )
		next byteIndex
	next pixelIndex

	bytesWritten = requiredBytes
	return -1
end function

function FbVncCaptureCurrentScreen( byref server as FbVncServer, byref dimensionsChanged as integer, byref errorText as string ) as integer
	dim as integer screenWidth
	dim as integer screenHeight
	dim as integer screenDepth
	dim as integer screenBytesPerPixel
	dim as integer screenPitch
	dim as ulongint framebufferBytes
	dim as any ptr newImage
	dim as integer imageWidth
	dim as integer imageHeight
	dim as integer imageBytesPerPixel
	dim as integer imagePitch
	dim as any ptr imagePixels
	dim as ulongint imageBytes
	dim as ulong ptr capturedRow
	dim as ulongint ptr capturedPairs
	dim as ubyte ptr screenBytes
	dim as ubyte ptr screenRow
	dim as const ulongint ptr screenPairs
	dim as ushort screenPixel16
	dim as ulong paletteColours( 0 to 255 )
	dim as integer paletteRed
	dim as integer paletteGreen
	dim as integer paletteBlue
	dim as ulong redValue
	dim as ulong greenValue
	dim as ulong blueValue

	dimensionsChanged = 0
	errorText = ""
	screeninfo screenWidth, screenHeight, screenDepth, screenBytesPerPixel, screenPitch
	screenBytes = cptr( ubyte ptr, screenptr )
	if( screenBytes = 0 orelse screenWidth < 1 orelse screenHeight < 1 ) then
		errorText = "No gfxlib SCREEN framebuffer is available."
		return 0
	end if
	if( screenWidth > FBVNC_SERVER_MAX_DIMENSION orelse screenHeight > FBVNC_SERVER_MAX_DIMENSION ) then
		errorText = "The SCREEN dimensions exceed the VNC safety limit."
		return 0
	end if
	/' gfxlib versions report this field either as bytes or as bits per pixel. '/
	if( screenBytesPerPixel > 8 ) then screenBytesPerPixel \= 8
	if( screenBytesPerPixel < 1 ) then screenBytesPerPixel = ( screenDepth + 7 ) \ 8
	if( screenBytesPerPixel < 1 orelse screenBytesPerPixel > 4 orelse _
		screenPitch < 0 orelse culngint( screenPitch ) < culngint( screenWidth ) * screenBytesPerPixel ) then
		errorText = "gfxlib returned an unsupported SCREEN pixel layout."
		return 0
	end if
	if( ( screenBytesPerPixel = 1 andalso screenDepth <> 8 ) orelse _
		( screenBytesPerPixel = 2 andalso screenDepth <> 15 andalso screenDepth <> 16 ) orelse _
		( screenBytesPerPixel >= 3 andalso screenDepth < 24 ) ) then
		errorText = "gfxlib returned an unsupported SCREEN depth and pitch combination."
		return 0
	end if
	framebufferBytes = culngint( screenWidth ) * screenHeight * 4u
	if( framebufferBytes > FBVNC_SERVER_MAX_FRAMEBUFFER_BYTES ) then
		errorText = "The SCREEN framebuffer exceeds the VNC allocation limit."
		return 0
	end if

	if( server.captureImage = 0 orelse _
		server.captureWidth <> screenWidth orelse server.captureHeight <> screenHeight ) then
		newImage = imagecreate( screenWidth, screenHeight, rgb( 0, 0, 0 ), 32 )
		if( newImage = 0 ) then
			errorText = "gfxlib could not allocate the VNC snapshot image."
			return 0
		end if
		if( imageinfo( newImage, imageWidth, imageHeight, imageBytesPerPixel, imagePitch, imagePixels, imageBytes ) <> 0 orelse _
			imageWidth <> screenWidth orelse imageHeight <> screenHeight orelse _
			imageBytesPerPixel <> 4 orelse imagePitch < screenWidth * 4 orelse imagePixels = 0 ) then
			imagedestroy newImage
			errorText = "gfxlib returned an invalid 32-bit snapshot image."
			return 0
		end if

		if( server.captureImage <> 0 ) then imagedestroy server.captureImage
		server.captureImage = newImage
		server.capturePixels = cptr( ulong ptr, imagePixels )
		server.captureWidth = imageWidth
		server.captureHeight = imageHeight
		server.capturePitch = imagePitch
		dimensionsChanged = -1
	end if

	/' Build the indexed palette before locking direct framebuffer memory. '/
	if( screenBytesPerPixel = 1 ) then
		for paletteIndex as integer = 0 to 255
			palette get paletteIndex, paletteRed, paletteGreen, paletteBlue
			paletteColours( paletteIndex ) = rgb( paletteRed, paletteGreen, paletteBlue ) and &h00FFFFFFu
		next paletteIndex
	end if

	/'
	    ScreenPtr addresses the selected gfxlib work page, including pixels that
	    remain outside a temporarily smaller resizable window viewport. Reading
	    it under ScreenLock avoids GET's viewport clipping and gives a stable
	    snapshot without relying on any window-system surface.
	'/
	screenlock
	for rowIndex as integer = 0 to screenHeight - 1
		screenRow = screenBytes + culngint( rowIndex ) * screenPitch
		capturedRow = cptr( ulong ptr, cptr( ubyte ptr, server.capturePixels ) + culngint( rowIndex ) * server.capturePitch )
		select case screenBytesPerPixel
		case 4
			/'
			    Two pixels fit in one ULongInt. Clearing both unused high bytes
			    with one load and store reduces loop overhead without depending on
			    a host byte order. Retain 32-bit accesses where either row lacks
			    the alignment required by stricter processor targets.
			'/
			if( ( culngint( screenRow ) and 7u ) = 0 andalso _
				( culngint( capturedRow ) and 7u ) = 0 ) then
				screenPairs = cptr( const ulongint ptr, screenRow )
				capturedPairs = cptr( ulongint ptr, capturedRow )
				for pairIndex as integer = 0 to ( screenWidth \ 2 ) - 1
					capturedPairs[pairIndex] = screenPairs[pairIndex] and &h00FFFFFF00FFFFFFull
				next pairIndex
				if( ( screenWidth and 1 ) <> 0 ) then
					capturedRow[screenWidth - 1] = cptr( ulong ptr, screenRow )[screenWidth - 1] and &h00FFFFFFu
				end if
			else
				for columnIndex as integer = 0 to screenWidth - 1
					capturedRow[columnIndex] = cptr( ulong ptr, screenRow )[columnIndex] and &h00FFFFFFu
				next columnIndex
			end if
		case 3
			for columnIndex as integer = 0 to screenWidth - 1
				capturedRow[columnIndex] = culng( screenRow[columnIndex * 3 + 2] ) shl 16 or _
					culng( screenRow[columnIndex * 3 + 1] ) shl 8 or _
					culng( screenRow[columnIndex * 3] )
			next columnIndex
		case 2
			for columnIndex as integer = 0 to screenWidth - 1
				screenPixel16 = cptr( ushort ptr, screenRow )[columnIndex]
				if( screenDepth = 15 ) then
					redValue = ( ( screenPixel16 shr 10 ) and 31u ) * 255u \ 31u
					greenValue = ( ( screenPixel16 shr 5 ) and 31u ) * 255u \ 31u
				else
					redValue = ( ( screenPixel16 shr 11 ) and 31u ) * 255u \ 31u
					greenValue = ( ( screenPixel16 shr 5 ) and 63u ) * 255u \ 63u
				end if
				blueValue = ( screenPixel16 and 31u ) * 255u \ 31u
				capturedRow[columnIndex] = redValue shl 16 or greenValue shl 8 or blueValue
			next columnIndex
		case 1
			for columnIndex as integer = 0 to screenWidth - 1
				capturedRow[columnIndex] = paletteColours( screenRow[columnIndex] )
			next columnIndex
		end select
	next rowIndex
	screenunlock
	return -1
end function

sub FbVncCaptureDestroy( byref server as FbVncServer )
	if( server.captureImage <> 0 ) then imagedestroy server.captureImage
	server.captureImage = 0
	server.capturePixels = 0
	server.captureWidth = 0
	server.captureHeight = 0
	server.capturePitch = 0
end sub

/' end of capture.bas '/
