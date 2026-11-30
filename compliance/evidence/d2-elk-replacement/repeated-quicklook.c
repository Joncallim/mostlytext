#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "D2NativeQuickLook.h"

static int render_and_match(char *source, size_t input_size, const char *reference, int reference_size) {
    char *output = NULL;
    int size = 0;
    int status = MostlyTextD2Render(source, (int)input_size, &output, &size);
    int equal = status == 0 && output && size == reference_size && memcmp(output, reference, (size_t)size) == 0;
    free(output);
    return equal;
}

int main(void) {
    char input[65536];
    size_t count = fread(input, 1, sizeof input, stdin);
    if (!count || count == sizeof input || ferror(stdin)) return 100;

    char *reference = NULL;
    int size = 0;
    if (MostlyTextD2Render(input, (int)count, &reference, &size) != 0 || !reference || size <= 0) return 101;
    char malformed[] = "vars: { d2-config: { layout-engine: elk } }\ninvalid: {\n  unterminated\n";
    for (int iteration = 0; iteration < 3; ++iteration) {
        char *error_output = NULL;
        int error_size = 123;
        int status = MostlyTextD2Render(malformed, sizeof(malformed) - 1, &error_output, &error_size);
        if (status != 5 || error_output || error_size) return 110 + iteration;
        if (!render_and_match(input, count, reference, size)) return 120 + iteration;
    }
    size_t written = fwrite(reference, 1, (size_t)size, stdout);
    free(reference);
    return written == (size_t)size ? 0 : 103;
}
