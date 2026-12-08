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
#include <dirent.h>
#include <unistd.h>
#include <fcntl.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#endif

static int entropy(unsigned char *data, size_t bytes) {
#ifdef _WIN32
    if (BCryptGenRandom(NULL, data, (ULONG)bytes, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) return 0;
#else
    FILE *rng = fopen("/dev/urandom", "rb");
    if (!rng) return 0;
    size_t n = fread(data, 1, bytes, rng);
    fclose(rng);
    if (n != bytes) return 0;
#endif
    return 1;
}

int random_token(char out[33]) {
    const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    unsigned char data[24];
    if (!entropy(data,sizeof(data))) return 0;
    for (size_t i=0, j=0; i<sizeof(data); i+=3) {
        unsigned n=((unsigned)data[i]<<16)|((unsigned)data[i+1]<<8)|data[i+2];
        out[j++]=digits[(n>>18)&63];
        out[j++]=digits[(n>>12)&63];
        out[j++]=digits[(n>>6)&63];
        out[j++]=digits[n&63];
    }
    out[32]=0;
    return 1;
}

int random_hex(char *out, size_t bytes) {
    unsigned char data[32];
    if (bytes > sizeof(data) || !entropy(data,bytes)) return 0;
    const char digits[] = "0123456789abcdef";
    for (size_t i = 0; i < bytes; ++i) {
        out[2*i] = digits[data[i] >> 4];
        out[2*i+1] = digits[data[i] & 15];
    }
    out[2*bytes] = 0;
    return 1;
}

int is_share_directory(const char *path) {
#ifdef _WIN32
    wchar_t *w = wide(path);
    if (!w) return 0;
    DWORD attrs = GetFileAttributesW(w);
    free(w);
    return attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY)
        && !(attrs & FILE_ATTRIBUTE_REPARSE_POINT);
#else
    struct stat st;
    return !lstat(path,&st) && S_ISDIR(st.st_mode);
#endif
}

int enumerate_shared(const char *directory, directory_file add, void *data) {
#ifdef _WIN32
    wchar_t *w = wide(directory);
    if (!w) return 0;
    size_t n = wcslen(w);
    wchar_t *pattern = realloc(w,(n+3)*sizeof(*w));
    if (!pattern) { free(w); return 0; }
    wcscpy(pattern+n,L"/*");
    WIN32_FIND_DATAW f;
    HANDLE search = FindFirstFileW(pattern,&f);
    free(pattern);
    if (search == INVALID_HANDLE_VALUE) return GetLastError() == ERROR_FILE_NOT_FOUND;
    int ok=1;
    do {
        if (f.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) continue;
        char name[1024];
        if (!WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,f.cFileName,-1,name,sizeof(name),NULL,NULL))
            continue;
        if (!add(name,((int64_t)f.nFileSizeHigh<<32)|f.nFileSizeLow,data)) { ok=0; break; }
    } while (FindNextFileW(search,&f));
    if (ok && GetLastError()!=ERROR_NO_MORE_FILES) ok=0;
    FindClose(search);
    return ok;
#else
    int fd = open(directory,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (fd < 0) return 0;
    DIR *dir=fdopendir(fd);
    if (!dir) { close(fd); return 0; }
    int ok=1;
    for (;;) {
        errno=0;
        struct dirent *entry=readdir(dir);
        if (!entry) { if (errno) ok=0; break; }
        struct stat st;
        if (!fstatat(fd,entry->d_name,&st,AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) &&
            !add(entry->d_name,st.st_size,data)) { ok=0; break; }
    }
    closedir(dir);
    return ok;
#endif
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
