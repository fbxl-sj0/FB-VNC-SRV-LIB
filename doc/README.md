# FB-VNC-SRV-LIB documentation

This directory documents the pure FreeBASIC library that presents the current gfxlib `SCREEN` framebuffer through RFB. The project-level [README](../README.md) gives a compact overview. The documents here define the complete application contract.

## Start here

| Goal | Document |
| --- | --- |
| Build and serve a first SCREEN | [Getting started](getting-started.md) |
| Look up every option, event, and lifecycle call | [API reference](api-reference.md) |
| Integrate the server into a microcontroller GUI | [Microcontroller integration](microcontroller-integration.md) |
| Understand ownership and connection state | [Architecture and lifecycle](architecture-and-lifecycle.md) |
| Configure public binding and authentication | [Networking and security](networking-and-security.md) |
| Plan memory and tune update cost | [Framebuffer and performance](framebuffer-and-performance.md) |
| Review the measured viewer/server optimization run | [Performance findings, 2026-08-27](../../doc/performance-findings-2026-08-27.md) |
| Check exact RFB compatibility | [Protocol support](protocol-support.md) |
| Run tests, profiling, and portability checks | [Testing and portability](testing-and-portability.md) |

## Core contract

The application owns one `FbVncServer` value and calls the API serially from the thread that owns gfxlib. The library:

- listens and accepts through standard FreeBASIC `OPEN TCP SERVER` and `TCP ACCEPT`;
- captures the current selected gfxlib work page through `ScreenPtr` under `ScreenLock`;
- serves one RFB viewer at a time;
- sends Raw framebuffer rectangles and DesktopSize notifications;
- returns remote key, pointer, and clipboard input through a bounded queue;
- optionally requires classic VNC authentication;
- never injects input, touches a host clipboard, or calls an operating-system API.

The library does not create hidden threads. This makes its scheduling and memory behavior explicit on small targets and lets the same code compile on FreeBASIC platforms without threading.

## Related viewer

The parent [FB-VNC](../../README.md) project is the matching portable viewer. Its detailed documentation is in [FB-VNC/doc](../../doc/README.md).

<!-- end of FB-VNC-SRV-LIB/doc/README.md -->
