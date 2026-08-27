/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: server.bi

    Purpose:

        Declare the public API for presenting the current SCREEN over VNC.

    Responsibilities:

        - configure, listen, accept, update, and close one RFB server
        - expose remote input through a bounded portable event queue
        - send and receive RFB clipboard text
        - preserve a serial caller-owned update model on every target

    This file intentionally does NOT contain:

        - operating-system APIs
        - application window creation
        - automatic input injection or host clipboard access
'/

#ifndef FBVNC_SERVER_BI
#define FBVNC_SERVER_BI

#include once "common.bi"

declare sub FbVncServerOptionsInitialise( byref options as FbVncServerOptions )
declare sub FbVncServerInitialise( byref server as FbVncServer )

/'
    Listener and security configuration

    bindHost accepts loopback, a specific local address, or the public wildcard
    constants from common.bi. securityMode selects None, required classic VNC
    authentication, or both. Classic authentication uses at most eight password
    bytes and does not encrypt the session.
'/

/'
    Lifecycle return convention

    Functions return -1 on success and 0 on failure. On failure, errorText
    contains a stable application-facing explanation. Accept blocks in the
    standard TCP ACCEPT call; Pump, Present, and Update do not wait for input.
'/
declare function FbVncServerListen( byref server as FbVncServer, byref options as const FbVncServerOptions, byref errorText as string ) as integer
declare function FbVncServerAccept( byref server as FbVncServer, byref errorText as string ) as integer
declare function FbVncServerPump( byref server as FbVncServer, byref errorText as string ) as integer
declare function FbVncServerPresent( byref server as FbVncServer, byref errorText as string ) as integer
declare function FbVncServerUpdate( byref server as FbVncServer, byref errorText as string ) as integer

/' Received events remain queued across a client disconnection until drained. '/
declare function FbVncServerNextEvent( byref server as FbVncServer, byref eventData as FbVncServerEvent ) as integer
declare function FbVncServerSendClipboard( byref server as FbVncServer, byref text as const string, byref errorText as string ) as integer

declare function FbVncServerIsListening( byref server as const FbVncServer ) as integer
declare function FbVncServerIsConnected( byref server as const FbVncServer ) as integer
declare sub FbVncServerDisconnect( byref server as FbVncServer )
declare sub FbVncServerClose( byref server as FbVncServer )

#endif

/' end of server.bi '/
