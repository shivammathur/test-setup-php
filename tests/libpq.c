#include <stdio.h>
#include <string.h>
#include "libpq-fe.h"

int main(void)
{
    char *error = NULL;
    PQconninfoOption *opts;
    int found = 0;

    if (PQlibVersion() != 160016) {
        fprintf(stderr, "Unexpected libpq version %d\n", PQlibVersion());
        return 1;
    }
    opts = PQconninfoParse("host=localhost sslmode=verify-full application_name=php-sdk-qa", &error);
    if (!opts) {
        fprintf(stderr, "%s\n", error ? error : "Connection option parsing failed");
        PQfreemem(error);
        return 1;
    }
    for (PQconninfoOption *opt = opts; opt->keyword; ++opt) {
        if (strcmp(opt->keyword, "sslmode") == 0 && opt->val && strcmp(opt->val, "verify-full") == 0)
            found = 1;
    }
    PQconninfoFree(opts);
    return found ? 0 : 1;
}
