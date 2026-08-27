/'
    Project: FreeBASIC VNC Screen Server Library
    --------------------------------------------

    File: fbvnc_server.bi

    Purpose:

        Provide the single public include for applications using the library.

    Responsibilities:

        - expose server configuration and event types
        - expose the complete VNC screen-server lifecycle API

    This file intentionally does NOT contain:

        - implementation code
        - private protocol helpers
        - platform-specific declarations
'/

#ifndef FBVNC_SERVER_PUBLIC_BI
#define FBVNC_SERVER_PUBLIC_BI

#include once "server.bi"

#endif

/' end of fbvnc_server.bi '/
