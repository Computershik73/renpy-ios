# What Theos's build of the app needs made first, by tools/build.sh after
# tools/sources.py:
#
#   - headers the libraries include from build/gen: libpng's configuration,
#     FriBidi's, HarfBuzz's and SQLite's headers where Ren'Py and Python
#     look for them;
#   - CPython's configure for each slice (pyconfig.h), and what the host
#     Python generates for it once (build/python/gen);
#   - OpenSSL, libffi, xz, dav1d and FFmpeg, by their own build systems, for each
#     slice, into build/<slice>/lib and build/<slice>/include;
#   - Cython's C for Ren'Py's modules;
#   - the bundle but its executable (build/stage: Python's library and
#     Ren'Py as bytecode, renpy/common, the launcher, the games, Info.plist,
#     the debs' control files);
#   - the icons and launch images, from art/icon-master.png (build/art).
#
# A plain GNU make file, run from the project's root with the variables
# tools/env.sh exports and the sources' paths (build/theos/sources.mk).

include build/theos/sources.mk

SLICES := armv7 arm64
HOSTPY := $(RENPY_IOS_HOSTPY)

.PHONY: all headers python-config native cython stage art
all: headers python-config native cython stage art

# ---------------------------------------------------------------------------
# Headers.

headers: build/gen/libpng/pnglibconf.h build/gen/include/fribidi/fribidi.h \
         build/gen/include/harfbuzz/hb.h build/gen/include/sqlite3.h

build/gen/libpng/pnglibconf.h: $(SRC_libpng)/scripts/pnglibconf.h.prebuilt
	mkdir -p $(@D) && cp $< $@

# FriBidi's headers as <fribidi/fribidi.h>, HarfBuzz's as <harfbuzz/hb.h>,
# for Ren'Py; SQLite's where Python's _sqlite looks for it.
build/gen/include/fribidi/fribidi.h: config/fribidi/fribidi-config.h $(SRC_fribidi)/lib/fribidi.h
	mkdir -p $(@D) && cp $(SRC_fribidi)/lib/*.h config/fribidi/fribidi-config.h $(@D)/

build/gen/include/harfbuzz/hb.h: $(SRC_harfbuzz)/src/hb.h
	mkdir -p $(@D) && cp $(SRC_harfbuzz)/src/hb*.h $(@D)/

build/gen/include/sqlite3.h: $(SRC_sqlite)/sqlite3.h
	mkdir -p $(@D) && cp $(SRC_sqlite)/sqlite3.h $(SRC_sqlite)/sqlite3ext.h $(@D)/

# ---------------------------------------------------------------------------
# CPython's configure: armv7's run also writes what the host Python
# generates (build/python/gen), the same for every slice.

python-config: build/python/armv7/pyconfig.h build/python/arm64/pyconfig.h

PYTHON_CONFIG_INPUTS := tools/python-configure.sh tools/python-Setup.local $(SRC_python)/configure

build/python/armv7/pyconfig.h: $(PYTHON_CONFIG_INPUTS)
	bash tools/python-configure.sh $(SRC_python) armv7 build/python/armv7 build/python/gen

build/python/arm64/pyconfig.h: $(PYTHON_CONFIG_INPUTS)
	bash tools/python-configure.sh $(SRC_python) arm64 build/python/arm64

# ---------------------------------------------------------------------------
# OpenSSL, libffi, xz, dav1d and FFmpeg, by their own build systems.
#
# libffi's closures (trampoline tables, as iOS allows no writable code) are
# laid out by PAGE_MAX_SIZE and PAGE_MAX_SHIFT, which the SDKs before iOS 8
# lack: 16 KB, the largest page of an ARM iOS device.

FFMPEG_LIBS := libavformat.a libavcodec.a libswresample.a libswscale.a libavutil.a
native: $(foreach s,$(SLICES),build/$(s)/lib/libssl.a build/$(s)/lib/libffi.a build/$(s)/lib/liblzma.a build/$(s)/lib/libdav1d.a \
                              $(addprefix build/$(s)/lib/,$(FFMPEG_LIBS)))

build/%/lib/libssl.a: tools/openssl-build.sh
	bash tools/openssl-build.sh $(SRC_openssl) $* build/$*

build/%/lib/libffi.a: tools/autotools-build.sh
	bash tools/autotools-build.sh libffi $(SRC_libffi) $* build/$* \
		--enable-portable-binary --disable-docs --disable-multi-os-directory \
		"CPPFLAGS=-DPAGE_MAX_SIZE=16384 -DPAGE_MAX_SHIFT=14"

build/%/lib/liblzma.a: tools/autotools-build.sh
	bash tools/autotools-build.sh xz $(SRC_xz) $* build/$* \
		--disable-xz --disable-xzdec --disable-lzmadec --disable-lzmainfo \
		--disable-scripts --disable-doc --disable-nls

build/%/lib/libdav1d.a: tools/dav1d-build.sh
	bash tools/dav1d-build.sh $(SRC_dav1d) $* build/$*

# FFmpeg 4.3.1, the version and codecs renpy-build uses: its configure picks
# the sources from the codec list.
build/%/lib/libavformat.a: tools/ffmpeg-build.sh $(wildcard patches/ffmpeg/*.patch)
	bash tools/ffmpeg-build.sh $(SRC_ffmpeg) $* build/$*

# The other four come out of the same make as libavformat.
define ffmpeg_others
$(addprefix build/$(1)/lib/,$(filter-out libavformat.a,$(FFMPEG_LIBS))): build/$(1)/lib/libavformat.a
endef
$(foreach s,$(SLICES),$(eval $(call ffmpeg_others,$(s))))

# ---------------------------------------------------------------------------
# Cython: the C of Ren'Py's modules (engine/renpy/tmp/gen), which Cython
# itself keeps up to date.

cython:
	cd engine/renpy && $(HOSTPY) setup.py generate > $(CURDIR)/build/cython.log 2>&1 || \
		{ tail -20 $(CURDIR)/build/cython.log; exit 1; }

# ---------------------------------------------------------------------------
# The bundle but its executable. tools/stage.py counts the build (the app's
# version), so it runs only when something it stages changed.

STAGE_INPUTS := tools/stage.py app/Info.plist $(wildcard app/shell/*.py) \
	$(shell find app/launcher engine/renpy/renpy -type f -not -name '*.pyc' -not -name '*.rpyc' \
		-not -name '*.rpymc' -not -path '*/__pycache__/*' -not -path '*/tmp/*') \
	engine/renpy/renpy.py

stage: build/stage/RenPy.app/renpy.pyc

build/stage/RenPy.app/renpy.pyc: $(STAGE_INPUTS)
	$(HOSTPY) tools/stage.py $(SRC_python) $(SRC_six) $(SRC_certifi)

# ---------------------------------------------------------------------------
# The icons and launch images.

art: build/art/icons/Icon.png

build/art/icons/Icon.png: tools/art.py art/icon-master.png
	$(HOSTPY) tools/art.py art/icon-master.png build/art
