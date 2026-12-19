# libpng 1.6 with its NEON filters.

LIBRARY_NAME += libpng16
libpng16_LINKAGE_TYPE = static
libpng16_INSTALL = 0
libpng16_USE_MODULES = 0
libpng16_CFLAGS = $(SLICE_CFLAGS) -O2 -Ibuild/gen/libpng -I$(SRC_zlib) -DPNG_ARM_NEON_OPT=2
libpng16_FILES =
libpng16_FILES += $(SRC_libpng)/png.c
libpng16_FILES += $(SRC_libpng)/pngerror.c
libpng16_FILES += $(SRC_libpng)/pngget.c
libpng16_FILES += $(SRC_libpng)/pngmem.c
libpng16_FILES += $(SRC_libpng)/pngpread.c
libpng16_FILES += $(SRC_libpng)/pngread.c
libpng16_FILES += $(SRC_libpng)/pngrio.c
libpng16_FILES += $(SRC_libpng)/pngrtran.c
libpng16_FILES += $(SRC_libpng)/pngrutil.c
libpng16_FILES += $(SRC_libpng)/pngset.c
libpng16_FILES += $(SRC_libpng)/pngtrans.c
libpng16_FILES += $(SRC_libpng)/pngwio.c
libpng16_FILES += $(SRC_libpng)/pngwrite.c
libpng16_FILES += $(SRC_libpng)/pngwtran.c
libpng16_FILES += $(SRC_libpng)/pngwutil.c
libpng16_FILES += $(SRC_libpng)/arm/arm_init.c
libpng16_FILES += $(SRC_libpng)/arm/filter_neon_intrinsics.c
libpng16_FILES += $(SRC_libpng)/arm/palette_neon_intrinsics.c
