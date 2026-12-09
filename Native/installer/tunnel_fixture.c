/* Local CI fixture. Deliberately never makes a network connection. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

int main(int argc, char **argv) {
    int flag = argc == 5 && !strcmp(argv[2], "--no-autoupdate") ? 1 : 0;
    if (argc != 4 + flag || strcmp(argv[1], "tunnel") || strcmp(argv[2 + flag], "--url") ||
        strncmp(argv[3 + flag], "http://127.0.0.1:", sizeof("http://127.0.0.1:") - 1)) {
        fputs("Unexpected fixture arguments\n", stderr);
        return 2;
    }
    const char *delay = getenv("QROPEN_FIXTURE_DELAY_MS");
    if (delay) Sleep((DWORD)strtoul(delay, NULL, 10));
    puts("Your quick Tunnel has been created! Visit it at https://qr-fixture-not-a-public-tunnel.trycloudflare.com");
    puts("Registered tunnel connection");
    fflush(stdout);
    Sleep(20000);
    return 0;
}
