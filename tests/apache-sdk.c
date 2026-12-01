#define NGHTTP2_NO_SSIZE_T
#include <stdio.h>
#include <string.h>
#include <ap_release.h>
#include <nghttp2/nghttp2.h>
#include <nghttp2/nghttp2ver.h>

int main(void) {
    const nghttp2_info *runtime = nghttp2_version(NGHTTP2_VERSION_NUM);
    if (strcmp(AP_SERVER_BASEREVISION, "2.4.71") ||
        strcmp(NGHTTP2_VERSION, "1.71.0") || runtime == NULL ||
        runtime->version_num != NGHTTP2_VERSION_NUM) {
        return 1;
    }
    printf("Apache %s SDK linked nghttp2 %s\n", AP_SERVER_BASEREVISION, runtime->version_str);
    return 0;
}
