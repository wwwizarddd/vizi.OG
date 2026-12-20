#ifndef VIZIOG_BRIDGE_H
#define VIZIOG_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

// The request is borrowed for this call only. The JSON reply belongs to Rust.
// Copy the reply into Swift and free it exactly once with viziog_free.
char * _Nullable viziog_call(const uint8_t * _Nullable request, size_t length);
void viziog_free(char * _Nullable response);

#endif
