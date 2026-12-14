#ifndef MOONCARDS_CORE_H
#define MOONCARDS_CORE_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

void mooncards_init(void);
char *mooncards_call(const char *utf8_json, size_t len, size_t *out_len);
void mooncards_free(char *ptr);

#ifdef __cplusplus
}
#endif

#endif
