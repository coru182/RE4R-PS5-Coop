/* Lists every type, method and field of a console snapshot.  usage: re4list tdb_live.bin > listing.txt */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "tdb.h"
#include "platform.h"
int main(int c, char **v) {
    FILE *f = c > 1 ? fopen(v[1], "rb") : NULL; DumpHeader h; Tdb t;
    if (!f || fread(&h, sizeof h, 1, f) != 1 || h.size > 1u << 30) return 2;
    uint8_t *d = malloc(h.size); if (!d || fread(d, 1, h.size, f) != h.size) return 2;
    const char *e = tdb_open_at(&t, d, h.size, h.tdb); if (e) { fprintf(stderr, "%s\n", e); return 2; }
    for (uint32_t i = 1; i < t.ntypes; i++) {
        uint32_t n, k;
        printf("T %u %s : %s size=%u kind=%d vt=%d\n", i, t.full[i], t.full[tdb_type_parent(&t, i)], tdb_type_size(&t, i), tdb_type_objkind(&t, i), tdb_type_vt(&t, i) != NULL);
        for (k = tdb_type_methods(&t, i, &n); n--; k++) {
            printf("M %s::%s(", t.full[i], tdb_method_name(&t, k));
            for (uint32_t p = 0; p < tdb_method_nparams(&t, k); p++) printf("%s%s", p ? ", " : "", t.full[tdb_method_param_type(&t, k, p)]);
            printf(") -> %s #%u enc=%d inv=%u%s\n", t.full[tdb_method_return(&t, k)], k, tdb_method_encoded(&t, k), tdb_method_invoke_id(&t, k), tdb_method_flags(&t, k) & 0x10 ? " static" : "");
        }
        for (k = tdb_type_fields(&t, i, &n); n--; k++)
            printf("F %s.%s : %s +0x%x%s\n", t.full[i], tdb_field_name(&t, k), t.full[tdb_field_type(&t, k)], tdb_field_offset(&t, k), tdb_field_flags(&t, k) & 0x10 ? " static" : "");
    }
    return 0;
}
