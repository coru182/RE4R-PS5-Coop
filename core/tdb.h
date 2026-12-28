/* Reader for the RE Engine type database (TDB v69/v70/v71) on PS5.
 * Only needs a pointer to the start of the TDB, so it works the same on a file
 * loaded on PC and on the running game. */
#ifndef TDB_H
#define TDB_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    const uint8_t *base;
    size_t avail;               /* readable bytes from base */
    uint32_t version, ntypes, nmethods, nfields, ntimpl, nfimpl, nmimpl, nparams, strsize, bytesize, ninit;
    const uint8_t *types, *timpl, *methods, *mimpl, *fields, *fimpl, *params, *bytes, *init;
    const char *strings;
    uint32_t strmask;
    uint64_t fnbase;            /* v71: point functions are measured from; 0 = not known yet */
    char **full;                /* full name per type */
    uint32_t *hash, hashmask;
} Tdb;

/* Returns NULL on success, or the reason it failed. */
const char *tdb_open(Tdb *t, const void *base, size_t avail);
/* Same, for a copy: live is the address the TDB had inside the game. */
const char *tdb_open_at(Tdb *t, const void *base, size_t avail, uint64_t live);
/* Size of the TDB from its header alone (0x100 bytes). 0 = not valid. */
uint64_t tdb_measure(const void *header, uint64_t live);
void tdb_close(Tdb *t);

/* Index 0 = "does not exist". */
uint32_t tdb_find_type(const Tdb *t, const char *full_name);
const char *tdb_type_name(const Tdb *t, uint32_t ty);
const char *tdb_type_ns(const Tdb *t, uint32_t ty);
uint32_t tdb_type_parent(const Tdb *t, uint32_t ty);
uint32_t tdb_type_declaring(const Tdb *t, uint32_t ty);
uint32_t tdb_type_size(const Tdb *t, uint32_t ty);
uint32_t tdb_type_fqn(const Tdb *t, uint32_t ty);
int tdb_type_objkind(const Tdb *t, uint32_t ty);   /* 1 object 2 array 3 string 4 delegate 5 value */
const void *tdb_type_vt(const Tdb *t, uint32_t ty);
bool tdb_is_a(const Tdb *t, uint32_t ty, uint32_t other);
uint32_t tdb_type_methods(const Tdb *t, uint32_t ty, uint32_t *count);
uint32_t tdb_type_fields(const Tdb *t, uint32_t ty, uint32_t *count);

/* name: "method" or "method(Type, Type)". Also searches parents. */
uint32_t tdb_find_method(const Tdb *t, uint32_t ty, const char *name);
const char *tdb_method_name(const Tdb *t, uint32_t m);
uint32_t tdb_method_declaring(const Tdb *t, uint32_t m);
uint32_t tdb_method_invoke_id(const Tdb *t, uint32_t m);      /* which game wrapper knows how to call it */
uint32_t tdb_method_nparams(const Tdb *t, uint32_t m);
uint32_t tdb_method_param_type(const Tdb *t, uint32_t m, uint32_t i);
bool tdb_method_param_byref(const Tdb *t, uint32_t m, uint32_t i);    /* v71: ref or out, the argument is an address */
uint32_t tdb_method_return(const Tdb *t, uint32_t m);
uint32_t tdb_method_flags(const Tdb *t, uint32_t m);
int32_t tdb_method_encoded(const Tdb *t, uint32_t m);         /* v71: stored distance, 0 = no code */
const void *tdb_method_function(const Tdb *t, uint32_t m);  /* NULL until the game starts */

uint32_t tdb_find_field(const Tdb *t, uint32_t ty, const char *name);
const char *tdb_field_name(const Tdb *t, uint32_t f);
uint32_t tdb_field_declaring(const Tdb *t, uint32_t f);
uint32_t tdb_field_type(const Tdb *t, uint32_t f);
uint32_t tdb_field_flags(const Tdb *t, uint32_t f);
uint32_t tdb_field_offset(const Tdb *t, uint32_t f);        /* from the start of the fields */
const void *tdb_field_literal(const Tdb *t, uint32_t f);    /* value of a constant, or NULL */
#define TDB_STATIC 0x10
#endif
