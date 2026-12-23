// Prints the entries of Steam's binary shortcuts.vdf as JSON, for
// backend/adapters/shortcuts.sh.
//
// usage: shortcuts2json FILE
//
// One array of objects, in the order of the file:
//   {"appid": N or null, "gameid": "N" or null, "name": "", "exe": "",
//    "launchOptions": "", "lastPlayTime": N, "hidden": false}
// "gameid" is the 64-bit id of steam://rungameid/, as a string since JSON
// readers may round such a number. Entries without a stored appid have null:
// older Steam derived one from exe and name, but it is not known that the current
// client still gives such an entry that id.
//
// Exit status: 0; 1 the file cannot be read or is malformed, and nothing is
// printed; 64 usage.

#include <errno.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

enum { MAX_FILE = 16 * 1024 * 1024, MAX_DEPTH = 32, MAX_ENTRIES = 10000 };

// The value types of binary KeyValues. 5 (wide string) is left out: Steam does
// not write it here, and without knowing its length it cannot be skipped.
enum {
    TYPE_MAP = 0,
    TYPE_STRING = 1,
    TYPE_INT32 = 2,
    TYPE_FLOAT32 = 3,
    TYPE_POINTER = 4,
    TYPE_COLOR = 6,
    TYPE_UINT64 = 7,
    TYPE_END = 8,
    TYPE_INT64 = 10,
};

// The strings point into the file's content.
struct entry {
    const char *name;
    const char *exe;
    const char *launch_options;
    uint32_t appid;
    uint32_t last_play_time;
    bool hidden;
};

struct entries {
    struct entry *items;
    size_t count;
    size_t capacity;
};

struct reader {
    const unsigned char *data;
    size_t size;
    size_t pos;
};

// The NUL-terminated string at the position, or NULL if the data ends first.
static const char *read_string(struct reader *reader)
{
    const unsigned char *start = reader->data + reader->pos;
    const unsigned char *end = memchr(start, '\0', reader->size - reader->pos);

    if (!end)
        return NULL;
    reader->pos += (size_t)(end - start) + 1;
    return (const char *)start;
}

static bool skip(struct reader *reader, size_t length)
{
    if (length > reader->size - reader->pos)
        return false;
    reader->pos += length;
    return true;
}

static bool read_u32(struct reader *reader, uint32_t *value)
{
    if (!skip(reader, 4))
        return false;

    const unsigned char *bytes = reader->data + reader->pos - 4;

    *value = (uint32_t)bytes[0] | (uint32_t)bytes[1] << 8 |
             (uint32_t)bytes[2] << 16 | (uint32_t)bytes[3] << 24;
    return true;
}

static struct entry *add_entry(struct entries *entries)
{
    if (entries->count == entries->capacity) {
        size_t capacity = entries->capacity ? entries->capacity * 2 : 16;
        struct entry *items = realloc(entries->items, capacity * sizeof *items);

        if (!items)
            return NULL;
        entries->items = items;
        entries->capacity = capacity;
    }

    struct entry *entry = &entries->items[entries->count++];

    *entry = (struct entry){.name = "", .exe = "", .launch_options = ""};
    return entry;
}

// The document is the content of an unnamed map: it holds the map "shortcuts",
// which holds one map per entry, and ends with its own end byte. Returns NULL,
// or what is wrong at reader->pos. Key names differ in case between Steam
// versions.
static const char *parse(struct reader *reader, struct entries *entries)
{
    int depth = 0;
    bool in_shortcuts = false;
    bool found = false;
    struct entry *entry = NULL;

    for (;;) {
        if (reader->pos == reader->size)
            return "truncated";

        unsigned type = reader->data[reader->pos++];

        if (type == TYPE_END) {
            if (depth == 0)
                break;
            if (depth == 2)
                entry = NULL;
            depth--;
            continue;
        }

        const char *key = read_string(reader);
        const char *string;
        uint32_t number;

        if (!key)
            return "truncated";

        switch (type) {
        case TYPE_MAP:
            if (depth == MAX_DEPTH)
                return "maps nested too deeply";
            depth++;
            if (depth == 1) {
                in_shortcuts = strcasecmp(key, "shortcuts") == 0;
                found = found || in_shortcuts;
            } else if (depth == 2 && in_shortcuts) {
                if (entries->count == MAX_ENTRIES)
                    return "too many entries";
                entry = add_entry(entries);
                if (!entry)
                    return "out of memory";
            }
            break;
        case TYPE_STRING:
            string = read_string(reader);
            if (!string)
                return "truncated";
            if (!entry || depth != 2)
                break;
            if (strcasecmp(key, "appname") == 0)
                entry->name = string;
            else if (strcasecmp(key, "exe") == 0)
                entry->exe = string;
            else if (strcasecmp(key, "launchoptions") == 0)
                entry->launch_options = string;
            break;
        case TYPE_INT32:
            if (!read_u32(reader, &number))
                return "truncated";
            if (!entry || depth != 2)
                break;
            // Signed in the file, but meant as unsigned.
            if (strcasecmp(key, "appid") == 0)
                entry->appid = number;
            else if (strcasecmp(key, "lastplaytime") == 0)
                entry->last_play_time = number;
            else if (strcasecmp(key, "ishidden") == 0)
                entry->hidden = number != 0;
            break;
        case TYPE_FLOAT32:
        case TYPE_POINTER:
        case TYPE_COLOR:
            if (!skip(reader, 4))
                return "truncated";
            break;
        case TYPE_UINT64:
        case TYPE_INT64:
            if (!skip(reader, 8))
                return "truncated";
            break;
        default:
            return "unknown value type";
        }
    }

    if (reader->pos != reader->size)
        return "data after the end";
    if (!found)
        return "no \"shortcuts\" map";
    return NULL;
}

