/* Local CI fixture. Deliberately never makes a network connection. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

int main(int argc, char **argv) {
    if (argc < 4 || strcmp(argv[1], "tunnel")) return 2;
    int arg = 2;
    const char *protocol = "auto";
    if (arg < argc && !strcmp(argv[arg], "--no-autoupdate")) arg++;
    if (arg + 1 < argc && !strcmp(argv[arg], "--protocol")) {
        protocol = argv[arg + 1];
        arg += 2;
    }
    if (argc != arg + 2 || strcmp(argv[arg], "--url") ||
        strncmp(argv[arg + 1], "http://127.0.0.1:", sizeof("http://127.0.0.1:") - 1)) {
        fputs("Unexpected fixture arguments\n", stderr);
        return 2;
    }
    const char *scenario = getenv("QROPEN_FIXTURE_FAILURE");
    if (scenario && !strcmp(scenario, "quic") && strcmp(protocol, "http2")) {
        fputs("ERR Failed to dial a quic connection: timeout: no recent network activity\n", stderr);
        return 1;
    }
    if (scenario && !strcmp(scenario, "dns")) {
        fputs("failed to request quick Tunnel: lookup api.trycloudflare.com: no such host\n", stderr);
        return 1;
    }
    const char *delay = getenv("QROPEN_FIXTURE_DELAY_MS");
    if (delay) Sleep((DWORD)strtoul(delay, NULL, 10));
    puts("Your quick Tunnel has been created! Visit it at https://qr-fixture-not-a-public-tunnel.trycloudflare.com");
    puts("Registered tunnel connection");
    fflush(stdout);
    Sleep(20000);
    return 0;
}
