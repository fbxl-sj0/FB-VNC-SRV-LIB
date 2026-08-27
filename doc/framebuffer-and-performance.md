# Framebuffer and performance

The server captures the current selected gfxlib work page only when a connected viewer has a pending framebuffer request. It does not continuously poll or copy the screen while the viewer is idle.

## Selecting the presented page

gfxlib can have separate visible and work pages. `ScreenSet workPage, visiblePage` selects them, and `ScreenPtr` addresses the current work page. The application should finish drawing that page before calling `FbVncServerPresent` or `FbVncServerUpdate`.

The default gfxlib2 demo uses one CPU page. A typical loop is:

```freebasic
/' Prevent the local display from observing a partial CPU frame. '/
screenlock
line ( 0, 0 )-( 799, 599 ), rgb( 0, 0, 0 ), bf
draw string ( 20, 20 ), "Portable VNC screen"
screenunlock

/' Capture the selected work page if the viewer requested it. '/
if( FbVncServerUpdate( server, errorText ) = 0 ) then exit do
```

An application may instead use separate work and visible pages. Draw the complete work page, call the server while that page is still selected, then apply the application's normal page-presentation policy. The library does not impose a page count.

The library uses `ScreenInfo`, `ScreenPtr`, and `ScreenLock` so the framebuffer pointer and pitch remain valid during capture. Application drawing and VNC capture must not race on different threads. The application must not leave SCREEN locked when it calls the server because capture acquires the same lock.

## Source screen formats

The capture path accepts gfxlib screens with 8, 15, 16, 24, or 32 bits per pixel.

| SCREEN depth | Capture behavior |
| --- | --- |
| 8-bit | Resolves palette indices to red, green, and blue components |
| 15-bit | Expands 5:5:5 colour to 8-bit components |
| 16-bit | Expands 5:6:5 colour to 8-bit components |
| 24-bit | Reads three-byte colour values using the gfxlib layout |
| 32-bit | Uses a direct row copy when layout and requested wire format match |

The internal canonical pixel is `&h00RRGGBB`. The negotiated client format is applied while constructing Raw wire data, so viewers may request supported 8-bit, 16-bit, or 32-bit true-colour layouts with either byte order.

## Resize handling

Every capture checks the current `SCREEN` dimensions. If they change, the library reallocates its framebuffer state and sends a DesktopSize pseudo-rectangle before normal pixel updates. The viewer must have advertised DesktopSize support. Without it, the connection is ended because continuing with stale dimensions would corrupt the RFB stream or the viewer's framebuffer.

A resizable gfxlib SCREEN updates its logical pages before it posts `EVENT_WINDOW_RESIZE`. Applications should not call `ScreenRes` again merely to mirror that event. Doing so is redundant and was observed to stall gfxlib2 presentation during capture. Let the next server update observe the new `ScreenInfo` dimensions.

Dimensions are limited to 16,384 pixels per axis, and framebuffer allocations are limited to 512 MiB. These checks prevent integer overflow and unreasonable allocations before buffer construction.

## Incremental change detection

With `options.detectChanges = -1`, the library retains the previously acknowledged 32-bit capture. For an incremental request it compares the requested area and computes one bounding rectangle around all changed pixels.

- No changed pixels produces a legal empty framebuffer update.
- One localized change produces one small Raw rectangle.
- Several separated changes produce the single bounding rectangle containing them.
- A non-incremental request always sends the requested area.

This approach is intentionally simple. It avoids platform-specific dirty-region hooks and has predictable storage, while saving substantial bandwidth for ordinary GUI workloads. Sparse changes at opposite corners can make the bounding rectangle nearly as large as the screen.

If the comparison framebuffer cannot be allocated, the server remains usable and sends full requested rectangles. Set `options.detectChanges = 0` when RAM is tighter than the link or when nearly every frame changes completely.

## Frame-rate limiting

`options.maximumFramesPerSecond` defaults to 60. A pending request is retained until the interval permits a response, so throttling does not lose the viewer's request. Valid values are zero through 1000; zero disables library-side throttling.

The cap limits capture and conversion work, not the application's own drawing. Useful starting points are:

- 10 to 20 FPS for status panels and configuration screens;
- 30 FPS for interactive controls;
- 60 FPS for a fluid local display when the board and network can sustain it;
- zero only when another scheduler already imposes a reliable limit.

## Memory planning

One canonical framebuffer requires `width * height * 4` bytes. Change detection adds a second buffer of the same size. A full 32-bit Raw update may temporarily require another similarly sized send buffer, in addition to gfxlib's own screen pages and small protocol buffers.

| Resolution | One 32-bit buffer | Three-buffer upper estimate |
| --- | ---: | ---: |
| 320 x 240 | 0.29 MiB | 0.88 MiB |
| 800 x 480 | 1.46 MiB | 4.39 MiB |
| 1280 x 720 | 3.52 MiB | 10.55 MiB |
| 1920 x 1080 | 7.91 MiB | 23.73 MiB |

The three-buffer column covers current capture, previous capture, and a full-size wire buffer. It does not include gfxlib pages, allocator overhead, the executable, or application storage. A two-page 32-bit gfxlib display adds approximately two more framebuffer-sized allocations.

For a memory-constrained device, reduce resolution first, disable change detection if necessary, use fewer gfxlib pages, and avoid unnecessarily large clipboard payloads.

## Measured profiling behavior

Run the default backend:

```text
make profile
```

Compare both maintained backends with:

```text
make profile-compare
```

The profile target measures 1280 by 720 capture and runs localhost full-update and one-pixel-change sessions. It reports timing and transferred byte counts instead of applying a machine-specific pass threshold.

In two 2026-08-27 runs on the development machine, gfxlib2 captured the workload in 0.657 to 0.759 ms per frame while gfxlib3 required 1.637 to 1.736 ms. gfxlib2 also delivered 231 to 237 full Raw frames/s versus 178 to 183 for gfxlib3. In the included 120-frame incremental workload, one-pixel changes transferred about 3.52 MiB instead of 421.88 MiB for full frames. Those figures are examples, not target guarantees. The complete system and viewer measurements are preserved in [the paired performance record](../../doc/performance-findings-2026-08-27.md).

Function profiling identifies SCREEN capture and conversion as the main CPU cost. The server has no internal mutex contention because it uses the serial caller-owned model.

## Tuning by workload

For mostly static GUIs, keep change detection enabled and choose a moderate frame cap. This minimizes both network traffic and unnecessary capture work.

For full-screen animation or video, compare change detection on and off. Comparison still scans the requested area, and a changing image often produces a full bounding rectangle anyway. Raw RFB also consumes substantial bandwidth because the portable library intentionally does not include compression codecs.

For a fast local link, 32-bit true-colour Raw normally minimizes conversion overhead. For a constrained link, resolution and frame rate are the most effective portable controls because the server currently sends Raw rectangles only.

<!-- end of FB-VNC-SRV-LIB/doc/framebuffer-and-performance.md -->
