# GNU FriBidi 1.0.7. The release carries its generated Unicode tables, so
# only the two configuration headers (config/fribidi) are written here.

LIBRARY_NAME += libfribidi
libfribidi_LINKAGE_TYPE = static
libfribidi_INSTALL = 0
libfribidi_USE_MODULES = 0
libfribidi_CFLAGS = $(SLICE_CFLAGS) -O2 -DHAVE_CONFIG_H -Iconfig/fribidi -I$(SRC_fribidi)/lib
libfribidi_FILES =
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-arabic.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-bidi-types.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-bidi.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-brackets.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets-cap-rtl.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets-cp1255.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets-cp1256.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets-iso8859-6.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets-iso8859-8.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets-utf8.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-char-sets.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-deprecated.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-joining-types.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-joining.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-mirroring.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-run.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi-shape.c
libfribidi_FILES += $(SRC_fribidi)/lib/fribidi.c
