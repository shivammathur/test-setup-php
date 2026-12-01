#define FOR_MSW
#define NGHTTP2_NO_SSIZE_T
#include <stdio.h>
#include <string.h>
#include <ffi.h>
#include <iconv.h>
#include <nghttp2/nghttp2.h>
#include <zstd.h>
#include <X11/xpm.h>
#include <windows.h>

static int twice(int input) { return input * 2; }

int main(void) {
    const char message[] = "Windows SDK round trip";
    char compressed[256], restored[256];
    size_t n = ZSTD_compress(compressed, sizeof(compressed), message, sizeof(message), 3);
    if (ZSTD_versionNumber() != 10600 || ZSTD_isError(n) ||
        ZSTD_decompress(restored, sizeof(restored), compressed, n) != sizeof(message) ||
        memcmp(restored, message, sizeof(message))) return 1;

    ffi_cif cif;
    ffi_type *types[] = { &ffi_type_sint };
    int argument = 21;
    void *args[] = { &argument };
    ffi_arg answer = 0;
    if (ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 1, &ffi_type_sint, types) != FFI_OK) return 2;
    ffi_call(&cif, FFI_FN(twice), &answer, args);
    if (answer != 42 || strcmp(FFI_VERSION_STRING, "3.8.2")) return 3;

    if (strcmp(nghttp2_version(0)->version_str, "1.71.0")) return 4;
    nghttp2_session *session = NULL;
    nghttp2_session_callbacks *cb = NULL;
    if (nghttp2_session_callbacks_new(&cb) || nghttp2_session_client_new(&session, cb, NULL) ||
        nghttp2_submit_settings(session, NGHTTP2_FLAG_NONE, NULL, 0)) return 5;
    nghttp2_session_del(session);
    nghttp2_session_callbacks_del(cb);

    char input[] = "A\xc3\xa9", output[12] = {0};
    char *in = input, *out = output;
    size_t left = 3, space = sizeof(output);
    iconv_t cd = iconv_open("UTF-16LE", "UTF-8");
    if (cd == (iconv_t)-1 || iconv(cd,&in,&left,&out,&space) == (size_t)-1 ||
        left || out-output != 4 || memcmp(output,"A\0\xe9\0",4) || iconv_close(cd)) return 6;

    char *pixels[] = {"2 1 2 1", "x c #ff0000", ". c #ffffff", "x.", NULL};
    XpmImage image = {0}, readback = {0};
    if (XpmCreateXpmImageFromData(pixels,&image,NULL) != XpmSuccess ||
        XpmWriteFileFromXpmImage("sdk.xpm",&image,NULL) != XpmSuccess ||
        XpmReadFileToXpmImage("sdk.xpm",&readback,NULL) != XpmSuccess ||
        readback.width != 2 || readback.height != 1 || readback.ncolors != 2) return 7;
    XpmFreeXpmImage(&image);
    XpmFreeXpmImage(&readback);
    HMODULE glib = LoadLibraryA("glib-2.dll");
    typedef int (__cdecl *Match)(const char *,const char *,int,int);
    Match match = glib ? (Match)GetProcAddress(glib,"g_regex_match_simple") : NULL;
    if (!match || !match("^win[0-9]+$", "win32", 0, 0)) return 8;
    return 0;
}
