#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

__attribute__((noinline)) void context_entry(int argc, char **argv)
{
    volatile int observed_argc = argc;
    (void)argv;
    (void)observed_argc;
}

static void print_argument_vector(int argc, char **argv)
{
    int i;

    printf("CONTEXT_ARGC=%d\n", argc);
    for (i = 0; i < argc; ++i) {
        printf("CONTEXT_ARG[%d]=<%s>\n", i, argv[i]);
    }
}

static void print_environment_state(const char *name)
{
    const char *value = getenv(name);

    if (value == NULL) {
        printf("ENV_STATE %s=UNSET\n", name);
    } else if (value[0] == '\0') {
        printf("ENV_STATE %s=EMPTY\n", name);
    } else {
        printf("ENV_STATE %s=VALUE:<%s>\n", name, value);
    }
}

static int read_relative_file(const char *path)
{
    FILE *stream;
    char buffer[128];

    errno = 0;
    stream = fopen(path, "r");
    if (stream == NULL) {
        int saved_errno = errno;
        printf("READ_FAILED path=<%s> errno=%d reason=<%s>\n",
               path, saved_errno, strerror(saved_errno));
        return 65;
    }

    if (fgets(buffer, sizeof(buffer), stream) == NULL) {
        fclose(stream);
        printf("READ_EMPTY path=<%s>\n", path);
        return 66;
    }

    fclose(stream);
    buffer[strcspn(buffer, "\r\n")] = '\0';
    printf("READ_OK path=<%s> content=<%s>\n", path, buffer);
    return 0;
}

int main(int argc, char **argv)
{
    char cwd[4096];

    setvbuf(stdout, NULL, _IONBF, 0);
    context_entry(argc, argv);

    printf("CONTEXT_BEGIN pid=%ld\n", (long)getpid());
    print_argument_vector(argc, argv);

    if (getcwd(cwd, sizeof(cwd)) == NULL) {
        printf("CWD_FAILED errno=%d reason=<%s>\n", errno, strerror(errno));
        return 67;
    }
    printf("INFERIOR_CWD=<%s>\n", cwd);

    print_environment_state("GDB_CTX_PARENT");
    print_environment_state("GDB_CTX_REMOVE");
    print_environment_state("GDB_CTX_ADDED");
    print_environment_state("GDB_CTX_BLANK");
    print_environment_state("GDB_CTX_EMPTY");

    if (argc == 2 && strcmp(argv[1], "--read") == 0) {
        printf("MISSING_PATH usage: --read <relative-file>\n");
        printf("CONTEXT_DONE missing_rc=64\n");
        return 64;
    }

    if (argc == 3 && strcmp(argv[1], "--read") == 0) {
        int read_rc = read_relative_file(argv[2]);
        printf("CONTEXT_DONE read_rc=%d\n", read_rc);
        return read_rc;
    }

    printf("CONTEXT_DONE\n");
    return 0;
}
