// Behaves like cloudflared as far as the app can see, and opens nothing. It writes down how it was started.
#include <stdio.h>
#include <windows.h>
static void say(const char *s) { fprintf(stderr, "2026-12-31T10:00:00Z %s\n", s); fflush(stderr); }
int main(int n, char **a) {
    FILE *f = fopen("standin.txt", "a");
    if (f) { fprintf(f, "%lu", GetCurrentProcessId()); for (int i = 1; i < n; i++) fprintf(f, " %s", a[i]); fprintf(f, "\n"); fclose(f); }
    say("INF Requesting new quick Tunnel on trycloudflare.com...");
    Sleep(1000);
    say("INF |  https://stand-in-number-1.trycloudflare.com   |");
    Sleep(500);
    say("INF Registered tunnel connection connIndex=0 connection=x event=0 ip=198.41.200.1 location=jnb01 protocol=quic");
    Sleep(300000);
    return 0;
}
