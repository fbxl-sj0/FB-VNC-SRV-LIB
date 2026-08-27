# Networking and security

The server uses FreeBASIC's portable TCP file interface. It does not call Berkeley sockets, Winsock, or a platform firewall API. Binding to a public address is fully supported, but the application remains responsible for choosing an appropriate security and network policy.

## Binding a listener

The default is loopback-only TCP port 5900:

```freebasic
options.bindHost = "127.0.0.1"
options.port = 5900
```

Use a particular interface address when the service should be reachable only through that interface:

```freebasic
options.bindHost = "192.0.2.25"
options.port = 5900
```

Use the supplied constants to listen on every IPv4 or IPv6 interface:

```freebasic
options.bindHost = FBVNC_SERVER_BIND_ALL_IPV4  /' 0.0.0.0 '/
/' or '/
options.bindHost = FBVNC_SERVER_BIND_ALL_IPV6  /' :: '/
```

The library does not refuse wildcard or non-loopback addresses. The same standard `OPEN TCP SERVER` path is used for local and public bindings. Whether IPv6 and dual-stack behavior are available depends on the FreeBASIC runtime and networking support of the target platform.

The listener backlog defaults to one, matching the library's single-viewer design. A listener remains open after the current viewer disconnects, allowing the application to call `FbVncServerAccept` again.

## FreeBASIC stream behavior

The transport treats two FreeBASIC conditions differently:

- `EOF` means no bytes are currently waiting. A non-blocking pump returns control to the application and tries again later.
- `EOC` means end of connection. The viewer has disconnected or the stream is no longer usable.

Partial RFB messages are normal on TCP. The receive buffer retains them until a later pump supplies the remaining bytes. Application code should not interpret an idle `Pump` as a disconnect.

## Security modes

| Mode | Behavior |
| --- | --- |
| `FBVNC_SERVER_SECURITY_NONE_ONLY` | Offers or selects RFB security type 1. This is the default for local demonstrations. |
| `FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED` | Requires RFB security type 2 and a password of one to eight bytes. |
| `FBVNC_SERVER_SECURITY_NONE_OR_VNC_AUTH` | Offers both choices to RFB 3.7/3.8 viewers. For RFB 3.3, selects VNC authentication because that version has no client-selected security list. |

Use required authentication for a board that is reachable by other machines:

```freebasic
options.bindHost = FBVNC_SERVER_BIND_ALL_IPV4
options.securityMode = FBVNC_SERVER_SECURITY_VNC_AUTH_REQUIRED
options.password = "secret42"
```

Classic VNC authentication uses only the first eight password bytes. The library rejects an empty password in required or mixed authentication modes rather than silently offering a useless credential.

## Challenge generation

VNC authentication sends a fresh 16-byte challenge and checks the client's DES response. The built-in portable generator avoids repeating challenges during ordinary operation and requires no host API. A device with a hardware random-number generator should supply it through the callback:

```freebasic
function FillChallenge cdecl( _
    byval context as any ptr, _
    byval destination as ubyte ptr, _
    byval byteCount as uinteger _
) as integer
    /' Fill every destination byte from the board entropy source. '/
    return -1
end function

options.randomBytes = @FillChallenge
options.randomBytesContext = @boardState
```

The callback must fill exactly `byteCount` bytes and return `-1` for success. It receives 16 bytes for the VNC challenge. Returning zero aborts authentication cleanly.

The response comparison examines the complete response rather than returning at the first mismatching byte. This avoids making the mismatch position visible through an obvious early-exit timing difference.

## What VNC authentication protects

Classic VNC authentication proves knowledge of an eight-byte password during connection setup. It does not encrypt:

- framebuffer pixels;
- keyboard or pointer events;
- clipboard text;
- the remainder of the RFB session.

It also has a small password space by modern standards. A public bind makes the TCP port reachable according to the surrounding network and firewall configuration, but it does not make classic VNC cryptographically modern.

For an untrusted network, place the connection inside a separately established secure tunnel or private network. That tunnel is intentionally outside this pure FreeBASIC library.

## Deployment checklist

Before exposing a device beyond loopback:

1. Select the narrowest useful bind address.
2. Require VNC authentication unless another access-control layer already protects the listener.
3. Use a unique eight-byte password and do not embed a shared fleet password in published firmware.
4. Supply hardware entropy when the board provides it.
5. Treat keyboard and clipboard data as cleartext unless a secure transport surrounds RFB.
6. Decide how the application will return to `Accept` after a disconnect.
7. Verify the actual interface and firewall exposure from a second machine.

The mixed None-or-authentication mode is intended for compatibility environments. Because a client can select None under RFB 3.7 or 3.8, it must not be treated as authenticated access.

<!-- end of FB-VNC-SRV-LIB/doc/networking-and-security.md -->
