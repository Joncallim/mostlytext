#include <stdio.h>
#include <stdlib.h>
#include "D2NativeQuickLook.h"

int main(void) {
    char input[16384];
    size_t length = fread(input, 1, sizeof(input), stdin);
    if (length == sizeof(input) || ferror(stdin)) return 2;
    char *svg = NULL;
    int svgLength = 0;
    int status = MostlyTextD2Render(input, (int)length, &svg, &svgLength);
    if (status || !svg || svgLength <= 0) {
        fprintf(stderr, "render status=%d bytes=%d\n", status, svgLength);
        free(svg);
        return 3;
    }
    size_t written = fwrite(svg, 1, (size_t)svgLength, stdout);
    free(svg);
    return written == (size_t)svgLength ? 0 : 4;
}
