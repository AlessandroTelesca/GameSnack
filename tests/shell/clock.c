/* A wall clock for the tests, loaded with LD_PRELOAD: the real one, moved by the
 * number of seconds in the file named by GAMESNACK_TEST_CLOCK. The monotonic
 * clocks stay as they are. That is what a process sees after a suspend (the
 * wall clock is ahead, timers have not moved) and after the clock was set.
 *
 * The file is mapped, so it must be written in place (1<>), never truncated. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

enum { SIZE = 32 };

static const volatile char *file;

__attribute__((constructor)) static void map(void) {
    const char *path = getenv("GAMESNACK_TEST_CLOCK");
    if (!path)
        return;
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    struct stat info;
    if (fd < 0)
        return;
    if (fstat(fd, &info) == 0 && info.st_size >= SIZE) {
        void *memory = mmap(NULL, SIZE, PROT_READ, MAP_SHARED, fd, 0);
        if (memory != MAP_FAILED)
            file = memory;
    }
    close(fd);
}

static time_t offset(void) {
    char text[SIZE + 1];
    if (!file)
        return 0;
    for (int i = 0; i < SIZE; i++)
        text[i] = file[i];
    text[SIZE] = '\0';
    return (time_t)atoll(text);
}

int clock_gettime(clockid_t clock, struct timespec *ts) {
    static int (*real)(clockid_t, struct timespec *);
    if (!real)
        real = (int (*)(clockid_t, struct timespec *))dlsym(RTLD_NEXT, "clock_gettime");
    int status = real(clock, ts);
    if (status == 0 && (clock == CLOCK_REALTIME || clock == CLOCK_REALTIME_COARSE))
        ts->tv_sec += offset();
    return status;
}

int gettimeofday(struct timeval *restrict tv, void *restrict tz) {
    static int (*real)(struct timeval *, void *);
    if (!real)
        real = (int (*)(struct timeval *, void *))dlsym(RTLD_NEXT, "gettimeofday");
    int status = real(tv, tz);
    if (status == 0)
        tv->tv_sec += offset();
    return status;
}

time_t time(time_t *out) {
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    if (out)
        *out = ts.tv_sec;
    return ts.tv_sec;
}