// The length of the UTF-8 sequence that starts the string s. 0 if it is not
// valid: *bad is then the number of bytes to replace.
static size_t utf8_length(const unsigned char *s, size_t *bad)
{
    unsigned char low = 0x80, high = 0xBF;
    size_t length;

    if (s[0] < 0x80)
        return 1;
    if (s[0] >= 0xC2 && s[0] <= 0xDF) {
        length = 2;
    } else if (s[0] >= 0xE0 && s[0] <= 0xEF) {
        length = 3;
        if (s[0] == 0xE0)
            low = 0xA0; // shorter forms
        else if (s[0] == 0xED)
            high = 0x9F; // surrogates
    } else if (s[0] >= 0xF0 && s[0] <= 0xF4) {
        length = 4;
        if (s[0] == 0xF0)
            low = 0x90; // shorter forms
        else if (s[0] == 0xF4)
            high = 0x8F; // above U+10FFFF
    } else {
        *bad = 1;
        return 0;
    }
    // The NUL at the end is out of range, so this stays inside the string.
    for (size_t i = 1; i < length; i++) {
        if (s[i] < low || s[i] > high) {
            *bad = i;
            return 0;
        }
        low = 0x80;
        high = 0xBF;
    }
    return length;
}

static void print_string(const char *string)
{
    const unsigned char *s = (const unsigned char *)string;

    putchar('"');
    while (*s) {
        size_t bad = 1;
        size_t length = utf8_length(s, &bad);

        if (length == 0) {
            fputs("\xEF\xBF\xBD", stdout); // U+FFFD
            s += bad;
            continue;
        }
        if (*s == '"' || *s == '\\')
            printf("\\%c", *s);
        else if (*s < 0x20)
            printf("\\u%04x", (unsigned)*s);
        else
            fwrite(s, 1, length, stdout);
        s += length;
    }
    putchar('"');
}

static void print_entries(const struct entries *entries)
{
    putchar('[');
    for (size_t i = 0; i < entries->count; i++) {
        const struct entry *entry = &entries->items[i];

        fputs(i ? ",\n{\"appid\":" : "{\"appid\":", stdout);
        if (entry->appid)
            printf("%" PRIu32 ",\"gameid\":\"%" PRIu64 "\"", entry->appid,
                   (uint64_t)entry->appid << 32 | UINT64_C(0x02000000));
        else
            fputs("null,\"gameid\":null", stdout);
        fputs(",\"name\":", stdout);
        print_string(entry->name);
        fputs(",\"exe\":", stdout);
        print_string(entry->exe);
        fputs(",\"launchOptions\":", stdout);
        print_string(entry->launch_options);
        printf(",\"lastPlayTime\":%" PRIu32 ",\"hidden\":%s}",
               entry->last_play_time, entry->hidden ? "true" : "false");
    }
    fputs("]\n", stdout);
}

// The whole file, in an allocation of exactly its size (1 byte if it is empty),
// so that the sanitizers see a read past the end.
static unsigned char *read_file(const char *path, size_t *size)
{
    FILE *file = fopen(path, "rb");

    if (!file) {
        fprintf(stderr, "shortcuts2json: %s: %s\n", path, strerror(errno));
        return NULL;
    }

    unsigned char *data = malloc((size_t)MAX_FILE + 1);
    const char *error = NULL;
    size_t length = 0;

    if (!data) {
        error = "out of memory";
    } else {
        length = fread(data, 1, (size_t)MAX_FILE + 1, file);
        if (ferror(file))
            error = strerror(errno);
        else if (length > MAX_FILE)
            error = "larger than 16 MiB";
    }
    fclose(file);

    if (error) {
        fprintf(stderr, "shortcuts2json: %s: %s\n", path, error);
        free(data);
        return NULL;
    }

    unsigned char *exact = realloc(data, length ? length : 1);

    *size = length;
    return exact ? exact : data;
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fputs("usage: shortcuts2json FILE\n", stderr);
        return 64;
    }

    struct reader reader = {0};
    unsigned char *data = read_file(argv[1], &reader.size);

    if (!data)
        return 1;
    reader.data = data;

    struct entries entries = {0};
    const char *error = parse(&reader, &entries);
    int status = 0;

    if (error) {
        fprintf(stderr, "shortcuts2json: %s: %s at byte %zu\n", argv[1], error,
                reader.pos);
        status = 1;
    } else {
        print_entries(&entries);
        if (fflush(stdout) != 0 || ferror(stdout)) {
            fputs("shortcuts2json: cannot write\n", stderr);
            status = 1;
        }
    }
    free(entries.items);
    free(data);
    return status;
}
