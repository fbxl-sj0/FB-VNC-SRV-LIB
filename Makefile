# FreeBASIC VNC Screen Server Library
# -----------------------------------
#
# File: Makefile
#
# Purpose:
#     Build the static library, example server, and portable tests.
#
# Responsibilities:
#     - build the library and double-buffered demonstration
#     - run correctness tests and repeatable performance workloads
#
# This file intentionally does not invoke platform SDKs or external libraries.

FBC ?= fbc
FBCFLAGS ?= -O 2 -exx -w all -i src
THREADFLAGS ?= -mt

GFX3FLAGS ?= -gfx3

LIBRARY_SOURCES = src/network.bas src/capture.bas src/des.bas src/server.bas
LIBRARY_HEADERS = src/common.bi src/network.bi src/capture.bi src/des.bi src/server.bi src/fbvnc_server.bi

.PHONY: all library demo gfx3 test profile profile-compare clean

all: library demo

library: libfbvncsrv.a

libfbvncsrv.a: $(LIBRARY_SOURCES) $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) -lib $(LIBRARY_SOURCES) -x $@

demo: fbvnc-server-demo

fbvnc-server-demo: src/main.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) src/main.bas libfbvncsrv.a -x $@

gfx3: libfbvncsrv-gfx3.a fbvnc-server-demo-gfx3

libfbvncsrv-gfx3.a: $(LIBRARY_SOURCES) $(LIBRARY_HEADERS)
	$(FBC) $(GFX3FLAGS) $(FBCFLAGS) -lib $(LIBRARY_SOURCES) -x $@

fbvnc-server-demo-gfx3: src/main.bas libfbvncsrv-gfx3.a $(LIBRARY_HEADERS)
	$(FBC) $(GFX3FLAGS) $(FBCFLAGS) src/main.bas libfbvncsrv-gfx3.a -x $@

tests/test_pixel_format: tests/test_pixel_format.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) tests/test_pixel_format.bas libfbvncsrv.a -x $@

tests/test_capture: tests/test_capture.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) tests/test_capture.bas libfbvncsrv.a -x $@

tests/test_server_integration: tests/test_server_integration.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) $(THREADFLAGS) tests/test_server_integration.bas libfbvncsrv.a -x $@

tests/test_authentication: tests/test_authentication.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) $(THREADFLAGS) tests/test_authentication.bas libfbvncsrv.a -x $@

test: tests/test_pixel_format tests/test_capture tests/test_server_integration tests/test_authentication
	./tests/test_pixel_format
	./tests/test_capture
	./tests/test_server_integration
	./tests/test_authentication

tests/perf_capture: tests/perf_capture.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) tests/perf_capture.bas libfbvncsrv.a -x $@

tests/perf_server: tests/perf_server.bas libfbvncsrv.a $(LIBRARY_HEADERS)
	$(FBC) $(FBCFLAGS) $(THREADFLAGS) tests/perf_server.bas libfbvncsrv.a -x $@

tests/perf_capture-gfx3: tests/perf_capture.bas libfbvncsrv-gfx3.a $(LIBRARY_HEADERS)
	$(FBC) $(GFX3FLAGS) $(FBCFLAGS) tests/perf_capture.bas libfbvncsrv-gfx3.a -x $@

tests/perf_server-gfx3: tests/perf_server.bas libfbvncsrv-gfx3.a $(LIBRARY_HEADERS)
	$(FBC) $(GFX3FLAGS) $(FBCFLAGS) $(THREADFLAGS) tests/perf_server.bas libfbvncsrv-gfx3.a -x $@

profile: tests/perf_capture tests/perf_server
	./tests/perf_capture
	./tests/perf_server

profile-compare: tests/perf_capture tests/perf_server tests/perf_capture-gfx3 tests/perf_server-gfx3
	@echo "gfxlib2 capture and transport"
	./tests/perf_capture
	./tests/perf_server
	@echo "gfxlib3 capture and transport"
	./tests/perf_capture-gfx3
	./tests/perf_server-gfx3

clean:
	rm -f libfbvncsrv.a fbvnc-server-demo libfbvncsrv-gfx3.a fbvnc-server-demo-gfx3 tests/test_pixel_format tests/test_capture tests/test_server_integration tests/test_authentication tests/perf_capture tests/perf_server tests/perf_capture-gfx3 tests/perf_server-gfx3

# end of Makefile
