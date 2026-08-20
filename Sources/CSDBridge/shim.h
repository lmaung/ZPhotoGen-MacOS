// Bridges stable-diffusion.cpp's C API into Swift.
//
// The include is relative to this file rather than supplied through a header
// search path: SwiftPM invokes the compiler with a working directory above the
// package root, so a relative -I would not resolve.
#include "../../vendor/stable-diffusion.cpp/include/stable-diffusion.h"
