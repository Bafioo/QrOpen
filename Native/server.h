#ifndef QROPEN_SERVER_H
#define QROPEN_SERVER_H
#include "platform.h"
#define FILE_LIMIT 128
typedef struct { FILE *file; char *name; int64_t size; } SharedFile;
typedef struct {
    struct mg_context *http;
    char prefix[68];
    char *destination;
    SharedFile files[FILE_LIMIT];
    int count, port, received_count, shared;
    char last[320];
    int64_t accepted;
} Session;
int session_listen(Session *s, const char *address);
void session_change_folder(Session *s, char *folder);
void session_stop(Session *s);
#endif
