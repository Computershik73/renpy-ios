# libavif 1.3.0: AVIF pictures, decoded by dav1d (build/<slice>/lib, made by
# tools/dav1d-build.sh). No encoder, and of libyuv only what libavif
# brings itself for scaling: the conversion to RGB is libavif's own.

LIBRARY_NAME += libavif
libavif_LINKAGE_TYPE = static
libavif_INSTALL = 0
libavif_USE_MODULES = 0
libavif_CFLAGS = $(SLICE_CFLAGS) -O2 -I$(SRC_libavif)/include -I$(SRC_libavif)/src -I$(SRC_libavif)/third_party/libyuv/include -Ibuild/$(THEOS_CURRENT_ARCH)/include -DAVIF_CODEC_DAV1D
libavif_FILES =
libavif_FILES += $(SRC_libavif)/src/alpha.c
libavif_FILES += $(SRC_libavif)/src/avif.c
libavif_FILES += $(SRC_libavif)/src/codec_dav1d.c
libavif_FILES += $(SRC_libavif)/src/colr.c
libavif_FILES += $(SRC_libavif)/src/colrconvert.c
libavif_FILES += $(SRC_libavif)/src/diag.c
libavif_FILES += $(SRC_libavif)/src/exif.c
libavif_FILES += $(SRC_libavif)/src/gainmap.c
libavif_FILES += $(SRC_libavif)/src/io.c
libavif_FILES += $(SRC_libavif)/src/mem.c
libavif_FILES += $(SRC_libavif)/src/obu.c
libavif_FILES += $(SRC_libavif)/src/properties.c
libavif_FILES += $(SRC_libavif)/src/rawdata.c
libavif_FILES += $(SRC_libavif)/src/read.c
libavif_FILES += $(SRC_libavif)/src/reformat.c
libavif_FILES += $(SRC_libavif)/src/reformat_libsharpyuv.c
libavif_FILES += $(SRC_libavif)/src/reformat_libyuv.c
libavif_FILES += $(SRC_libavif)/src/scale.c
libavif_FILES += $(SRC_libavif)/src/stream.c
libavif_FILES += $(SRC_libavif)/src/utils.c
libavif_FILES += $(SRC_libavif)/src/write.c
libavif_FILES += $(SRC_libavif)/third_party/libyuv/source/planar_functions.c
libavif_FILES += $(SRC_libavif)/third_party/libyuv/source/row_common.c
libavif_FILES += $(SRC_libavif)/third_party/libyuv/source/scale.c
libavif_FILES += $(SRC_libavif)/third_party/libyuv/source/scale_any.c
libavif_FILES += $(SRC_libavif)/third_party/libyuv/source/scale_common.c
