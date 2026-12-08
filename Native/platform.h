#ifndef QROPEN_PLATFORM_H
#define QROPEN_PLATFORM_H
#include <stdio.h>
#include <stddef.h>
#include <stdint.h>
#include <tcl.h>
int random_hex(char *out, size_t bytes);
FILE *open_shared(const char *path, int64_t *size);
FILE *new_partial(const char *path);
int publish(const char *from, const char *to); /* 1 success, 0 exists, -1 error */
void remove_partial(const char *path);
int read_at(FILE *file, int64_t offset, void *buffer, size_t length);
Tcl_Obj *interfaces(void);
#endif
