@import D2NativeQuickLook;

// The worker resolves only this entry point. Keep allocation and status
// ownership identical to the pinned cgo header.
__attribute__((visibility("default")))
int MostlyTextQuickLookRenderD2(char *input, int length, char **output, int *outputLength) {
    return MostlyTextD2Render(input, length, output, outputLength);
}
