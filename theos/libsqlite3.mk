# What Python's ssl, hashlib, ctypes, sqlite3 and lzma modules are built on:
# OpenSSL, libffi and xz by their own build systems (steps, one per slice),
# SQLite from its amalgamation. The versions are renpy-build's; SQLite, which
# renpy-build leaves out, is 3.46.1.
#
# libffi's closures (trampoline tables, as iOS allows no writable code) are
# laid out by PAGE_MAX_SIZE and PAGE_MAX_SHIFT, which the SDKs before iOS 8
# lack: 16 KB, the
# largest page of an ARM iOS device.

LIBRARY_NAME += libsqlite3
libsqlite3_LINKAGE_TYPE = static
libsqlite3_INSTALL = 0
libsqlite3_USE_MODULES = 0
libsqlite3_CFLAGS = $(SLICE_CFLAGS) -O2 -DSQLITE_THREADSAFE=1 -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_ENABLE_FTS4 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_JSON1 -DSQLITE_ENABLE_RTREE -Wno-unused-function
libsqlite3_FILES =
libsqlite3_FILES += $(SRC_sqlite)/sqlite3.c
