#include <ffi.h>
#include <stdio.h>
#include <string.h>

static int subtract(int x, int y) { return x - y; }

#if defined(_M_IX86)
static int __fastcall subtract_fast(int x, int y) { return x - y; }
static int __vectorcall subtract_vector(int x, int y) { return x - y; }
#endif

static int check_call(ffi_abi abi, void (*function)(void))
{
    ffi_cif cif;
    ffi_type *types[] = { &ffi_type_sint, &ffi_type_sint };
    int x = 11, y = 4;
    void *arguments[] = { &x, &y };
    ffi_arg result = 0;

    if (ffi_prep_cif(&cif, abi, 2, &ffi_type_sint, types) != FFI_OK)
        return 0;
    ffi_call(&cif, function, &result, arguments);
    return result == 7;
}

int main(void)
{
    if (strcmp(ffi_get_version(), "3.8.3") || ffi_get_version_number() != 30803)
        return 1;
    if (!check_call(FFI_DEFAULT_ABI, FFI_FN(subtract)))
        return 2;
#if defined(_M_IX86)
    if (!check_call(FFI_FASTCALL, FFI_FN(subtract_fast)))
        return 3;
    if (!check_call(FFI_VECTORCALL_PARTIAL, FFI_FN(subtract_vector)))
        return 4;
#endif
    return 0;
}
