#include <signal.h>

/* Pre-9.3 libpq clients link this compatibility symbol directly. */
typedef void (*handler)(int);
extern handler pqsignal(int, handler);

int main(void)
{
    handler previous = pqsignal(SIGINT, SIG_IGN);
    if (previous == SIG_ERR)
        return 1;
    return pqsignal(SIGINT, previous) == SIG_IGN ? 0 : 1;
}
