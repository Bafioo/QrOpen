#include "platform.h"
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <bcrypt.h>
#include <iphlpapi.h>
#include <fcntl.h>
#include <io.h>
#include <wchar.h>
static wchar_t *wide(const char *s) {
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
    wchar_t *w = count ? calloc((size_t)count, sizeof(*w)) : NULL;
    if (w) MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, count);
    return w;
}
#else
#include <unistd.h>
#include <fcntl.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#endif

int random_hex(char *out, size_t bytes) {
    unsigned char data[32];
    if (bytes > sizeof(data)) return 0;
#ifdef _WIN32
    if (BCryptGenRandom(NULL, data, (ULONG)bytes, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) return 0;
#else
    FILE *rng = fopen("/dev/urandom", "rb");
    if (!rng) return 0;
    size_t n = fread(data, 1, bytes, rng);
    fclose(rng);
    if (n != bytes) return 0;
#endif
    const char digits[] = "0123456789abcdef";
    for (size_t i = 0; i < bytes; ++i) {
        out[2*i] = digits[data[i] >> 4];
        out[2*i+1] = digits[data[i] & 15];
    }
    out[2*bytes] = 0;
    return 1;
}

FILE *open_shared(const char *path, int64_t *size) {
#ifdef _WIN32
    wchar_t *w = wide(path);
    if (!w) return NULL;
    HANDLE h = CreateFileW(w, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING,
                           FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    free(w);
    BY_HANDLE_FILE_INFORMATION info;
    if (h == INVALID_HANDLE_VALUE) return NULL;
    if (GetFileType(h) != FILE_TYPE_DISK || !GetFileInformationByHandle(h,&info) ||
        (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) {
        CloseHandle(h); return NULL;
    }
    *size = ((int64_t)info.nFileSizeHigh << 32) | info.nFileSizeLow;
    int fd = _open_osfhandle((intptr_t)h, _O_BINARY | _O_RDONLY);
    if (fd < 0) { CloseHandle(h); return NULL; }
    FILE *f = _fdopen(fd, "rb");
    if (!f) _close(fd);
#else
    int fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return NULL;
    struct stat st;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode)) { close(fd); return NULL; }
    *size = st.st_size;
    FILE *f = fdopen(fd, "rb");
    if (!f) close(fd);
#endif
    return f;
}

int read_at(FILE *file, int64_t offset, void *buffer, size_t length) {
#ifdef _WIN32
    /* Caller serializes the seek and read across concurrent downloads. */
    if (_fseeki64(file, offset, SEEK_SET)) return -1;
    return (int)fread(buffer, 1, length, file);
#else
    return (int)pread(fileno(file), buffer, length, offset);
#endif
}

FILE *new_partial(const char *path) {
#ifdef _WIN32
    wchar_t *w = wide(path);
    if (!w) return NULL;
    HANDLE h = CreateFileW(w, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    free(w);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    int fd = _open_osfhandle((intptr_t)h, _O_BINARY | _O_WRONLY);
    if (fd < 0) { CloseHandle(h); remove_partial(path); return NULL; }
    FILE *f = _fdopen(fd, "wb");
    if (!f) { _close(fd); remove_partial(path); }
#else
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0) return NULL;
    FILE *f = fdopen(fd, "wb");
    if (!f) { close(fd); unlink(path); }
#endif
    return f;
}

int publish(const char *from, const char *to) {
#ifdef _WIN32
    wchar_t *a = wide(from), *b = wide(to);
    int ok = a && b && MoveFileW(a,b);
    DWORD error = GetLastError();
    free(a); free(b);
    if (ok) return 1;
    return (error == ERROR_ALREADY_EXISTS || error == ERROR_FILE_EXISTS) ? 0 : -1;
#else
    if (link(from,to) == 0) return 1;
    return errno == EEXIST ? 0 : -1;
#endif
}

void remove_partial(const char *path) {
#ifdef _WIN32
    wchar_t *w = wide(path);
    if (w) { DeleteFileW(w); free(w); }
#else
    unlink(path);
#endif
}

static void add_address(Tcl_Obj *list, struct sockaddr *addr) {
    if (!addr || addr->sa_family != AF_INET) return;
    struct in_addr ip = ((struct sockaddr_in*)addr)->sin_addr;
    unsigned long n = ntohl(ip.s_addr);
    if (!(n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8)) return;
    char text[INET_ADDRSTRLEN];
    if (inet_ntop(AF_INET, &ip, text, sizeof(text)))
        Tcl_ListObjAppendElement(NULL, list, Tcl_NewStringObj(text,-1));
}
Tcl_Obj *interfaces(void) {
    Tcl_Obj *list = Tcl_NewListObj(0,NULL);
#ifdef _WIN32
    ULONG size = 0;
    if (GetAdaptersAddresses(AF_INET,0,NULL,NULL,&size) != ERROR_BUFFER_OVERFLOW) return list;
    IP_ADAPTER_ADDRESSES *all = malloc(size);
    if (all && GetAdaptersAddresses(AF_INET,0,NULL,all,&size) == NO_ERROR)
        for (IP_ADAPTER_ADDRESSES *a=all; a; a=a->Next)
            if (a->OperStatus == IfOperStatusUp)
                for (IP_ADAPTER_UNICAST_ADDRESS *u=a->FirstUnicastAddress; u; u=u->Next)
                    add_address(list, u->Address.lpSockaddr);
    free(all);
#else
    struct ifaddrs *all;
    if (!getifaddrs(&all)) {
        for (struct ifaddrs *a=all; a; a=a->ifa_next)
            if (a->ifa_flags & IFF_UP) add_address(list,a->ifa_addr);
        freeifaddrs(all);
    }
#endif
    return list;
}
