# Testing and portability

The server is built and tested with FreeBASIC 1.20.3. Its production code uses standard FreeBASIC language, runtime, gfxlib, and `OPEN TCP` facilities. It has no operating-system API or third-party library dependency.

## Build commands

From `FB-VNC-SRV-LIB`:

```text
make
make test
make profile
make profile-compare
```

The normal build produces `libfbvncsrv.a` and `fbvnc-server-demo`. Applications link the archive directly:

```text
fbc -O 2 -exx -i src application.bas libfbvncsrv.a
```

The default archive and demo use gfxlib2. Build and link the separately named gfxlib3 variant when an application requires the new backend:

```text
make gfx3
fbc -gfx3 -O 2 -exx -i src application.bas libfbvncsrv-gfx3.a
```

The Makefile variables may be overridden for a cross compiler or target-specific flags. Keep an application's archive and final gfxlib selection matched.

## Automated test coverage

`make test` builds and runs the following categories:

| Area | What is checked |
| --- | --- |
| Pixel conversion | Known true-colour values in supported wire layouts and byte orders |
| SCREEN capture | Real gfxlib 8-bit, 16-bit, and 32-bit display modes |
| TCP integration | Full and incremental Raw updates over standard `OPEN TCP` |
| Input | Key, pointer, and clipboard messages from a test viewer |
| Public binding | Listener creation through the all-IPv4-interfaces address |
| Authentication | Accepted and rejected passwords, known DES vector, entropy callback, and RFB 3.3/3.8 negotiation |
| Change detection | Full refresh, changed rectangle, and unchanged empty update behavior |

Some integration tests compile with multithreading so a test viewer and server can run in one process. That does not add threads to the production library. Its public calls remain serial and caller-owned.

## Profiling

`make profile` builds repeatable measurements rather than relying on visual impressions:

- a framebuffer capture microbenchmark;
- a localhost sequence of full Raw updates;
- a localhost incremental sequence that changes one pixel per frame.

The output includes elapsed time, frame rate, and transferred bytes. It deliberately has no fixed performance assertion because CPU speed, gfxlib backend, memory bandwidth, and compiler target affect the result.

`make profile-compare` builds the same workloads twice and labels the gfxlib2 and gfxlib3 results. This target led to gfxlib2 becoming the default after its capture path measured 2.3 to 2.5 times faster on the development system. Retain both measurements when evaluating a future backend change; do not compare one run against a different resolution or page count.

When comparing a change, keep resolution, colour depth, compiler flags, viewer request pattern, and selected gfxlib page count constant. Compare both CPU time and bytes transferred. An optimization that saves bandwidth may still add a full framebuffer comparison.

## Manual interoperability test

Start the example on a test port:

```text
./fbvnc-server-demo 5999 127.0.0.1
```

Connect the matching viewer from the parent project:

```text
../fbvnc 127.0.0.1::5999
```

Verify:

1. The initial desktop appears with correct colours.
2. Pointer and keyboard events change the demo as expected.
3. Clipboard text moves in both directions through the applications.
4. Resizing the demo updates the viewer dimensions.
5. Disconnecting the viewer does not close the listener.
6. A second viewer can connect after the application calls `Accept` again.

For public-bind testing, use a specific non-loopback address or `0.0.0.0`, enable required authentication, and connect from another machine. Do not use None security on an untrusted network merely for test convenience.

## Portability boundaries

The following choices are portable by design:

- TCP transport goes through `OPEN TCP SERVER` and `TCP ACCEPT`.
- Display access goes through `ScreenInfo`, `ScreenPtr`, and `ScreenLock`.
- Timing and allocation use the FreeBASIC runtime.
- Remote input is returned as data instead of injected into a host window system.
- Clipboard transfer is application-owned RFB text, not a host clipboard call.
- The application provides optional board entropy through a callback.

The target must still provide a working FreeBASIC TCP runtime and a gfxlib screen mode that permits framebuffer access. Supported colour depths are 8, 15, 16, 24, and 32 bits. IPv6 availability, listening semantics, display backends, and thread affinity can differ among FreeBASIC targets, so they should be verified on the actual board or operating system.

## Failure diagnostics

Every lifecycle and transport call that can fail accepts an `errorText` string. Log that string through the application's centralized diagnostic system, then decide whether to retry `Accept`, recreate the listener, or stop the service.

Do not add per-pixel or per-packet printing to performance builds. Logging inside capture loops changes timing substantially and can overwhelm a serial console on an embedded target.

Useful state to record at connection boundaries includes:

- bind address and port;
- negotiated RFB version and security mode;
- current screen width, height, and depth;
- requested client pixel format;
- disconnect reason;
- `droppedEventCount`.

Passwords and authentication responses must not be logged.

## Release checklist

Before shipping a target build:

1. Build with warnings and runtime checks enabled during development.
2. Run `make test` on the host toolchain.
3. Run capture and connection tests on the target backend.
4. Exercise allocation failure or the largest supported resolution.
5. Test disconnect during handshake and during a large update.
6. Confirm public binding and authentication policy.
7. Confirm the entropy callback on boards that provide one.
8. Measure the intended resolution and frame-rate workload.
9. Verify that the application drains events without drops.
10. Close and reopen the service to check cleanup and reconnection.

<!-- end of FB-VNC-SRV-LIB/doc/testing-and-portability.md -->
