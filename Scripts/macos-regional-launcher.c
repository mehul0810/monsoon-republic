/* Standard packaged app launches the regional world. The underlying game
 * binary keeps its explicit diagnostic arguments and CLI development mode.
 * No shell expansion, environment mutation, or working-directory dependency.
 */
#include <errno.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char *argv[]) {
    char resolved[PATH_MAX], executable[PATH_MAX], game[PATH_MAX];
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size) != 0 ||
        realpath(executable, resolved) == NULL) {
        fprintf(stderr, "Monsoon Republic: could not resolve launcher.\n");
        return 1;
    }
    char *slash = strrchr(resolved, '/');
    if (slash == NULL) return 1;
    *slash = '\0';
    int length = snprintf(game, sizeof(game), "%s/monsoon-republic", resolved);
    if (length < 0 || (size_t)length >= sizeof(game)) return 1;

    /* Finder formerly supplied a process serial number on launch. Treat
       that sole platform argument like an ordinary argument-free launch. */
    if (argc == 1 || (argc == 2 && strncmp(argv[1], "-psn_", 5) == 0)) {
        char *const regional[] = {game, "--full-world", NULL};
        execv(game, regional);
    } else {
        argv[0] = game;
        execv(game, argv);
    }
    fprintf(stderr, "Monsoon Republic: could not start game: %s\n", strerror(errno));
    return 1;
}
