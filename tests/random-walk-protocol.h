#ifndef FUZZ_PROTOCOL_H
#define FUZZ_PROTOCOL_H
#include <stdint.h>
#define FUZZ_MAGIC 0x46555a31u
#define FUZZ_MAX_BYTES (2u*1024u*1024u)
struct fuzz_state { uint32_t magic, event, length, rounds; int64_t point, mark; };
#endif
