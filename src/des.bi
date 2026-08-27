/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: des.bi

    Purpose:

        Declare the classic VNC challenge-response helper.

    Responsibilities:

        - encrypt a 16-byte VNC authentication challenge
        - derive the protocol DES key from an eight-byte password

    This file intentionally does NOT contain:

        - password prompting or storage policy
        - transport input/output
        - any non-VNC authentication method
'/

#ifndef FBVNC_SERVER_DES_BI
#define FBVNC_SERVER_DES_BI

declare sub FbVncEncryptChallenge( byref password as const string, byval challenge as ubyte ptr )

#endif

/' end of des.bi '/
