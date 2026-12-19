# HarfBuzz 8.0.1, the amalgamated harfbuzz.cc, with FreeType, as
# renpy-build builds it: no libstdc++ (no exceptions, no RTTI), so it needs
# nothing from the system's C++ library but operator new and delete.

LIBRARY_NAME += libharfbuzz
libharfbuzz_LINKAGE_TYPE = static
libharfbuzz_INSTALL = 0
libharfbuzz_USE_MODULES = 0
libharfbuzz_CFLAGS = $(SLICE_CFLAGS) -O2 -std=c++11 -fno-exceptions -fno-rtti -fno-threadsafe-statics -DHAVE_FREETYPE -DHAVE_PTHREAD '-DFT_CONFIG_MODULES_H=<ftmodule-renpy.h>' -Iconfig/freetype -I$(SRC_freetype)/include -I$(SRC_harfbuzz)/src -stdlib=libc++
libharfbuzz_FILES =
libharfbuzz_FILES += $(SRC_harfbuzz)/src/harfbuzz.cc
