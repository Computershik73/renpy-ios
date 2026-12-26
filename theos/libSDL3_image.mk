# SDL3_image 3.4.0 with libpng, libjpeg-turbo, libwebp and libavif, as
# renpy-build configures it (no stb back end). It goes by what a file holds,
# not by its name: games ship AVIF and WebP pictures named .png.

LIBRARY_NAME += libSDL3_image
libSDL3_image_LINKAGE_TYPE = static
libSDL3_image_INSTALL = 0
libSDL3_image_USE_MODULES = 0
libSDL3_image_CFLAGS = $(SLICE_CFLAGS) -O2 -I$(SRC_sdl3_image)/include -I$(SRC_sdl3_image)/src -I$(SRC_sdl3)/include -I$(SRC_libpng) -Ibuild/gen/libpng -I$(SRC_zlib) -Iconfig/libjpeg -I$(SRC_libjpeg) -I$(SRC_libwebp)/src -I$(SRC_libavif)/include -DBUILD_SDL -DSDL_BUILD_MAJOR_VERSION=3 -DSDL_BUILD_MINOR_VERSION=4 -DSDL_BUILD_MICRO_VERSION=0 -DLOAD_ANI -DLOAD_AVIF -DLOAD_BMP -DLOAD_GIF -DLOAD_JPG -DLOAD_LBM -DLOAD_PCX -DLOAD_PNG -DLOAD_PNM -DLOAD_QOI -DLOAD_SVG -DLOAD_TGA -DLOAD_WEBP -DLOAD_XCF -DLOAD_XPM -DLOAD_XV -DSDL_IMAGE_LIBPNG -DSAVE_PNG=1 -DSAVE_JPG=1 -DSAVE_WEBP=0 -DSAVE_GIF=0 -DSAVE_AVIF=0 -DSAVE_ANI=0 -DSDL_IMAGE_USE_COMMON_BACKEND
libSDL3_image_FILES =
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_ani.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_anim_decoder.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_anim_encoder.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_avif.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_bmp.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_gif.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_gpu.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_jpg.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_jxl.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_lbm.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_libpng.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_pcx.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_png.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_pnm.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_qoi.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_stb.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_svg.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_tga.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_tif.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_webp.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_xcf.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_xpm.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/IMG_xv.c
libSDL3_image_FILES += $(SRC_sdl3_image)/src/xmlman.c
