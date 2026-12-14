/* Cross-compile with musl for the first installer and child-I/O check. */
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "--wait")) {
        puts("ready to cancel");
        fflush(stdout);
        for (;;) pause();
    }

    char input[256];
    if (!fgets(input, sizeof input, stdin)) return 2;
    printf("stdout: %s", input);
    fprintf(stderr, "stderr: %s\n", argc > 1 ? argv[1] : "fixture");
    return 7;
}
