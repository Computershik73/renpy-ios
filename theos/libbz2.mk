
LIBRARY_NAME += libbz2
libbz2_LINKAGE_TYPE = static
libbz2_INSTALL = 0
libbz2_USE_MODULES = 0
libbz2_CFLAGS = $(SLICE_CFLAGS) -O2 -D_FILE_OFFSET_BITS=64 -Wno-unused-result
libbz2_FILES =
libbz2_FILES += $(SRC_bzip2)/blocksort.c
libbz2_FILES += $(SRC_bzip2)/huffman.c
libbz2_FILES += $(SRC_bzip2)/crctable.c
libbz2_FILES += $(SRC_bzip2)/randtable.c
libbz2_FILES += $(SRC_bzip2)/compress.c
libbz2_FILES += $(SRC_bzip2)/decompress.c
libbz2_FILES += $(SRC_bzip2)/bzlib.c
