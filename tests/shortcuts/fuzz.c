// Deterministic mutation fuzzing of the parser and the printer of
// shortcuts2json, in one process. Built and run by fuzz.test.sh.
//
// usage: fuzz SAMPLE ROUNDS
//
// Prints the output of every mutation that is accepted to stdout, and the number
// of those to stderr.

#define main program_main
#include "../../native/shortcuts2json.c"
#undef main

static uint64_t state = 0x9E3779B97F4A7C15u;

// xorshift: the same sequence on every run and machine.
static size_t below(size_t limit)
{
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (size_t)(state % limit);
}

static size_t mutate(unsigned char *data, size_t size, size_t capacity)
{
    static const unsigned char interesting[] = {
        0, 1, 2, 3, 7, 8, 9, 10, '"', '\\', 0x1F, 0x7F, 0x80, 0xBF, 0xC0,
        0xC2, 0xE0, 0xED, 0xF0, 0xF4, 0xF5, 0xFF,
    };

    for (size_t n = 1 + below(8); n > 0 && size > 0; n--) {
        size_t at = below(size);
        size_t length = 1 + below(16);

        if (length > size - at)
            length = size - at;
        switch (below(6)) {
        case 0:
            data[at] ^= (unsigned char)(1u << below(8));
            break;
        case 1:
            data[at] = interesting[below(sizeof interesting)];
            break;
        case 2: // insert
            if (size < capacity) {
                memmove(data + at + 1, data + at, size - at);
                data[at] = interesting[below(sizeof interesting)];
                size++;
            }
            break;
        case 3: // remove
            memmove(data + at, data + at + length, size - at - length);
            size -= length;
            break;
        case 4: // repeat
            if (size + length <= capacity) {
                memmove(data + at + length, data + at, size - at);
                size += length;
            }
            break;
        default: // truncate, rarely
            if (below(8) == 0)
                size = at;
            break;
        }
    }
    return size;
}

int main(int argc, char **argv)
{
    if (argc != 3)
        return 64;

    size_t sample_size = 0;
    unsigned char *sample = read_file(argv[1], &sample_size);
    unsigned long rounds = strtoul(argv[2], NULL, 10);
    size_t capacity = sample_size * 2;
    unsigned char *work = malloc(capacity);
    unsigned long accepted = 0;

    if (!sample || !work)
        return 1;
    for (unsigned long i = 0; i < rounds; i++) {
        memcpy(work, sample, sample_size);
        size_t size = mutate(work, sample_size, capacity);
        // Exactly as large as the content, so that reading past it is seen.
        unsigned char *exact = malloc(size ? size : 1);

        if (!exact)
            return 1;
        memcpy(exact, work, size);

        struct reader reader = {.data = exact, .size = size};
        struct entries entries = {0};

        if (!parse(&reader, &entries)) {
            print_entries(&entries);
            accepted++;
        }
        free(entries.items);
        free(exact);
    }
    fprintf(stderr, "%lu\n", accepted);
    free(work);
    free(sample);
    return fflush(stdout) == 0 && !ferror(stdout) ? 0 : 1;
}
