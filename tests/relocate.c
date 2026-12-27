/* Reads "address bytes(64 hex)" from stdin; writes the length and the far copy (near, with an argument), to compare them with capstone. */
#include <stdio.h>
#include <string.h>
#include "relocate.h"
int main(int argc, char **argv) {
    int near = argc > 1; (void)argv;
    unsigned long long a; char h[80];
    while (scanf("%llx %79s", &a, h) == 2) {
        uint8_t c[32], o[112] = {0};
        for (int i = 0; i < 32; i++) { unsigned b; sscanf(h + 2 * i, "%2x", &b); c[i] = (uint8_t)b; }
        int n = near ? steal(c, a, 0xadce800, o, 32) : steal_far(c, a, o, sizeof o);
        printf("%llx %d ", a, n); for (int i = 0; i < n; i++) printf("%02x", o[i]); puts(n ? "" : "-");
    }
}
