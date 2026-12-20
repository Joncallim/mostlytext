// Headless bridge control. Exit codes are the bridge's own rejection codes.
#include "D2NativeQuickLook.h"
#include <stdio.h>
#include <stdlib.h>
int main(void) {
    char input[65537], *svg = NULL;
    int len = 0;
    size_t n = fread(input, 1, sizeof(input), stdin);
    if (ferror(stdin)) return 10;
    int rc = MostlyTextD2Render(input, (int)n, &svg, &len);
    if (rc != 0) return rc;
    if (!svg || len <= 0 || len > 2097152) return 11;
    size_t written = fwrite(svg, 1, (size_t)len, stdout);
    free(svg);
    return written == (size_t)len ? 0 : 12;
}
