/* SDL's iOS configuration (include/build_config/SDL_build_config_ios.h),
   less what iOS 5 does not have or Ren'Py does not use. Found before SDL's
   own SDL_build_config.h by the include path of theos/libSDL3.mk. */

#ifndef SDL_build_config_renpy_ios_h_
#define SDL_build_config_renpy_ios_h_

#include "SDL_build_config_ios.h"

/* GameController.framework arrived with iOS 7. */
#undef SDL_JOYSTICK_MFI
#define SDL_JOYSTICK_DUMMY 1

/* Ren'Py reads no sensors and opens no cameras. */
#undef SDL_SENSOR_COREMOTION
#define SDL_SENSOR_DUMMY 1
#undef SDL_CAMERA_DRIVER_COREMEDIA

/* API_AVAILABLE(ios(8.0), tvos(9.0)...) came with the iOS 11 SDK; SDL marks
   its code for newer systems with it. Here it is the availability attribute
   it stands for, so clang still knows which declarations need a runtime
   check on iOS 5. */
#ifndef API_AVAILABLE
#define SDL_RENPY_AV_ios(v) ios, introduced = v
#define SDL_RENPY_AV_tvos(v) tvos, introduced = v
#define SDL_RENPY_AV_macos(v) macos, introduced = v
#define SDL_RENPY_AV_watchos(v) watchos, introduced = v
#define SDL_RENPY_AV_visionos(v) ios, introduced = 999
#define SDL_RENPY_AV_visionOS(v) ios, introduced = 999
#define SDL_RENPY_AV1(a) __attribute__((availability(SDL_RENPY_AV_##a)))
#define SDL_RENPY_AV2(a, b) SDL_RENPY_AV1(a) SDL_RENPY_AV1(b)
#define SDL_RENPY_AV3(a, b, c) SDL_RENPY_AV1(a) SDL_RENPY_AV2(b, c)
#define SDL_RENPY_AV4(a, b, c, d) SDL_RENPY_AV1(a) SDL_RENPY_AV3(b, c, d)
#define SDL_RENPY_AVN(_1, _2, _3, _4, name, ...) name
#define API_AVAILABLE(...) \
    SDL_RENPY_AVN(__VA_ARGS__, SDL_RENPY_AV4, SDL_RENPY_AV3, SDL_RENPY_AV2, SDL_RENPY_AV1, _)(__VA_ARGS__)
#endif

#endif
