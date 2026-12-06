#include <ffi.h>
#include <stdio.h>
#include <string.h>

static int add(int x, int y) { return x + y; }

int main(void)
{
    ffi_cif cif;
    ffi_type *types[] = { &ffi_type_sint, &ffi_type_sint };
    int x = 11, y = 4;
    void *arguments[] = { &x, &y };
    ffi_arg result = 0;

    if (strcmp(ffi_get_version(), "3.8.3") || ffi_get_version_number() != 30803)
        return 1;
    if (ffi_prep_cif(&cif, FFI_DEFAULT_ABI, 2, &ffi_type_sint, types) != FFI_OK)
        return 2;
    ffi_call(&cif, FFI_FN(add), &result, arguments);
    return result == 15 ? 0 : 3;
}
